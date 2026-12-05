#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MacAccessView: View {
    var standalone = false
    var backTitle: LocalizedStringKey = "Settings"
    @Environment(\.dismiss) private var dismiss
    @State private var access = MacAccess.shared
    @State private var pendingRemoval: MacFolder?

    private static let bottom = "general"
    private static let commands = "commands"

    var body: some View {
        VStack(spacing: 0) {
            if !standalone {
                header
            }

            ScrollViewReader { proxy in
                Form {
                    accessSection

                    if access.enabled {
                        foldersSection
                        commandsSection
                            .id(Self.commands)
                        activitySection
                        generalSection
                            .id(Self.bottom)
                    }
                }
                .formStyle(.grouped)
#if DEBUG
                .task {
                    let target: (String, UnitPoint)?
                    switch DemoMode.screen {
                    case "mac-access-bottom":
                        target = (Self.bottom, .bottom)
                    case "mac-access-commands":
                        target = (Self.commands, .top)
                    default:
                        target = nil
                    }
                    guard let target else { return }
                    try? await Task.sleep(for: .seconds(1))
                    proxy.scrollTo(target.0, anchor: target.1)
                }
#endif
            }
        }
        .navigationTitle("Access to this Mac")
        .navigationBarBackButtonHidden(true)
        .toolbar(standalone ? .automatic : .hidden, for: .windowToolbar)
        .task {
            access.start()
        }
        .confirmationDialog("Remove this folder?", isPresented: removalBinding, titleVisibility: .visible, presenting: pendingRemoval) { folder in
            Button("Remove from List", role: .destructive) {
                access.removeFolder(folder)
            }
            Button("Cancel", role: .cancel) { }
        } message: { folder in
            Text("Claude will no longer see \(access.name(folder)). The folder and its files stay on this Mac, and its copy stays on the server.")
        }
    }

    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text(backTitle)
                    }
                    .appFont(size: 16)
                    .foregroundStyle(Color(.label))
                }
                .buttonStyle(.plain)

                Spacer()
            }

            HStack {
                Spacer()
                Text("Access to this Mac")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }

    private var accessSection: some View {
        Section {
            Toggle(isOn: Binding(get: { access.enabled }, set: { access.setEnabled($0) })) {
                HStack(spacing: 12) {
                    MacAccessGlyph(systemImage: "laptopcomputer", tint: Palette.text)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Allow Claude to use this Mac")
                            .appFont(size: 14, weight: .medium)
                            .foregroundStyle(Color(.label))

                        Text(verbatim: MacAccess.computerName)
                            .appFont(size: 12)
                            .foregroundStyle(Palette.secondaryText)
                    }
                }
            }
            .toggleStyle(.switch)

            if access.enabled {
                MacAccessStatusRow(state: access.state, refusal: access.refusal)
            }

            if let notice = access.notice {
                Label {
                    Text(verbatim: notice)
                        .appFont(size: 13)
                        .foregroundStyle(Color(.label))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.warning)
                }
            }
        } footer: {
            Text("Claude on your AK.AI server can work with the folders below and run commands while AK.AI is open on this Mac. Only your own Claude reaches it. Commands and deletions ask you in the chat first; you can change that in Connections.")
                .appFont(.footnote)
        }
    }

    private var foldersSection: some View {
        Section {
            if access.folders.isEmpty {
                HStack(spacing: 12) {
                    MacAccessGlyph(systemImage: "folder", tint: Palette.secondaryText)
                    Text("No folders yet. Claude sees only the folders you add here.")
                        .appFont(size: 13)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }

            ForEach(access.folders) { folder in
                MacFolderRow(
                    folder: folder,
                    name: access.name(folder),
                    missing: access.missing.contains(folder.id),
                    sync: access.sync[folder.id],
                    online: access.isOnline,
                    onReveal: { access.reveal(folder) },
                    onRemove: { pendingRemoval = folder }
                )
            }

            Button(action: { access.chooseFolders() }) {
                Label("Add Folder…", systemImage: "plus")
            }
        } header: {
            Text("Folders").appFont(.headline)
        } footer: {
            Text("Claude can read, change, move and delete files in these folders; deleted files go to the Trash. Each folder keeps a copy in your files on the server, so Claude can use it while this Mac is offline.")
                .appFont(.footnote)
        }
    }

    private var commandsSection: some View {
        Section {
            Toggle(isOn: Binding(get: { access.full }, set: { access.setFull($0) })) {
                HStack(spacing: 12) {
                    MacAccessGlyph(systemImage: "terminal", tint: Palette.text)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Full access for commands")
                            .appFont(size: 14, weight: .medium)
                            .foregroundStyle(Color(.label))

                        Text(commandsSubtitle)
                            .appFont(size: 12)
                            .foregroundStyle(access.full && access.helperState != .ready ? Palette.danger : Palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .toggleStyle(.switch)

            if access.full && access.helperState != .ready {
                HStack {
                    Text(access.helperState == .outdated ? "The helper needs an update." : "The helper is missing.")
                        .appFont(size: 13)
                        .foregroundStyle(Color(.label))
                    Spacer()
                    Button("Install Helper…") {
                        access.setFull(true)
                    }
                }
            }

            ForEach(access.runs.prefix(5)) { run in
                MacRunRow(run: run) {
                    access.stopRun(run.id)
                }
            }
        } header: {
            Text("Commands").appFont(.headline)
        } footer: {
            Text("Without full access, commands run inside the macOS sandbox, so only simple ones work. With it, they run as you, with your rights: Xcode builds, git, scripts. Every command asks you in the chat first unless you turned that off. Turning it on installs a small helper; macOS asks you to confirm its folder once.")
                .appFont(.footnote)
        }
    }

    private var commandsSubtitle: LocalizedStringKey {
        if !access.full {
            return "Simple commands only, inside the sandbox"
        }
        switch access.helperState {
        case .ready:
            return "Builds, git and scripts work"
        case .outdated:
            return "The helper needs an update"
        case .missing:
            return "The helper is missing"
        }
    }

    private var activitySection: some View {
        Section {
            if access.activity.isEmpty {
                Text("Nothing yet. What Claude does on this Mac shows up here.")
                    .appFont(size: 13)
                    .foregroundStyle(Palette.secondaryText)
            } else {
                ForEach(access.activity.prefix(8)) { item in
                    MacActivityRow(item: item)
                }
            }
        } header: {
            Text("Recent activity").appFont(.headline)
        }
    }

    private var generalSection: some View {
        Section {
            Toggle(isOn: Binding(get: { access.openAtLogin }, set: { access.setOpenAtLogin($0) })) {
                Text("Open AK.AI at login")
                    .foregroundStyle(Color(.label))
            }
            .toggleStyle(.switch)

            if access.loginNeedsApproval {
                HStack {
                    Text("macOS asks you to allow this in Login Items.")
                        .appFont(size: 13)
                        .foregroundStyle(Palette.secondaryText)
                    Spacer()
                    Button("Open Login Items…") {
                        access.openLoginItems()
                    }
                }
            }

            Toggle(isOn: Binding(get: { access.menuBar }, set: { access.setMenuBar($0) })) {
                Text("Show in the menu bar")
                    .foregroundStyle(Color(.label))
            }
            .toggleStyle(.switch)
        } footer: {
            Text("With AK.AI opening at login, Claude can reach this Mac after a restart without you opening the app.")
                .appFont(.footnote)
        }
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { pendingRemoval != nil },
            set: { presented in
                if !presented {
                    pendingRemoval = nil
                }
            }
        )
    }
}

struct MacAccessGlyph: View {
    var systemImage: String
    var tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: 17)
            .foregroundStyle(tint)
            .frame(width: 24)
            .accessibilityHidden(true)
    }
}

struct MacFolderIcon: View {
    var path: String

    var body: some View {
        Image(nsImage: Self.icon(path))
            .resizable()
            .interpolation(.high)
            .frame(width: 26, height: 26)
            .frame(width: 24)
            .accessibilityHidden(true)
    }

    static func icon(_ path: String) -> NSImage {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return NSWorkspace.shared.icon(for: .folder)
    }
}

struct MacAccessStatusRow: View {
    var state: MacLinkState
    var refusal: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .padding(.leading, 8)
                .padding(.trailing, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .appFont(size: 13)
                    .foregroundStyle(Color(.label))

                if let detail {
                    Text(verbatim: detail)
                        .appFont(size: 12)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            if case .connecting = state {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func color(_ state: MacLinkState) -> Color {
        switch state {
        case .online:
            return Palette.success
        case .connecting:
            return Palette.warning
        case .offline, .unsupported, .refused, .signedOut:
            return Palette.danger
        case .off:
            return Palette.tertiaryText
        }
    }

    static func title(_ state: MacLinkState) -> LocalizedStringKey {
        switch state {
        case .online:
            return "Connected to the server"
        case .connecting:
            return "Connecting…"
        case .offline:
            return "No connection to the server"
        case .unsupported:
            return "Your AK.AI server does not support this yet"
        case .refused:
            return "The server did not accept this Mac"
        case .signedOut:
            return "Sign in to AK.AI first"
        case .off:
            return "Off"
        }
    }

    private var color: Color {
        Self.color(state)
    }

    private var title: LocalizedStringKey {
        Self.title(state)
    }

    private var detail: String? {
        switch state {
        case .online(let since):
            return String(localized: "Online since \(since.formatted(date: .omitted, time: .shortened))")
        case .offline(let retry, let reason):
            var parts: [String] = []
            if let reason {
                parts.append(reason)
            } else if let refusal {
                parts.append(refusal)
            }
            if retry != nil {
                parts.append(String(localized: "AK.AI keeps trying to reconnect."))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        default:
            return refusal
        }
    }
}

struct MacFolderRow: View {
    let folder: MacFolder
    var name: String
    var missing: Bool
    var sync: MacSyncState?
    var online: Bool
    var onReveal: () -> Void
    var onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if missing {
                MacAccessGlyph(systemImage: "exclamationmark.triangle.fill", tint: Palette.warning)
                    .padding(.top, 1)
            } else {
                MacFolderIcon(path: folder.path)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .appFont(size: 14, weight: .medium)
                    .foregroundStyle(Color(.label))
                    .lineLimit(1)

                if missing {
                    Text("Not found at \(folder.displayPath)")
                        .appFont(size: 12)
                        .foregroundStyle(Palette.danger)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(verbatim: folder.displayPath)
                        .appFont(size: 12)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let line = syncLine {
                        line
                    }
                }
            }

            Spacer(minLength: 8)

            Menu {
                Button(action: onReveal) {
                    Label("Show in Finder", systemImage: "folder")
                }
                Divider()
                Button(role: .destructive, action: onRemove) {
                    Label("Remove from List", systemImage: "minus.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .appFont(size: 15)
                    .foregroundStyle(Palette.secondaryText)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text("More"))
        }
        .padding(.vertical, 3)
    }

    private var syncLine: AnyView? {
        guard let sync else {
            guard online else { return nil }
            return AnyView(caption(Text("Waiting for the first sync"), symbol: "arrow.triangle.2.circlepath", color: Palette.tertiaryText))
        }
        switch sync.state {
        case "running":
            return AnyView(caption(Text("Syncing…"), symbol: "arrow.triangle.2.circlepath", color: Palette.secondaryText))
        case "error":
            return AnyView(caption(Text(verbatim: sync.error ?? String(localized: "Sync failed")), symbol: "exclamationmark.triangle", color: Palette.danger))
        default:
            if let date = sync.syncedAt {
                return AnyView(caption(Text("Synced \(date.formatted(.relative(presentation: .named)))"), symbol: "checkmark.icloud", color: Palette.secondaryText))
            }
            if let path = sync.serverPath {
                return AnyView(caption(Text("On the server: \(path)"), symbol: "icloud", color: Palette.secondaryText))
            }
            return nil
        }
    }

    private func caption(_ text: Text, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .appFont(size: 10)
                .accessibilityHidden(true)
            text
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .appFont(size: 11)
        .foregroundStyle(color)
        .padding(.top, 2)
    }
}

struct MacRunRow: View {
    let run: MacRunItem
    var onStop: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if run.finished == nil {
                    ProgressView()
                        .controlSize(.small)
                } else if run.exit == 0 && run.failure == nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.success)
                } else {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.danger)
                }
            }
            .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: run.command)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(.label))
                    .lineLimit(2)
                    .truncationMode(.tail)

                Text(subtitle)
                    .appFont(size: 11)
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if run.finished == nil {
                Button("Stop", action: onStop)
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        if run.finished == nil {
            return String(localized: "Running in \(run.cwd)")
        }
        if let failure = run.failure {
            return MacActivityRow.failure(failure) + " · " + run.cwd
        }
        if let exit = run.exit {
            return String(localized: "Exit code \(Int(exit)) · \(run.cwd)")
        }
        return String(localized: "Stopped at the time limit · \(run.cwd)")
    }
}

struct MacActivityRow: View {
    let item: MacActivityItem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            MacAccessGlyph(systemImage: symbol, tint: item.failure == nil ? Palette.secondaryText : Palette.danger)

            VStack(alignment: .leading, spacing: 2) {
                title
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let failure = item.failure {
                    Text(Self.failure(failure))
                        .appFont(size: 11)
                        .foregroundStyle(Palette.danger)
                }
            }

            Spacer(minLength: 8)

            Text(item.date, format: .relative(presentation: .named))
                .appFont(size: 11)
                .foregroundStyle(Palette.tertiaryText)
        }
    }

    private var name: String {
        let last = (item.path as NSString).lastPathComponent
        return last.isEmpty ? item.path : last
    }

    @ViewBuilder
    private var title: some View {
        switch item.tool {
        case "run":
            Text(verbatim: item.path)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(.label))
        default:
            Text(Self.text(item.tool, name: name, count: item.count))
                .appFont(size: 13)
                .foregroundStyle(Color(.label))
        }
    }

    static func text(_ tool: String, name: String, count: Int) -> String {
        switch tool {
        case "read":
            return count > 1 ? String(localized: "Files read: \(count)") : String(localized: "Read \(name)")
        case "write":
            return count > 1 ? String(localized: "Files saved: \(count)") : String(localized: "Saved \(name)")
        case "mkdir":
            return count > 1 ? String(localized: "Folders created: \(count)") : String(localized: "Created folder \(name)")
        case "move":
            return count > 1 ? String(localized: "Items moved: \(count)") : String(localized: "Moved \(name)")
        case "delete":
            return count > 1 ? String(localized: "Moved to the Trash: \(count)") : String(localized: "Moved \(name) to the Trash")
        default:
            return tool
        }
    }

    static func failure(_ code: String) -> String {
        switch code {
        case "denied":
            return String(localized: "Not allowed")
        case "not_found":
            return String(localized: "Not found")
        case "exists":
            return String(localized: "Already exists")
        case "cancelled":
            return String(localized: "Stopped")
        default:
            return String(localized: "Failed")
        }
    }

    private var symbol: String {
        switch item.tool {
        case "read":
            return "doc.text"
        case "write":
            return "square.and.pencil"
        case "mkdir":
            return "folder.badge.plus"
        case "move":
            return "arrow.right.doc.on.clipboard"
        case "delete":
            return "trash"
        case "run":
            return "terminal"
        default:
            return "circle"
        }
    }
}
#endif
