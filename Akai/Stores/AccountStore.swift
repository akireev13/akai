import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class AccountStore {
    static let shared = AccountStore()

    var credentials: HubCredentials?
    var me: HubMe?
    var claude: HubClaudeStatus?
    var levels: [HubLevel] = HubLevel.defaults
    var level: String = UserDefaults.standard.string(forKey: "level") ?? "opus"
    var efforts: [String: String] = UserDefaults.standard.dictionary(forKey: "efforts") as? [String: String] ?? [:]
    var fableBlockedUntil: Date?
    var limits: HubLimits?
    var limitsRefreshing = false

    init() {
        credentials = CredentialStore.load()
    }

    var isSignedIn: Bool {
        credentials != nil
    }

    var client: HubClient? {
#if DEBUG
        if DemoMode.isOn {
            return nil
        }
#endif
        return credentials.map { HubClient($0) }
    }

    var displayName: String {
        me?.display ?? credentials?.display ?? me?.name ?? credentials?.name ?? ""
    }

    var email: String? {
        me?.email ?? credentials?.email
    }

    var banner: HubClaudeBanner? {
        claude?.banner
    }

    static var googleClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "AkaiGoogleClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }

    static var googleServerClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "AkaiGoogleServerClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }

    static var googleAvailable: Bool {
        let id = googleClientID
        return !id.isEmpty && !id.hasPrefix("$(")
    }

    static var deviceName: String {
#if os(iOS)
        if ProcessInfo.processInfo.isiOSAppOnMac {
            return MacModel.name
        }
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
#elseif os(macOS)
        return MacModel.name
#else
        return "Device"
#endif
    }

    static var installID: String {
        if let data = Keychain.data(for: "install-id"), let id = String(data: data, encoding: .utf8) {
            return id
        }
        let id = UUID().uuidString
        Keychain.set(Data(id.utf8), for: "install-id")
        return id
    }

    func pair(server: URL, code: String?, invite: String?) async throws {
        let client = HubClient(baseURL: server, apiKey: nil)
        let key = try await client.pair(code: code, invite: invite, device: Self.deviceName)
        signedIn(server: server, key: key)
    }

    func signInWithGoogle(server: URL) async throws {
        let token = try await GoogleAuth.idToken(clientID: Self.googleClientID, serverClientID: Self.googleServerClientID)
        let client = HubClient(baseURL: server, apiKey: nil)
        let key = try await client.googleSignIn(idToken: token, device: Self.deviceName, deviceID: Self.installID)
        signedIn(server: server, key: key)
    }

    private func signedIn(server: URL, key: HubKey) {
        let credentials = HubCredentials(baseURL: server, apiKey: key.apiKey, name: key.name, display: key.display, email: key.email)
        CredentialStore.save(credentials)
        withAnimation {
            self.credentials = credentials
        }
        Task {
            await refresh()
            await ConversationStore.shared.loadConversations()
            WatchLink.shared.signedIn()
        }
    }

    func signOut(revoke: Bool = true) async {
        if revoke, let client {
            if let devices = try? await client.devices(), let mine = devices.first(where: \.current) {
                try? await client.revokeDevice(mine.id)
            }
        }
        CredentialStore.save(nil)
        withAnimation {
            credentials = nil
            me = nil
            claude = nil
            limits = nil
        }
        ConversationStore.shared.reset()
        WatchLink.shared.signedOut()
    }

    func handle(_ error: Error) {
        if let error = error as? HubError, error == .unauthorized, credentials != nil {
            Task {
                await signOut(revoke: false)
            }
        }
    }

    func refresh(freshLimits: Bool = false) async {
        guard let client else { return }
        do {
            let me = try await client.me()
            self.me = me
            levels = me.levels
            if let level = me.level {
                setLocalLevel(level)
            }
            if me.effort != nil {
                setLocalEfforts(Dictionary(me.levels.compactMap { item in item.effort.map { (item.id, $0) } }, uniquingKeysWith: { first, _ in first }))
            }
            fableBlockedUntil = me.fableBlockedUntil
            if let claude = me.claude {
                self.claude = claude
            }
            if var credentials, credentials.display != me.display || credentials.name != me.name || credentials.email != me.email {
                credentials.display = me.display
                credentials.name = me.name
                credentials.email = me.email
                CredentialStore.save(credentials)
                self.credentials = credentials
            }
        } catch {
            handle(error)
            return
        }
        Task {
            await refreshLimits(fresh: freshLimits)
        }
    }

    func refreshLimits(fresh: Bool = false) async {
        guard let client else { return }
        await SpeechCapabilities.shared.refresh(client)
        guard SpeechCapabilities.shared.flag("hub_limits") == true else {
            limits = nil
            return
        }
        if fresh {
            limitsRefreshing = true
        }
        defer {
            if fresh {
                limitsRefreshing = false
            }
        }
        do {
            let fetched = try await client.limits(refresh: fresh)
            apply(limits: fetched)
        } catch {
            handle(error)
        }
    }

    func apply(limits: HubLimits) {
        guard limits != self.limits else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            self.limits = limits
        }
    }

    var shownLimits: [HubLimitWindow] {
        UsageLimits.shown(limits)
    }

    var mainLimit: HubLimitWindow? {
        UsageLimits.main(limits)
    }

    func setDisplay(_ value: String) async throws {
        guard let client else { return }
        let display = try await client.setDisplay(value)
        apply(display: display ?? value)
    }

    func apply(display: String) {
        me?.display = display
        if var credentials, credentials.display != display {
            credentials.display = display
            CredentialStore.save(credentials)
            self.credentials = credentials
        }
    }

    func refreshClaude(fresh: Bool = false) async {
        guard let client else { return }
        do {
            let status = try await client.claudeStatus(fresh: fresh)
            withAnimation {
                claude = status
            }
        } catch {
            handle(error)
        }
    }

    private func setLocalLevel(_ id: String) {
        level = id
        UserDefaults.standard.set(id, forKey: "level")
    }

    func selectLevel(_ id: String) {
        setLocalLevel(id)
        guard let client else { return }
        Task {
            do {
                try await client.setLevel(id)
            } catch {
                handle(error)
            }
        }
    }

    var choice: ModelChoice {
        ModelChoice(level: level, effort: efforts[level])
    }

    func hubLevel(_ id: String) -> HubLevel? {
        levels.first { $0.id == id }
    }

    func title(of id: String) -> String {
        hubLevel(id)?.title ?? id.capitalized
    }

    func effortOptions(_ choice: ModelChoice) -> [String] {
        hubLevel(choice.level)?.efforts ?? []
    }

    func defaultEffort(_ choice: ModelChoice) -> String? {
        hubLevel(choice.level)?.defaultEffort
    }

    func chosenEffort(_ choice: ModelChoice) -> String? {
        guard let current = hubLevel(choice.level), let chosen = choice.effort, current.efforts.contains(chosen), chosen != current.defaultEffort else { return nil }
        return chosen
    }

    func effort(_ choice: ModelChoice) -> String? {
        guard !effortOptions(choice).isEmpty else { return nil }
        return chosenEffort(choice) ?? defaultEffort(choice)
    }

    func runEffort(_ choice: ModelChoice) -> String? {
        guard !effortOptions(choice).isEmpty else { return nil }
        return chosenEffort(choice) ?? "default"
    }

    func menuTitle(_ choice: ModelChoice) -> String {
        guard let chosen = chosenEffort(choice) else { return title(of: choice.level) }
        return "\(title(of: choice.level)) · \(Effort.title(chosen))"
    }

    private func setLocalEfforts(_ choices: [String: String]) {
        efforts = choices
        UserDefaults.standard.set(choices, forKey: "efforts")
    }

    func remember(_ choice: ModelChoice) {
        setLocalLevel(choice.level)
        var choices = efforts
        choices[choice.level] = chosenEffort(choice)
        setLocalEfforts(choices)
    }

    func selectEffort(_ id: String) {
        guard let current = hubLevel(level), current.efforts.contains(id) else { return }
        var choices = efforts
        choices[current.id] = id == current.defaultEffort ? nil : id
        setLocalEfforts(choices)
        guard let client else { return }
        Task {
            do {
                try await client.setEffort(id == current.defaultEffort ? "default" : id, level: current.id)
            } catch {
                handle(error)
            }
        }
    }

    func isBlocked(_ level: HubLevel) -> Bool {
        guard level.id == "fable", let until = fableBlockedUntil else { return false }
        return until > .now
    }
}

struct ModelChoice: Equatable {
    var level: String
    var effort: String?
}
