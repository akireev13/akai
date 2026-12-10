import Foundation

enum HubError: LocalizedError, Equatable {
    case unauthorized
    case server(status: Int, code: String?, message: String?)
    case invalidResponse
    case notSignedIn

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return String(localized: "This device was signed out. Sign in again.")
        case .server(let status, let code, let message):
            switch code {
            case "invite_invalid":
                return String(localized: "The code is wrong, used or expired.")
            case "too_many_attempts":
                return String(localized: "Too many attempts. Wait a few minutes and try again.")
            case "too_many_devices":
                return String(localized: "This account already has 10 devices. Remove one in Devices.")
            case "not_allowed":
                return String(localized: "This Google account is not allowed on the server. Ask the admin.")
            case "email_unverified":
                return String(localized: "This Google account has no confirmed email.")
            case "google_not_configured":
                return String(localized: "Google sign-in is not set up on the server yet.")
            case "too_large":
                return String(localized: "The file is too large (up to 100 MB).")
            default:
                if let message, !message.isEmpty {
                    return message
                }
                return String(localized: "Server error \(status).")
            }
        case .invalidResponse:
            return String(localized: "Unexpected answer from the server.")
        case .notSignedIn:
            return String(localized: "Not signed in.")
        }
    }
}

final class HubClient: @unchecked Sendable {
    let baseURL: URL
    let apiKey: String?
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(baseURL: URL, apiKey: String?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.session = session
    }

    convenience init(_ credentials: HubCredentials) {
        self.init(baseURL: credentials.baseURL, apiKey: credentials.apiKey)
    }

    func url(_ path: String, query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        var base = components.path
        while base.hasSuffix("/") {
            base.removeLast()
        }
        components.percentEncodedPath = base + path
        components.queryItems = query.isEmpty ? nil : query
        return components.url ?? baseURL
    }

    func request(_ method: String, _ path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil, timeout: TimeInterval = 60) -> URLRequest {
        var request = URLRequest(url: url(path, query: query))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppLanguage.code, forHTTPHeaderField: "Accept-Language")
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Timezone")
        if let apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: json)
        }
        return request
    }

    func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw HubError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                throw HubError.unauthorized
            }
            var code: String?
            var message: String?
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let error = object["error"] as? [String: Any] {
                    code = error["code"] as? String
                    message = error["message"] as? String
                } else {
                    code = object["reason"] as? String
                    message = object["message"] as? String
                }
            }
            throw HubError.server(status: http.statusCode, code: code, message: message)
        }
    }

    func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil, timeout: TimeInterval = 60, as type: T.Type = T.self) async throws -> T {
        let (data, response) = try await session.data(for: request(method, path, query: query, json: json, timeout: timeout))
        try check(response, data: data)
        if T.self == HubEmpty.self, data.isEmpty {
            return try decoder.decode(T.self, from: Data("{}".utf8))
        }
        return try decoder.decode(T.self, from: data)
    }

    func perform(_ method: String, _ path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil) async throws {
        let (data, response) = try await session.data(for: request(method, path, query: query, json: json))
        try check(response, data: data)
    }

    func health() async -> Bool {
        var request = URLRequest(url: url("/health"))
        request.timeoutInterval = 10
        guard let result = try? await session.data(for: request), let http = result.1 as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
    }

    func capabilities() async throws -> HubCapabilities {
        try await send("GET", "/v1/capabilities")
    }

    func me() async throws -> HubMe {
        try await send("GET", "/x/me")
    }

    func limits(refresh: Bool = false) async throws -> HubLimits {
        try await send("GET", "/x/limits", query: refresh ? [URLQueryItem(name: "refresh", value: "1")] : [], timeout: refresh ? 45 : 60)
    }

    func setDisplay(_ display: String) async throws -> String? {
        let me: HubMe = try await send("PUT", "/x/me", json: ["display": display])
        return me.display
    }

    func setLevel(_ level: String) async throws {
        try await perform("PUT", "/x/level", json: ["level": level])
    }

    func setEffort(_ effort: String, level: String) async throws {
        try await perform("PUT", "/x/effort", json: ["effort": effort, "level": level])
    }

    func sessions() async throws -> [HubSession] {
        let list: HubList<HubSession> = try await send("GET", "/api/sessions", query: [URLQueryItem(name: "limit", value: "500")])
        return list.data
    }

    func session(_ id: String) async throws -> HubSession {
        let envelope: HubSessionEnvelope = try await send("GET", "/api/sessions/\(id)")
        return envelope.session
    }

    func createSession(title: String?, projectID: String? = nil) async throws -> String {
        var body: [String: Any] = [:]
        if let title, !title.isEmpty {
            body["title"] = title
        }
        if let projectID {
            body["project_id"] = projectID
        }
        let created: HubSessionCreated = try await send("POST", "/api/sessions", json: body)
        return created.id
    }

    func updateSession(_ id: String, fields: [String: Any]) async throws {
        try await perform("PATCH", "/api/sessions/\(id)", json: fields)
    }

    func forkSession(_ id: String, beforeMessageID: String) async throws -> String {
        let created: HubSessionCreated = try await send("POST", "/api/sessions/\(id)/fork", json: ["before_message_id": beforeMessageID])
        return created.id
    }

    func deleteSession(_ id: String) async throws {
        try await perform("DELETE", "/api/sessions/\(id)")
    }

    func messages(_ sessionID: String) async throws -> [HubHistoryRow] {
        let list: HubList<HubHistoryRow> = try await send("GET", "/api/sessions/\(sessionID)/messages")
        return list.data
    }

    func startRun(input: String, sessionID: String?, attachments: [String], folders: [[String: String]] = [], model: String?, effort: String? = nil, history: [[String: String]]?, voice: Bool = false, join: Bool = false, projectID: String? = nil) async throws -> HubRunStarted {
        var body: [String: Any] = ["input": input]
        if voice {
            body["voice"] = true
        }
        if join {
            body["join"] = true
        }
        if let sessionID {
            body["session_id"] = sessionID
        } else if let projectID {
            body["project_id"] = projectID
        }
        if !attachments.isEmpty || !folders.isEmpty {
            body["attachments"] = attachments.map { ["path": $0] } + folders
        }
        if let model {
            body["model"] = model
        }
        if let effort {
            body["effort"] = effort
        }
        if let history, !history.isEmpty {
            body["conversation_history"] = history
        }
        return try await send("POST", "/v1/runs", json: body)
    }

    func runStatus(_ runID: String, wait: Int = 0) async throws -> HubRunStatus {
        let query = wait > 0 ? [URLQueryItem(name: "wait", value: String(wait))] : []
        return try await send("GET", "/v1/runs/\(runID)", query: query, timeout: TimeInterval(wait + 30))
    }

    func stopRun(_ runID: String) async throws {
        var stop = self.request("POST", "/v1/runs/\(runID)/stop")
        stop.timeoutInterval = 5
        let (data, response) = try await session.data(for: stop)
        try check(response, data: data)
    }

    func answerApproval(_ runID: String, promptID: String, choice: String) async throws {
        try await perform("POST", "/v1/runs/\(runID)/approval", json: ["request_id": promptID, "execution_generation": 0, "choice": choice])
    }

    func answerClarify(_ runID: String, promptID: String, answer: String) async throws {
        try await perform("POST", "/v1/runs/\(runID)/clarify", json: ["request_id": promptID, "execution_generation": 0, "answer": answer])
    }

    func stopBackground(_ sessionID: String, taskID: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let taskID {
            body["task_id"] = taskID
        }
        try await perform("POST", "/api/sessions/\(sessionID)/background/stop", json: body)
    }

    func runEvents(_ runID: String, after seq: Int?) -> AsyncThrowingStream<HubRunEvent, Error> {
        var events = self.request("GET", "/v1/runs/\(runID)/events", timeout: 120)
        if let seq {
            events.setValue(String(seq), forHTTPHeaderField: "Last-Event-ID")
        }
        return stream(events)
    }

    func personEvents() -> AsyncThrowingStream<HubRunEvent, Error> {
        stream(request("GET", "/x/events", timeout: 120))
    }

    private func stream(_ request: URLRequest) -> AsyncThrowingStream<HubRunEvent, Error> {
        let session = session
        let decoder = decoder
        var events = request
        events.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let prepared = events
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: prepared)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        throw http.statusCode == 401 ? HubError.unauthorized : HubError.server(status: http.statusCode, code: nil, message: nil)
                    }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let data = payload.data(using: .utf8), let event = try? decoder.decode(HubRunEvent.self, from: data) else { continue }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func upload(data: Data, filename: String, mime: String) async throws -> HubFile {
        let boundary = "akai-\(UUID().uuidString)"
        var upload = self.request("POST", "/x/files", timeout: 600)
        upload.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let encodedName = filename.addingPercentEncoding(withAllowedCharacters: allowed) ?? "file"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(encodedName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (responseData, response) = try await session.upload(for: upload, from: body)
        try check(response, data: responseData)
        let saved = try decoder.decode(HubUpload.self, from: responseData)
        guard let file = saved.files.first else { throw HubError.invalidResponse }
        return file
    }

    func claudeStatus(fresh: Bool = false) async throws -> HubClaudeStatus {
        try await send("GET", "/x/claude", query: fresh ? [URLQueryItem(name: "fresh", value: "1")] : [], timeout: 90)
    }

    func claudeReconnect() async throws -> HubReconnect {
        try await send("POST", "/x/claude/reconnect", timeout: 90)
    }

    func browser() async throws -> HubBrowser {
        try await send("GET", "/x/browser")
    }

    func claudeCode(_ code: String) async throws -> HubCodeResult {
        let (data, response) = try await session.data(for: request("POST", "/x/claude/code", json: ["code": code], timeout: 120))
        if let http = response as? HTTPURLResponse, http.statusCode == 400, let result = try? decoder.decode(HubCodeResult.self, from: data) {
            return result
        }
        try check(response, data: data)
        return try decoder.decode(HubCodeResult.self, from: data)
    }

    func claudeLogout() async throws {
        try await perform("POST", "/x/logout")
    }

    func devices() async throws -> [HubDevice] {
        let list: HubList<HubDevice> = try await send("GET", "/api/devices")
        return list.data
    }

    func pairCode() async throws -> HubPairCode {
        try await send("POST", "/api/devices/pair")
    }

    func addDevice(name: String) async throws -> HubKey {
        try await send("POST", "/api/devices", json: ["name": name])
    }

    func revokeDevice(_ id: Int) async throws {
        try await perform("DELETE", "/api/devices/\(id)")
    }

    func pair(code: String?, invite: String?, device: String) async throws -> HubKey {
        var body: [String: Any] = ["device": device]
        if let code {
            body["code"] = code
        }
        if let invite {
            body["invite"] = invite
        }
        return try await send("POST", "/x/pair", json: body)
    }

    func googleSignIn(idToken: String, device: String, deviceID: String) async throws -> HubKey {
        try await send("POST", "/x/auth/google", json: ["id_token": idToken, "device": device, "device_id": deviceID])
    }
}
