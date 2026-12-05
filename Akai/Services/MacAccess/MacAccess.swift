#if os(macOS)
import AppKit
import CoreServices
import Foundation
import Network
import ServiceManagement
import SwiftUI
import SystemConfiguration

struct MacFolder: Codable, Identifiable, Hashable {
    var id: String
    var path: String
    var bookmark: Data
    var write: Bool
    var sync: Bool

    var name: String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    var displayPath: String {
        Self.display(path)
    }

    static func display(_ path: String) -> String {
        let home = MacJobs.home
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

struct MacSyncState: Equatable {
    var state: String
    var syncedAt: Date?
    var error: String?
    var serverPath: String?
}

struct MacActivityItem: Identifiable, Equatable {
    let id = UUID()
    let op: String
    var path: String
    var count: Int
    var date: Date
    var running: Bool
    var failure: String?
}

struct MacJobItem: Identifiable, Equatable {
    let id: String
    let command: String
    let cwd: String
    let started: Date
    let finished: Date?
    let exitCode: Int32?
}

@MainActor
@Observable
final class MacAccess {
    static let shared = MacAccess()
    static let openSettings = Notification.Name("AkaiMacAccessOpenSettings")

    private enum Key {
        static let enabled = "macAccess.enabled"
        static let folders = "macAccess.folders"
        static let commands = "macAccess.commands"
        static let menuBar = "macAccess.menuBar"
        static let macID = "mac-id"
    }

    private(set) var enabled: Bool
    private(set) var folders: [MacFolder]
    private(set) var missing: Set<String> = []
    private(set) var commands: Bool
    private(set) var helperState: MacHelper.State = .missing
    private(set) var state: MacLinkState = .off
    private(set) var refusal: String?
    private(set) var sync: [String: MacSyncState] = [:]
    private(set) var activity: [MacActivityItem] = []
    private(set) var running: [MacJobItem] = []
    private(set) var openAtLogin = false
    private(set) var loginNeedsApproval = false
    private(set) var menuBar: Bool
    var notice: String?
    var settingsRequested = false

    let files = MacFiles()
    let jobs = MacJobs()
    @ObservationIgnored private var link: MacLink?
    @ObservationIgnored private var accessing: [String: URL] = [:]
    @ObservationIgnored private var watcher: MacFolderWatcher?
    @ObservationIgnored private var lastChanged: [String: Date] = [:]
    @ObservationIgnored private var pendingChanged: Set<String> = []
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    @ObservationIgnored private var demo = false

    init() {
        let defaults = UserDefaults.standard
        enabled = defaults.bool(forKey: Key.enabled)
        commands = defaults.bool(forKey: Key.commands)
        menuBar = defaults.object(forKey: Key.menuBar) as? Bool ?? true
        if let data = defaults.data(forKey: Key.folders), let saved = try? JSONDecoder().decode([MacFolder].self, from: data) {
            folders = saved
        } else {
            folders = []
        }
    }

    var commandsAvailable: Bool {
        commands && helperState == .ready
    }

    var isOnline: Bool {
        if case .online = state {
            return true
        }
        return false
    }

    var showsMenuBarItem: Bool {
        menuBar && enabled && AccountStore.shared.isSignedIn
    }

    func start() {
        guard !started else {
            refresh()
            return
        }
        started = true
        helperState = MacHelper.state()
        openAtLogin = SMAppService.mainApp.status == .enabled
        restoreFolders()
        jobs.onChange = { [weak self] in
            Task { @MainActor in
                self?.refreshJobs()
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.link?.retryNow()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.becameActive()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.jobs.stopAll()
            }
        })
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                self?.link?.retryNow()
            }
        }
        monitor.start(queue: DispatchQueue(label: "dev.kireyeu.akai.mac.network"))
        self.monitor = monitor
        refresh()
    }

    func refresh() {
        guard started, !demo else { return }
        applyFolders()
        guard enabled else {
            stopLink()
            state = .off
            return
        }
        guard let credentials = AccountStore.shared.credentials, AccountStore.shared.client != nil else {
            stopLink()
            state = .signedOut
            return
        }
        if let link, link.credentials == credentials {
            link.sendUpdate()
        } else {
            link?.stop()
            let link = MacLink(owner: self, credentials: credentials)
            self.link = link
            link.start()
        }
        updateWatcher()
    }

    private func stopLink() {
        link?.stop()
        link = nil
        watcher?.stop()
        watcher = nil
        refusal = nil
    }

    private func becameActive() {
        let helper = MacHelper.state()
        if helper != helperState {
            helperState = helper
            link?.sendUpdate()
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
        loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
        link?.retryNow()
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        notice = nil
        UserDefaults.standard.set(on, forKey: Key.enabled)
        refresh()
    }

    func setMenuBar(_ on: Bool) {
        menuBar = on
        UserDefaults.standard.set(on, forKey: Key.menuBar)
    }

    func setCommands(_ on: Bool) {
        notice = nil
        if on {
            helperState = MacHelper.state()
            if helperState != .ready {
                do {
                    guard try MacHelper.install() else {
                        helperState = MacHelper.state()
                        return
                    }
                } catch {
                    notice = error.localizedDescription
                    helperState = MacHelper.state()
                    return
                }
                helperState = MacHelper.state()
            }
        }
        commands = on
        UserDefaults.standard.set(on, forKey: Key.commands)
        refresh()
    }

    func setOpenAtLogin(_ on: Bool) {
        notice = nil
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            notice = error.localizedDescription
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
        loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Allow Access")
        panel.message = String(localized: "Choose the folders Claude may use on this Mac.")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            addFolder(url)
        }
    }

    @discardableResult
    func addFolder(_ url: URL, write: Bool = true, sync: Bool = false) -> Bool {
        let path = url.standardizedFileURL.path
        if folders.contains(where: { $0.path == path }) {
            return true
        }
        let bookmark: Data
        do {
            bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            notice = String(localized: "AK.AI could not keep access to \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
        let folder = MacFolder(id: UUID().uuidString, path: path, bookmark: bookmark, write: write, sync: sync)
        if url.startAccessingSecurityScopedResource() {
            accessing[folder.id] = url
        }
        folders.append(folder)
        saveFolders()
        refresh()
        return true
    }

    func removeFolder(_ folder: MacFolder) {
        if let url = accessing.removeValue(forKey: folder.id) {
            url.stopAccessingSecurityScopedResource()
        }
        folders.removeAll { $0.id == folder.id }
        sync[folder.id] = nil
        missing.remove(folder.id)
        saveFolders()
        refresh()
    }

    func setWrite(_ folder: MacFolder, _ on: Bool) {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index].write = on
        saveFolders()
        refresh()
    }

    func setSync(_ folder: MacFolder, _ on: Bool) {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index].sync = on
        if !on {
            sync[folder.id] = nil
        }
        saveFolders()
        refresh()
    }

    func reveal(_ folder: MacFolder) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)])
    }

    func stopJob(_ id: String) {
        jobs.job(id)?.stop()
    }

    private func saveFolders() {
        if let data = try? JSONEncoder().encode(folders) {
            UserDefaults.standard.set(data, forKey: Key.folders)
        }
    }

    private func restoreFolders() {
        var changed = false
        for index in folders.indices where !folders[index].bookmark.isEmpty {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: folders[index].bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                missing.insert(folders[index].id)
                continue
            }
            if url.startAccessingSecurityScopedResource() {
                accessing[folders[index].id] = url
            }
            let path = url.standardizedFileURL.path
            if path != folders[index].path {
                folders[index].path = path
                changed = true
            }
            if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                folders[index].bookmark = fresh
                changed = true
            }
        }
        if changed {
            saveFolders()
        }
    }

    private func applyFolders() {
        var gone: Set<String> = []
        for folder in folders {
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
                gone.insert(folder.id)
            }
        }
        if gone != missing {
            missing = gone
        }
        files.setFolders(available.map {
            MacFolderScope(id: $0.id, name: $0.name, path: $0.path, real: MacFiles.realPath($0.path) ?? $0.path, write: $0.write)
        })
    }

    private var available: [MacFolder] {
        folders.filter { !missing.contains($0.id) }
    }

    func helloFields() -> [String: Any] {
        [
            "mac": [
                "id": Self.macID,
                "name": Self.computerName,
                "model": MacModel.identifier,
                "os": Self.osVersion,
                "app": Self.appVersion,
            ],
            "home": MacJobs.home,
            "commands": commandsAvailable,
            "folders": available.map { folder -> [String: Any] in
                ["id": folder.id, "path": folder.path, "name": folder.name, "write": folder.write, "sync": folder.sync]
            },
        ]
    }

    func linkChanged(_ state: MacLinkState) {
        if self.state != state {
            self.state = state
        }
        if case .online = state {
            refusal = nil
            notice = nil
        }
    }

    func linkRefused(code: String?, message: String?) {
        refusal = message ?? code
    }

    func revoked() {
        link = nil
        enabled = false
        UserDefaults.standard.set(false, forKey: Key.enabled)
        state = .off
        watcher?.stop()
        watcher = nil
        notice = String(localized: "Access was turned off from another device. Turn it on again to let Claude use this Mac.")
    }

    func ready(_ message: [String: Any]) {
        guard let list = message["folders"] as? [[String: Any]] else { return }
        for item in list {
            guard let id = item["id"] as? String else { continue }
            var current = sync[id] ?? MacSyncState(state: "idle")
            current.serverPath = item["server_path"] as? String ?? current.serverPath
            if let state = item["sync_state"] as? [String: Any] {
                apply(state, to: &current)
            }
            sync[id] = current
        }
    }

    func syncChanged(_ message: [String: Any]) {
        guard let id = message["folder"] as? String else { return }
        var current = sync[id] ?? MacSyncState(state: "idle")
        apply(message, to: &current)
        if let path = message["server_path"] as? String {
            current.serverPath = path
        }
        sync[id] = current
    }

    private func apply(_ object: [String: Any], to current: inout MacSyncState) {
        if let state = object["state"] as? String {
            current.state = state
        }
        if let seconds = (object["synced_at"] as? NSNumber)?.doubleValue {
            current.syncedAt = Date(timeIntervalSince1970: seconds)
        }
        if object.keys.contains("error") {
            current.error = object["error"] as? String
        }
    }

    func record(op: String, args: [String: Any]) -> UUID? {
        guard ["fs.read", "fs.write", "fs.mkdir", "fs.move", "fs.delete", "exec.start", "exec.stop"].contains(op) else { return nil }
        let path = (args["path"] as? String) ?? (args["to"] as? String) ?? (args["command"] as? String) ?? (args["job"] as? String) ?? ""
        let now = Date()
        if op != "exec.start", let last = activity.first, last.op == op, !last.running, now.timeIntervalSince(last.date) < 5 {
            activity[0].count += 1
            activity[0].path = path
            activity[0].date = now
            activity[0].running = true
            activity[0].failure = nil
            return activity[0].id
        }
        let item = MacActivityItem(op: op, path: path, count: 1, date: now, running: true, failure: nil)
        activity.insert(item, at: 0)
        if activity.count > 50 {
            activity.removeLast(activity.count - 50)
        }
        return item.id
    }

    func finish(_ id: UUID?, failure: String?) {
        guard let id, let index = activity.firstIndex(where: { $0.id == id }) else { return }
        activity[index].running = false
        if let failure {
            activity[index].failure = failure
        }
    }

    private func refreshJobs() {
        running = jobs.all.prefix(10).map {
            MacJobItem(id: $0.id, command: $0.command, cwd: $0.cwd, started: $0.started, finished: $0.finished, exitCode: $0.exitCode)
        }
    }

    private func updateWatcher() {
        let synced = available.filter(\.sync)
        let paths = synced.map(\.path)
        if watcher?.paths == paths {
            return
        }
        watcher?.stop()
        watcher = nil
        guard !paths.isEmpty else { return }
        let roots = synced.map { (id: $0.id, real: MacFiles.realPath($0.path) ?? $0.path, path: $0.path) }
        let watcher = MacFolderWatcher(paths: paths) { [weak self] changed in
            var ids: Set<String> = []
            for item in changed {
                let name = (item as NSString).lastPathComponent
                if name.hasSuffix(".akai-part") || name == ".DS_Store" {
                    continue
                }
                for root in roots where item == root.real || item.hasPrefix(root.real + "/") || item == root.path || item.hasPrefix(root.path + "/") {
                    ids.insert(root.id)
                }
            }
            MainActor.assumeIsolated {
                self?.foldersChanged(ids)
            }
        }
        watcher.start()
        self.watcher = watcher
    }

    private func foldersChanged(_ ids: Set<String>) {
        let now = Date()
        for id in ids {
            if let last = lastChanged[id], now.timeIntervalSince(last) < 2 {
                guard !pendingChanged.contains(id) else { continue }
                pendingChanged.insert(id)
                let wait = 2 - now.timeIntervalSince(last)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(wait))
                    guard let self else { return }
                    self.pendingChanged.remove(id)
                    self.lastChanged[id] = Date()
                    self.link?.sendChanged(id)
                }
                continue
            }
            lastChanged[id] = now
            link?.sendChanged(id)
        }
    }

    static var macID: String {
        if let data = Keychain.data(for: Key.macID), let id = String(data: data, encoding: .utf8), !id.isEmpty {
            return id
        }
        let id = UUID().uuidString
        _ = Keychain.set(Data(id.utf8), for: Key.macID)
        return id
    }

    static var computerName: String {
#if DEBUG
        if DemoMode.isOn {
            return "MacBook Air Андрея"
        }
#endif
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty {
            return name
        }
        if let name = Host.current().localizedName, !name.isEmpty {
            return name
        }
        return MacModel.name
    }

    static var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.patchVersion > 0 {
            return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        }
        return "macOS \(version.majorVersion).\(version.minorVersion)"
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }
}

#if DEBUG
extension MacAccess {
    func applyE2E() {
        let defaults = UserDefaults.standard
        guard let server = defaults.string(forKey: "AkaiE2EServer").flatMap(URL.init(string:)), let key = defaults.string(forKey: "AkaiE2EKey"), !key.isEmpty else { return }
        AccountStore.shared.credentials = HubCredentials(baseURL: server, apiKey: key, name: "e2e", display: "E2E", email: nil)
        enabled = true
        commands = defaults.bool(forKey: "AkaiE2ECommands")
        folders = []
        if let path = defaults.string(forKey: "AkaiE2EFolder") {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if let bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                folders.append(MacFolder(id: "e2e", path: url.standardizedFileURL.path, bookmark: bookmark, write: true, sync: defaults.bool(forKey: "AkaiE2ESync")))
            } else {
                folders.append(MacFolder(id: "e2e", path: url.standardizedFileURL.path, bookmark: Data(), write: true, sync: defaults.bool(forKey: "AkaiE2ESync")))
            }
        }
        defaults.set(true, forKey: Key.enabled)
        defaults.set(commands, forKey: Key.commands)
        saveFolders()
    }

    func applyDemo() {
        started = true
        demo = true
        enabled = true
        commands = true
        helperState = .ready
        let home = MacJobs.home
        let now = Date()
        folders = [
            MacFolder(id: "demo-shop", path: home + "/Projects/Shop", bookmark: Data(), write: true, sync: false),
            MacFolder(id: "demo-contracts", path: home + "/Documents/Договоры", bookmark: Data(), write: true, sync: true),
            MacFolder(id: "demo-photos", path: home + "/Pictures/Отпуск 2026", bookmark: Data(), write: false, sync: false),
        ]
        missing = []
        state = .online(since: now.addingTimeInterval(-3 * 3600))
        sync = ["demo-contracts": MacSyncState(state: "idle", syncedAt: now.addingTimeInterval(-120), error: nil, serverPath: "Mac/Договоры")]
        running = [
            MacJobItem(id: "j2", command: "xcodebuild -scheme Shop -destination 'platform=macOS' build", cwd: home + "/Projects/Shop", started: now.addingTimeInterval(-40), finished: nil, exitCode: nil),
            MacJobItem(id: "j1", command: "git status --short", cwd: home + "/Projects/Shop", started: now.addingTimeInterval(-300), finished: now.addingTimeInterval(-299), exitCode: 0),
        ]
        activity = [
            MacActivityItem(op: "exec.start", path: "xcodebuild -scheme Shop -destination 'platform=macOS' build", count: 1, date: now.addingTimeInterval(-40), running: true, failure: nil),
            MacActivityItem(op: "fs.write", path: home + "/Projects/Shop/Sources/Cart.swift", count: 1, date: now.addingTimeInterval(-95), running: false, failure: nil),
            MacActivityItem(op: "fs.read", path: home + "/Projects/Shop/Package.swift", count: 6, date: now.addingTimeInterval(-160), running: false, failure: nil),
            MacActivityItem(op: "exec.start", path: "git status --short", count: 1, date: now.addingTimeInterval(-300), running: false, failure: nil),
        ]
    }
}
#endif

final class MacFolderWatcher {
    let paths: [String]
    private let onChange: ([String]) -> Void
    private var stream: FSEventStreamRef?

    init(paths: [String], onChange: @escaping ([String]) -> Void) {
        self.paths = paths
        self.onChange = onChange
    }

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<MacFolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
            watcher.onChange(list)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        stop()
    }
}
#endif
