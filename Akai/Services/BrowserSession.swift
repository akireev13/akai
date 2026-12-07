import Foundation
import WebKit
import Network

@MainActor
final class BrowserSession {
    static let shared = BrowserSession()

    enum Route: Equatable {
        case hub
        case direct
    }

    struct Unavailable: LocalizedError {
        var detail: String?

        var errorDescription: String? {
            if let detail, !detail.isEmpty {
                return String(localized: "The browser could not connect through your server: \(detail)")
            }
            return String(localized: "The browser could not connect through your server.")
        }
    }

    private static let storeIdentifier = UUID(uuidString: "5F0C2B8E-7A41-4C3D-9E26-B1D84A6F3C17")!

    private var relay: ClaudeLoginRelay?
    private var server: URL?
    private var route: Route?
    private var preparing: Task<Route, Error>?
    private lazy var persistentStore = WKWebsiteDataStore(forIdentifier: Self.storeIdentifier)
    private lazy var directStore = WKWebsiteDataStore.nonPersistent()

    var lastFailure: String? {
        relay?.lastFailure
    }

    private(set) var localPort: UInt16?

    func store(for route: Route) -> WKWebsiteDataStore {
        route == .hub ? persistentStore : directStore
    }

    func prepare() async throws -> Route {
        if let preparing {
            return try await preparing.value
        }
        let task = Task { try await self.connect() }
        preparing = task
        defer { preparing = nil }
        return try await task.value
    }

    func revive() {
        relay?.revive()
    }

    func reset() {
        relay?.stop()
        relay = nil
        route = nil
        server = nil
    }

    private func connect() async throws -> Route {
        guard let client = AccountStore.shared.client else {
#if DEBUG
            if DemoMode.isOn {
                return .direct
            }
#endif
            throw HubError.notSignedIn
        }
        if server != client.baseURL {
            reset()
        }
        if let route {
            if route == .direct || relay?.isListening == true {
                return route
            }
            relay?.revive()
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                if relay?.isListening == true {
                    return route
                }
            }
        }
        relay?.stop()
        relay = nil
        route = nil
        let capabilities = try await client.capabilities()
        guard capabilities.features["hub_browser"] == true else {
            server = client.baseURL
            route = .direct
            return .direct
        }
        let answer = try await client.browser()
        guard let proxy = answer.proxy else {
            server = client.baseURL
            route = .direct
            return .direct
        }
        let host = ClaudeConnectView.proxyHost(proxy.host)
        guard let relay = ClaudeLoginRelay(host: host, port: proxy.port, pin: proxy.trusted ? nil : proxy.certSHA256) else {
            throw Unavailable()
        }
        let port: UInt16
        do {
            port = try await relay.start()
        } catch {
            relay.stop()
            throw Unavailable(detail: error.localizedDescription)
        }
        guard let local = NWEndpoint.Port(rawValue: port) else {
            relay.stop()
            throw Unavailable()
        }
        let configuration = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: local), tlsOptions: nil)
        if let username = proxy.username, !username.isEmpty {
            configuration.applyCredential(username: username, password: proxy.password ?? "")
        }
        persistentStore.proxyConfigurations = [configuration]
        localPort = port
        self.relay = relay
        server = client.baseURL
        route = .hub
        return .hub
    }
}
