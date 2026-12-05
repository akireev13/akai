import Foundation

struct HubConnection: Decodable, Identifiable, Hashable {
    enum Source: String, Hashable {
        case claude = "claude.ai"
        case own
        case mac
    }

    enum Confirm: String, Hashable {
        case ask
        case never
    }

    enum Status: String, Hashable {
        case connected
        case needsAuth = "needs_auth"
        case failed
        case pending
        case offline
        case unknown
    }

    static let claudePrefix = "claude.ai "
    static let macName = "mac"

    let name: String
    let title: String
    let source: Source
    let url: URL?
    let transport: String
    let status: Status
    let error: String?
    var confirm: Confirm?
    let macs: [HubMacSummary]

    var id: String {
        name
    }

    var host: String? {
        guard let host = url?.host(percentEncoded: false), !host.isEmpty else { return nil }
        return host
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let name = c.string("name"), !name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "connection without name"))
        }
        self.name = name
        let managed = name.hasPrefix(Self.claudePrefix)
        source = c.string("source").flatMap(Source.init(rawValue:)) ?? (managed ? .claude : .own)
        let title = c.string("title") ?? ""
        if title.isEmpty {
            self.title = managed ? String(name.dropFirst(Self.claudePrefix.count)) : name
        } else {
            self.title = title
        }
        url = c.string("url").flatMap(URL.init(string:))
        transport = c.string("transport") ?? "http"
        status = c.string("status").flatMap(Status.init(rawValue:)) ?? .unknown
        let error = c.string("error")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.error = error.isEmpty ? nil : error
        confirm = c.string("confirm").flatMap(Confirm.init(rawValue:))
        macs = (c.decode("macs", as: [Lenient<HubMacSummary>].self) ?? []).compactMap(\.value)
    }
}

struct HubMacSummary: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let online: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "mac without id"))
        }
        self.id = id
        let name = c.string("name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = name.isEmpty ? "Mac" : name
        online = c.bool("online") ?? false
    }
}

struct HubConnectionList: Decodable {
    let connections: [HubConnection]
    let checkedAt: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        connections = (c.decode("connections", as: [Lenient<HubConnection>].self) ?? []).compactMap(\.value)
        checkedAt = hubDate(c.double("checked_at"))
    }
}

struct HubConnectionLogin: Decodable {
    let mode: String
    let url: URL
    let callback: String?
    let expiresIn: Int?

    var redirect: String? {
        guard mode == "redirect", let callback, !callback.isEmpty else { return nil }
        return callback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let raw = c.string("url"), let url = URL(string: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "sign-in without url"))
        }
        self.url = url
        mode = c.string("mode") ?? ""
        callback = c.string("callback")
        expiresIn = c.int("expires_in")
    }
}

struct HubConnectionEnvelope: Decodable {
    let connection: HubConnection?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        connection = c.decode("connection", as: HubConnection.self)
    }
}

extension HubClient {
    func connections(fresh: Bool = false) async throws -> HubConnectionList {
        try await send("GET", "/x/connections", query: fresh ? [URLQueryItem(name: "fresh", value: "1")] : [], timeout: 120)
    }

    func addConnection(name: String, url: URL, transport: String, headers: [String: String]) async throws -> HubConnection? {
        var body: [String: Any] = ["name": name, "url": url.absoluteString, "transport": transport]
        if !headers.isEmpty {
            body["headers"] = headers
        }
        let created: HubConnectionEnvelope = try await send("POST", "/x/connections", json: body, timeout: 120)
        return created.connection
    }

    func removeConnection(_ name: String) async throws {
        _ = try await send("DELETE", Self.connectionPath(name), timeout: 120, as: HubEmpty.self)
    }

    func startConnectionLogin(_ name: String) async throws -> HubConnectionLogin {
        try await send("POST", Self.connectionPath(name, "login"), timeout: 120)
    }

    func finishConnectionLogin(_ name: String, callback: String) async throws -> HubConnection? {
        let result: HubConnectionEnvelope = try await send("POST", Self.connectionPath(name, "callback"), json: ["url": callback], timeout: 150)
        return result.connection
    }

    func setConnectionConfirm(_ name: String, _ confirm: HubConnection.Confirm) async throws -> HubConnection? {
        let result: HubConnectionEnvelope = try await send("PUT", Self.connectionPath(name, "confirm"), json: ["confirm": confirm.rawValue], timeout: 60)
        return result.connection
    }

    func forgetMac(_ id: String) async throws {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = id.addingPercentEncoding(withAllowedCharacters: unreserved) ?? id
        _ = try await send("DELETE", "/x/macs/\(encoded)", timeout: 60, as: HubEmpty.self)
    }

    func logoutConnection(_ name: String) async throws {
        _ = try await send("POST", Self.connectionPath(name, "logout"), timeout: 120, as: HubEmpty.self)
    }

    private static func connectionPath(_ name: String, _ action: String? = nil) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = name.addingPercentEncoding(withAllowedCharacters: unreserved) ?? name
        guard let action else { return "/x/connections/\(encoded)" }
        return "/x/connections/\(encoded)/\(action)"
    }
}
