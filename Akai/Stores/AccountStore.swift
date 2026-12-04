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
    var fableBlockedUntil: Date?
    var features: [String: Bool] = [:]

    init() {
        credentials = CredentialStore.load()
    }

    var isSignedIn: Bool {
        credentials != nil
    }

    var client: HubClient? {
        credentials.map { HubClient($0) }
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
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
#elseif os(macOS)
        return Host.current().localizedName ?? "Mac"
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
            features = [:]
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

    var canForkAtTurn: Bool {
        features["hub_fork_turns"] == true
    }

    func refresh() async {
        guard let client else { return }
        if let capabilities = try? await client.capabilities() {
            features = capabilities.features
        }
        do {
            let me = try await client.me()
            self.me = me
            levels = me.levels
            if let level = me.level {
                setLocalLevel(level)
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

    var levelTitle: String {
        levels.first(where: { $0.id == level })?.title ?? level.capitalized
    }

    func isBlocked(_ level: HubLevel) -> Bool {
        guard level.id == "fable", let until = fableBlockedUntil else { return false }
        return until > .now
    }
}
