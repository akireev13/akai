import SwiftUI

struct ConnectionWebLogin: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let title: String
    let url: URL
    let callback: String
}

struct ConnectionsFailure: Equatable {
    enum Action {
        case load
        case add
        case login
        case finish
        case logout
        case remove
        case confirm
        case forget
    }

    var message: String
    var detail: String?

    init(message: String, detail: String? = nil) {
        self.message = message
        self.detail = detail
    }

    init(_ error: Error, while action: Action) {
        if let error = error as? URLError {
            self.init(message: Self.network(error))
            return
        }
        guard let hub = error as? HubError, case .server(_, let code, let message) = hub else {
            self.init(message: error.localizedDescription)
            return
        }
        let reason = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (action, code ?? "") {
        case (_, "timeout"):
            self.init(message: String(localized: "The server took too long to answer. Try again."))
        case (.add, "exists"):
            self.init(message: String(localized: "A connection with this name already exists. Choose another name."))
        case (.add, "invalid_params"):
            self.init(message: String(localized: "Check the name and the address. The address must start with https:// and lead to a server on the internet."))
        case (.add, "add_failed"):
            self.init(message: String(localized: "The server was not added."), detail: reason)
        case (.remove, "managed_on_claude_ai"):
            self.init(message: String(localized: "This connector comes from your Claude account. Remove it at claude.ai → Settings → Connectors."))
        case (.remove, "remove_failed"):
            self.init(message: String(localized: "Couldn't remove the server."), detail: reason)
        case (.login, "not_needed"):
            self.init(message: String(localized: "This server works with a token and needs no sign-in."))
        case (.login, "login_failed"):
            self.init(message: String(localized: "Couldn't start the sign-in."), detail: reason)
        case (.finish, "no_login"):
            self.init(message: String(localized: "The sign-in took too long or was already used. Start it again."))
        case (.finish, "invalid_params"):
            self.init(message: String(localized: "The sign-in page returned an unexpected address. Start it again."))
        case (.finish, "login_failed"):
            self.init(message: String(localized: "The sign-in did not finish."), detail: reason)
        case (.logout, "logout_failed"):
            self.init(message: String(localized: "Couldn't sign out of the server."), detail: reason)
        case (_, "not_found"):
            self.init(message: String(localized: "This connection no longer exists."))
        default:
            switch action {
            case .load:
                self.init(message: String(localized: "Couldn't load connections."), detail: hub.errorDescription)
            case .add:
                self.init(message: String(localized: "The server was not added."), detail: hub.errorDescription)
            case .login, .finish:
                self.init(message: String(localized: "The sign-in did not finish."), detail: hub.errorDescription)
            case .logout:
                self.init(message: String(localized: "Couldn't sign out of the server."), detail: hub.errorDescription)
            case .remove:
                self.init(message: String(localized: "Couldn't remove the server."), detail: hub.errorDescription)
            case .confirm:
                self.init(message: String(localized: "Couldn't change the setting."), detail: hub.errorDescription)
            case .forget:
                self.init(message: String(localized: "Couldn't forget this Mac."), detail: hub.errorDescription)
            }
        }
    }

    private static func network(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return String(localized: "No internet connection.")
        case .timedOut:
            return String(localized: "The server took too long to answer. Try again.")
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return String(localized: "Can't reach your AK.AI server.")
        default:
            return error.localizedDescription
        }
    }
}

@MainActor
@Observable
final class ConnectionsModel {
    static let changed = Notification.Name("AkaiConnectionsChanged")
    private static var stale = false

    static func connectionsChanged() {
        stale = true
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private(set) var connections: [HubConnection] = []
    private(set) var loaded = false
    private(set) var loading = false
    private(set) var loadFailure: ConnectionsFailure?
    private(set) var busy: Set<String> = []
    private(set) var saving: Set<String> = []
    var failure: ConnectionsFailure?
    var notice: String?
    var webLogin: ConnectionWebLogin?
    var waitingForClaude = false

    var claudeConnections: [HubConnection] {
        connections
            .filter { $0.source == .claude }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var ownConnections: [HubConnection] {
        connections
            .filter { $0.source == .own }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var macConnections: [HubConnection] {
        connections.filter { $0.source == .mac }
    }

    private var client: HubClient? {
        AccountStore.shared.client
    }

    func load(fresh: Bool = false) async {
#if DEBUG
        if DemoMode.screen == "connections" {
            connections = ConnectionsDemo.connections
            loaded = true
            return
        }
#endif
        guard let client else {
            loadFailure = ConnectionsFailure(message: HubError.notSignedIn.localizedDescription)
            loaded = true
            return
        }
        loading = true
        defer { loading = false }
        let fresh = fresh || Self.stale
        Self.stale = false
        do {
            let list = try await client.connections(fresh: fresh)
            withAnimation {
                connections = list.connections
                loadFailure = nil
                loaded = true
            }
        } catch {
            guard !Self.isCancellation(error) else { return }
            AccountStore.shared.handle(error)
            let failure = ConnectionsFailure(error, while: .load)
            withAnimation {
                if connections.isEmpty {
                    loadFailure = failure
                } else {
                    self.failure = failure
                }
                loaded = true
            }
        }
    }

    func add(name: String, url: URL, transport: String, headers: [String: String]) async throws -> HubConnection? {
        guard let client else { throw HubError.notSignedIn }
        clearMessages()
        let created = try await client.addConnection(name: name, url: url, transport: transport, headers: headers)
        withAnimation {
            if let created {
                replace(created)
            }
            notice = String(localized: "\(created?.title ?? name) is added.")
        }
        if created == nil {
            await load()
        }
        return created
    }

    func login(_ connection: HubConnection) async {
        guard let client, !busy.contains(connection.name) else { return }
        clearMessages()
        busy.insert(connection.name)
        defer { busy.remove(connection.name) }
        do {
            let login = try await client.startConnectionLogin(connection.name)
            guard let scheme = login.url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
                throw HubError.invalidResponse
            }
            if let callback = login.redirect {
                webLogin = ConnectionWebLogin(name: connection.name, title: connection.title, url: login.url, callback: callback)
            } else {
                waitingForClaude = true
                Browser.open(login.url) { [weak self] in
                    Task {
                        await self?.returnedFromBrowser()
                    }
                }
            }
        } catch {
            AccountStore.shared.handle(error)
            show(ConnectionsFailure(error, while: .login))
            if case .server(_, let code, _)? = error as? HubError, code == "not_needed" || code == "not_found" {
                await load(fresh: true)
            }
        }
    }

    func finishLogin(_ login: ConnectionWebLogin, callback: String) async {
        guard let client else { return }
        busy.insert(login.name)
        defer { busy.remove(login.name) }
        do {
            let connection = try await client.finishConnectionLogin(login.name, callback: callback)
            if let connection {
                withAnimation {
                    replace(connection)
                }
            }
            switch connection?.status {
            case .failed:
                show(ConnectionsFailure(message: String(localized: "Signed in, but the server does not answer."), detail: connection?.error))
            case .needsAuth:
                show(ConnectionsFailure(message: String(localized: "The sign-in did not finish.")))
            case .connected:
                withAnimation {
                    notice = String(localized: "\(login.title) is connected.")
                }
            default:
                break
            }
            await load()
        } catch {
            AccountStore.shared.handle(error)
            show(ConnectionsFailure(error, while: .finish))
            await load()
        }
    }

    func cancelLogin() {
        webLogin = nil
    }

    func logout(_ connection: HubConnection) async {
        guard let client, !busy.contains(connection.name) else { return }
        clearMessages()
        busy.insert(connection.name)
        defer { busy.remove(connection.name) }
        do {
            try await client.logoutConnection(connection.name)
            withAnimation {
                notice = String(localized: "Signed out of \(connection.title).")
            }
        } catch {
            AccountStore.shared.handle(error)
            show(ConnectionsFailure(error, while: .logout))
        }
        await load(fresh: true)
    }

    func remove(_ connection: HubConnection) async {
        guard let client, !busy.contains(connection.name) else { return }
        clearMessages()
        busy.insert(connection.name)
        defer { busy.remove(connection.name) }
        do {
            try await client.removeConnection(connection.name)
            withAnimation {
                connections.removeAll { $0.name == connection.name }
                notice = String(localized: "\(connection.title) is removed.")
            }
        } catch {
            AccountStore.shared.handle(error)
            show(ConnectionsFailure(error, while: .remove))
        }
        await load()
    }

    func setConfirm(_ connection: HubConnection, _ confirm: HubConnection.Confirm) async {
        guard !saving.contains(connection.name), let index = connections.firstIndex(where: { $0.name == connection.name }) else { return }
        let previous = connections[index].confirm
        guard previous != confirm else { return }
        clearMessages()
        saving.insert(connection.name)
        defer { saving.remove(connection.name) }
        connections[index].confirm = confirm
#if DEBUG
        if DemoMode.screen == "connections" {
            try? await Task.sleep(for: .milliseconds(300))
            return
        }
#endif
        do {
            guard let client else { throw HubError.notSignedIn }
            if let updated = try await client.setConnectionConfirm(connection.name, confirm) {
                replace(updated)
            }
        } catch {
            AccountStore.shared.handle(error)
            if let index = connections.firstIndex(where: { $0.name == connection.name }) {
                connections[index].confirm = previous
            }
            show(ConnectionsFailure(error, while: .confirm))
        }
    }

    func forget(_ mac: HubMacSummary) async {
        let key = "mac:" + mac.id
        guard !busy.contains(key) else { return }
        clearMessages()
        busy.insert(key)
        defer { busy.remove(key) }
#if DEBUG
        if DemoMode.screen == "connections" {
            return
        }
#endif
        do {
            guard let client else { throw HubError.notSignedIn }
            try await client.forgetMac(mac.id)
            withAnimation {
                notice = String(localized: "\(mac.name) is forgotten. It connects again only when access is turned on there.")
            }
        } catch {
            AccountStore.shared.handle(error)
            show(ConnectionsFailure(error, while: .forget))
        }
        await load(fresh: true)
    }

    func returnedFromBrowser() async {
        guard waitingForClaude else { return }
        waitingForClaude = false
        await load(fresh: true)
    }

    func manageAtClaude() {
        waitingForClaude = true
        Browser.open(Browser.claudeConnectors) { [weak self] in
            Task {
                await self?.returnedFromBrowser()
            }
        }
    }

    func clearMessages() {
        withAnimation {
            failure = nil
            notice = nil
        }
    }

    private func show(_ failure: ConnectionsFailure) {
        withAnimation {
            notice = nil
            self.failure = failure
        }
    }

    private func replace(_ connection: HubConnection) {
        if let index = connections.firstIndex(where: { $0.name == connection.name }) {
            connections[index] = connection
        } else {
            connections.append(connection)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let error = error as? URLError, error.code == .cancelled {
            return true
        }
        return false
    }
}
