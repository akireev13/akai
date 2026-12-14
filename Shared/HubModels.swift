import Foundation

struct HubCredentials: Codable, Equatable {
    var baseURL: URL
    var apiKey: String
    var name: String?
    var display: String?
    var email: String?
}

struct HubList<Item: Decodable>: Decodable {
    let data: [Item]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        for key in ["data", "sessions", "items", "messages", "files"] {
            if let items = try? container.decode([Lenient<Item>].self, forKey: DynamicKey(key)) {
                data = items.compactMap(\.value)
                return
            }
        }
        data = []
    }
}

struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct DynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer where Key == DynamicKey {
    func string(_ key: String) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: DynamicKey(key)) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: DynamicKey(key)) {
            return String(value)
        }
        return nil
    }

    func double(_ key: String) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: DynamicKey(key)) {
            return value
        }
        if let text = try? decodeIfPresent(String.self, forKey: DynamicKey(key)) {
            if let number = Double(text) {
                return number
            }
            return ISO8601DateFormatter().date(from: text)?.timeIntervalSince1970
        }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: DynamicKey(key)) {
            return value
        }
        if let value = try? decodeIfPresent(Double.self, forKey: DynamicKey(key)) {
            return Int(value)
        }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        if let value = try? decodeIfPresent(Bool.self, forKey: DynamicKey(key)) {
            return value
        }
        if let value = try? decodeIfPresent(Int.self, forKey: DynamicKey(key)) {
            return value != 0
        }
        if let value = try? decodeIfPresent(String.self, forKey: DynamicKey(key)) {
            return ["1", "true", "yes"].contains(value.lowercased())
        }
        return nil
    }

    func strings(_ key: String) -> [String]? {
        try? decodeIfPresent([String].self, forKey: DynamicKey(key))
    }

    func decode<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        try? decodeIfPresent(T.self, forKey: DynamicKey(key))
    }
}

func hubDate(_ seconds: Double?) -> Date? {
    guard let seconds else { return nil }
    return Date(timeIntervalSince1970: seconds > 100_000_000_000 ? seconds / 1000 : seconds)
}

struct HubRunRef: Codable, Hashable {
    enum Status: String, Codable {
        case queued
        case running
        case waiting = "waiting_for_approval"
    }

    var runID: String
    var status: Status
    var kind: String?

    init(runID: String, status: Status, kind: String? = nil) {
        self.runID = runID
        self.status = status
        self.kind = kind
    }

    var isWake: Bool {
        kind == "wake"
    }

    enum CodingKeys: String, CodingKey {
        case runID = "run_id"
        case status
        case kind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("run_id") ?? c.string("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "run without id"))
        }
        runID = id
        status = c.string("status").flatMap(Status.init(rawValue:)) ?? .running
        kind = c.string("kind")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(runID, forKey: .runID)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(kind, forKey: .kind)
    }
}

struct HubBackgroundTask: Hashable, Identifiable, Decodable {
    var id: String
    var description: String
    var startedAt: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("task_id") ?? c.string("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "background task without id"))
        }
        self.id = id
        description = (c.string("description") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        startedAt = hubDate(c.double("started_at"))
    }
}

struct HubSession: Decodable, Identifiable, Hashable {
    var id: String
    var title: String
    var preview: String
    var updatedAt: Date
    var pinned: Bool
    var unread: Bool
    var archived: Bool
    var hidden: Bool
    var runs: [HubRunRef]
    var background: [HubBackgroundTask]
    var projectID: String?
    var groupID: String?
    var groupBy: String?
    var level: String?
    var effort: String?

    init(id: String, title: String, preview: String = "", updatedAt: Date = .now, pinned: Bool = false, unread: Bool = false, runs: [HubRunRef] = [], background: [HubBackgroundTask] = [], projectID: String? = nil, groupID: String? = nil, groupBy: String? = nil, level: String? = nil, effort: String? = nil) {
        self.id = id
        self.title = title
        self.preview = preview
        self.updatedAt = updatedAt
        self.pinned = pinned
        self.unread = unread
        self.archived = false
        self.hidden = false
        self.runs = runs
        self.background = background
        self.projectID = projectID
        self.groupID = groupID
        self.groupBy = groupBy
        self.level = level
        self.effort = effort
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id") ?? c.string("session_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "session without id"))
        }
        self.id = id
        title = c.string("title") ?? c.string("name") ?? ""
        preview = c.string("preview") ?? ""
        updatedAt = hubDate(c.double("last_active") ?? c.double("updated_at") ?? c.double("started_at")) ?? .distantPast
        pinned = c.bool("pinned") ?? false
        unread = c.bool("unread") ?? false
        archived = c.bool("archived") ?? false
        hidden = c.bool("hidden") ?? false
        runs = c.decode("runs", as: [Lenient<HubRunRef>].self)?.compactMap(\.value) ?? []
        background = c.decode("background", as: [Lenient<HubBackgroundTask>].self)?.compactMap(\.value) ?? []
        let project = c.string("project_id") ?? ""
        projectID = project.isEmpty ? nil : project
        let group = c.string("group_id") ?? ""
        groupID = group.isEmpty || projectID == nil ? nil : group
        groupBy = groupID == nil ? nil : c.string("group_by")
        level = c.string("level")
        effort = c.string("effort")
    }
}

struct HubSessionEnvelope: Decodable {
    let session: HubSession

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        if let session = c.decode("session", as: HubSession.self) {
            self.session = session
        } else {
            session = try HubSession(from: decoder)
        }
    }
}

struct HubSessionCreated: Decodable {
    let id: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        if let id = c.string("id") ?? c.string("session_id") {
            self.id = id
        } else if let session = c.decode("session", as: HubSession.self) {
            id = session.id
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no session id"))
        }
    }
}

struct HubFile: Decodable, Hashable {
    var name: String
    var path: String?
    var size: Int64?
    var mime: String?
    var url: URL?
    var modified: Double?
    var etag: String?
    var kind: String?
    var folder: String?
    var mac: String?
    var macName: String?

    init(name: String, path: String? = nil, size: Int64? = nil, mime: String? = nil, url: URL? = nil, modified: Double? = nil, etag: String? = nil) {
        self.name = name
        self.path = path
        self.size = size
        self.mime = mime
        self.url = url
        self.modified = modified
        self.etag = etag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        path = c.string("path")
        name = c.string("name") ?? path?.split(separator: "/").last.map(String.init) ?? "file"
        size = c.double("size").map { Int64($0) }
        mime = c.string("mime")
        url = c.string("url").flatMap(URL.init(string:))
        modified = c.double("modified")
        etag = c.string("etag")
        kind = c.string("kind")
        folder = c.string("folder")
        mac = c.string("mac")
        macName = c.string("mac_name")
    }
}

struct HubUpload: Decodable {
    let files: [HubFile]
}

struct HubHistoryRow: Decodable {
    struct ToolCall: Decodable {
        let id: String
        let name: String
        let preview: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: DynamicKey.self)
            id = c.string("id") ?? UUID().uuidString
            let function = try? c.nestedContainer(keyedBy: DynamicKey.self, forKey: DynamicKey("function"))
            name = function?.string("name") ?? "tool"
            var preview = ""
            if let arguments = function?.string("arguments"), let data = arguments.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                preview = object["preview"] as? String ?? ""
            }
            self.preview = preview
        }
    }

    let id: String
    let role: String
    let text: String
    let images: [URL]
    let attachments: [HubFile]
    let createdAt: Date?
    let runID: String?
    let joinedRunID: String?
    let wake: Bool
    struct Prompt: Decodable {
        let id: String
        let approval: Bool
        let text: String
        let choices: [String]
        let multiSelect: Bool
        let answer: String?
        let answered: Bool
        let anchor: Int?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: DynamicKey.self)
            guard let id = c.string("prompt_id") ?? c.string("id") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no prompt id"))
            }
            self.id = id
            approval = c.string("kind") == "approval"
            text = c.string("question") ?? c.string("description") ?? ""
            choices = c.strings("choices") ?? []
            multiSelect = c.bool("multi_select") ?? false
            answer = c.string("answer")
            answered = c.string("state") == "answered"
            anchor = c.int("anchor")
        }
    }

    let toolCalls: [ToolCall]
    let toolCallID: String?
    let toolFailed: Bool
    let prompts: [Prompt]
    let limit: HubLimitNotice?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        id = c.string("id") ?? UUID().uuidString
        role = (c.string("role") ?? c.string("author") ?? "").lowercased()
        var text = ""
        var images: [URL] = []
        if let plain = try? c.decodeIfPresent(String.self, forKey: DynamicKey("content")) {
            text = plain
        } else if var parts = try? c.nestedUnkeyedContainer(forKey: DynamicKey("content")) {
            while !parts.isAtEnd {
                guard let part = try? parts.nestedContainer(keyedBy: DynamicKey.self) else {
                    _ = try? parts.decode(Lenient<String>.self)
                    continue
                }
                let type = part.string("type") ?? ""
                if ["text", "input_text", "output_text"].contains(type) {
                    text += part.string("text") ?? ""
                } else if ["image", "image_url", "input_image"].contains(type) {
                    if let url = part.string("image_url").flatMap(URL.init(string:)) {
                        images.append(url)
                    } else if let nested = try? part.nestedContainer(keyedBy: DynamicKey.self, forKey: DynamicKey("image_url")),
                              let url = nested.string("url").flatMap(URL.init(string:)) {
                        images.append(url)
                    } else if let url = part.string("url").flatMap(URL.init(string:)) {
                        images.append(url)
                    }
                }
            }
        } else if let plain = c.string("text") {
            text = plain
        }
        self.text = text
        self.images = images
        attachments = c.decode("attachments", as: [Lenient<HubFile>].self)?.compactMap(\.value) ?? []
        createdAt = hubDate(c.double("created_at") ?? c.double("timestamp"))
        runID = c.string("run_id")
        joinedRunID = c.string("joined_run_id")
        wake = c.bool("wake") ?? false
        toolCalls = c.decode("tool_calls", as: [Lenient<ToolCall>].self)?.compactMap(\.value) ?? []
        toolCallID = c.string("tool_call_id")
        let error = c.string("error")
        toolFailed = !(error ?? "").isEmpty
        prompts = c.decode("prompts", as: [Lenient<Prompt>].self)?.compactMap(\.value) ?? []
        limit = c.decode("limit", as: HubLimitNotice.self)
    }
}

struct HubRunStarted: Decodable {
    let runID: String
    let sessionID: String?
    let status: String?
    let joined: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let run = c.string("run_id") ?? c.string("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no run id"))
        }
        runID = run
        sessionID = c.string("session_id")
        status = c.string("status")
        joined = c.string("joined")
    }
}

struct HubPrompt: Decodable, Hashable {
    enum Kind: String, Hashable {
        case approval
        case clarify
    }

    var kind: Kind
    var id: String
    var text: String
    var choices: [String]
    var multiSelect: Bool
    var connection: String?

    init(kind: Kind, id: String, text: String, choices: [String], multiSelect: Bool, connection: String? = nil) {
        self.kind = kind
        self.id = id
        self.text = text
        self.choices = choices
        self.multiSelect = multiSelect
        self.connection = connection
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("prompt_id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no prompt id"))
        }
        self.id = id
        kind = (c.string("kind") == "approval") ? .approval : .clarify
        text = c.string("question") ?? c.string("description") ?? c.string("command") ?? ""
        choices = c.strings("choices") ?? []
        multiSelect = c.bool("multi_select") ?? false
        connection = c.string("connection")
    }
}

struct HubRunEvent: Decodable {
    let event: String
    let seq: Int?
    let delta: String?
    let output: String?
    let tool: String?
    let preview: String?
    let toolCallID: String?
    let failed: Bool
    let promptID: String?
    let text: String?
    let choices: [String]
    let multiSelect: Bool
    let connection: String?
    let sessionID: String?
    let files: [HubFile]
    let file: HubFile?
    let joinedRunID: String?
    let userMessageID: String?
    let messageID: String?
    let followupRunID: String?
    let timestamp: Double?
    let runID: String?
    let kind: String?
    let background: [HubBackgroundTask]?
    let display: String?
    let level: String?
    let effort: String?
    let projectID: String?
    let carriesGroup: Bool
    let groupID: String?
    let groupBy: String?
    let limit: HubLimitNotice?
    let limits: HubLimits?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        event = (c.string("type") ?? c.string("event") ?? "").lowercased()
        timestamp = c.double("timestamp")
        let data = try? c.nestedContainer(keyedBy: DynamicKey.self, forKey: DynamicKey("data"))
        var files = c.decode("files", as: [Lenient<HubFile>].self)?.compactMap(\.value) ?? []
        if files.isEmpty, let data {
            files = data.decode("files", as: [Lenient<HubFile>].self)?.compactMap(\.value) ?? []
        }
        self.files = files
        if event == "file.created" {
            if c.string("path") != nil || c.string("url") != nil {
                file = try? HubFile(from: decoder)
            } else {
                file = c.decode("data", as: HubFile.self).flatMap { $0.path != nil || $0.url != nil ? $0 : nil }
            }
        } else {
            file = nil
        }
        seq = c.int("seq")
        delta = c.string("delta") ?? c.string("text")
        output = c.string("output")
        tool = c.string("tool") ?? c.string("tool_name") ?? c.string("name")
        preview = c.string("preview") ?? c.string("detail")
        toolCallID = c.string("tool_call_id")
        if let flag = c.bool("error") {
            failed = flag
        } else {
            failed = !(c.string("error") ?? "").isEmpty
        }
        promptID = c.string("prompt_id")
        text = c.string("question") ?? c.string("description") ?? c.string("summary") ?? c.string("command") ?? c.string("message")
        choices = c.strings("choices") ?? []
        multiSelect = c.bool("multi_select") ?? false
        connection = c.string("connection")
        sessionID = c.string("session_id")
        joinedRunID = c.string("joined_run_id")
        userMessageID = c.string("user_message_id")
        messageID = c.string("message_id")
        followupRunID = c.string("followup_run_id")
        runID = c.string("run_id")
        kind = c.string("kind")
        display = c.string("display")
        level = c.string("level")
        effort = c.string("effort")
        projectID = c.string("project_id")
        carriesGroup = c.contains(DynamicKey("group_id"))
        let group = c.string("group_id") ?? ""
        groupID = group.isEmpty ? nil : group
        groupBy = groupID == nil ? nil : c.string("group_by")
        background = c.decode("background", as: [Lenient<HubBackgroundTask>].self)?.compactMap(\.value) ?? c.decode("tasks", as: [Lenient<HubBackgroundTask>].self)?.compactMap(\.value)
        limit = c.string("error") == "limit" ? c.decode("limit", as: HubLimitNotice.self) : nil
        limits = c.decode("limits", as: HubLimits.self)
    }
}

struct HubRunStatus: Decodable {
    let status: String
    let output: String?
    let speechText: String?
    let error: String?
    let sessionID: String?
    let pending: [HubPrompt]

    var isTerminal: Bool {
        ["completed", "failed", "cancelled", "canceled", "stopped", "incomplete", "interrupted"].contains(status)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        status = (c.string("status") ?? "unknown").lowercased()
        output = c.string("output")
        speechText = c.string("speech_text")
        error = c.string("error")
        sessionID = c.string("session_id")
        pending = c.decode("pending_controls", as: [Lenient<HubPrompt>].self)?.compactMap(\.value) ?? []
    }
}

struct HubLevel: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let efforts: [String]
    let defaultEffort: String?
    let effort: String?

    static let allEfforts = ["low", "medium", "high", "xhigh", "max"]

    static let defaults = [
        HubLevel(id: "sonnet", title: "Sonnet", defaultEffort: "high"),
        HubLevel(id: "opus", title: "Opus", defaultEffort: "xhigh"),
        HubLevel(id: "fable", title: "Fable", defaultEffort: "xhigh"),
    ]

    init(id: String, title: String, efforts: [String] = HubLevel.allEfforts, defaultEffort: String?, effort: String? = nil) {
        self.id = id
        self.title = title
        self.efforts = efforts
        self.defaultEffort = defaultEffort
        self.effort = effort
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no level id"))
        }
        let known = HubLevel.defaults.first { $0.id == id }
        self.id = id
        title = c.string("title") ?? known?.title ?? id.capitalized
        efforts = c.strings("efforts") ?? known?.efforts ?? HubLevel.allEfforts
        defaultEffort = c.string("default_effort") ?? known?.defaultEffort
        effort = c.string("effort")
    }
}

struct HubClaudeBanner: Decodable, Hashable {
    let state: String
    let title: String
    let text: String
    let action: String
    let loginPending: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        state = c.string("state") ?? ""
        title = c.string("title") ?? ""
        text = c.string("text") ?? ""
        action = c.string("action") ?? ""
        loginPending = c.bool("login_pending") ?? false
    }
}

struct HubClaudeStatus: Decodable, Hashable {
    let state: String
    let connected: Bool
    let email: String?
    let plan: String?
    let expiresAt: Date?
    let loginPending: Bool
    let banner: HubClaudeBanner?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        state = c.string("state") ?? "unknown"
        connected = c.bool("connected") ?? false
        email = c.string("email")
        plan = c.string("plan")
        expiresAt = hubDate(c.double("expires_at"))
        loginPending = c.bool("login_pending") ?? false
        banner = c.decode("banner", as: HubClaudeBanner.self)
    }
}

struct HubLoginProxy: Decodable, Hashable {
    let host: String
    let port: Int
    let username: String?
    let password: String?
    let certSHA256: String?
    let usesTLS: Bool
    let trusted: Bool
    let expiresAt: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let host = c.string("host"), let port = c.int("port") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no proxy"))
        }
        self.host = host
        self.port = port
        username = c.string("username")
        password = c.string("password")
        certSHA256 = c.string("cert_sha256")?.lowercased()
        usesTLS = (c.string("type") ?? "https-connect") != "http-connect"
        trusted = c.bool("trusted") ?? false
        expiresAt = hubDate(c.double("expires_at"))
    }
}

struct HubBrowser: Decodable {
    let proxy: HubLoginProxy?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        proxy = c.decode("proxy", as: HubLoginProxy.self)
    }
}

struct HubReconnect: Decodable {
    let url: URL
    let steps: String?
    let proxy: HubLoginProxy?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let url = c.string("url").flatMap(URL.init(string:)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no url"))
        }
        self.url = url
        if let text = c.string("steps") {
            steps = text
        } else if let list = c.strings("steps") {
            steps = list.joined(separator: "\n")
        } else {
            steps = nil
        }
        proxy = c.decode("proxy", as: HubLoginProxy.self)
    }
}

struct HubMe: Decodable {
    let name: String?
    var display: String?
    let email: String?
    let level: String?
    let effort: String?
    let levels: [HubLevel]
    let fableBlockedUntil: Date?
    let claude: HubClaudeStatus?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        name = c.string("name")
        display = c.string("display")
        email = c.string("email")
        level = c.string("level")
        effort = c.string("effort")
        let levels = c.decode("levels", as: [Lenient<HubLevel>].self)?.compactMap(\.value) ?? []
        self.levels = levels.isEmpty ? HubLevel.defaults : levels
        fableBlockedUntil = hubDate(c.double("fable_blocked_until"))
        claude = c.decode("claude", as: HubClaudeStatus.self)
    }
}

struct HubLimitWindow: Decodable, Identifiable, Hashable {
    let id: String
    let used: Int
    let resetsAt: Date?
    let status: String

    var left: Int {
        max(0, 100 - used)
    }

    init(id: String, used: Int, resetsAt: Date?, status: String) {
        self.id = id
        self.used = min(max(used, 0), 100)
        self.resetsAt = resetsAt
        self.status = status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), let used = c.int("used") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no limit window"))
        }
        self.init(id: id, used: used, resetsAt: hubDate(c.double("resets_at")), status: c.string("status") ?? "allowed")
    }
}

struct HubLimits: Decodable, Hashable {
    let windows: [HubLimitWindow]
    let checkedAt: Date?

    init(windows: [HubLimitWindow], checkedAt: Date?) {
        self.windows = windows
        self.checkedAt = checkedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        windows = c.decode("windows", as: [Lenient<HubLimitWindow>].self)?.compactMap(\.value) ?? []
        checkedAt = hubDate(c.double("checked_at"))
    }
}

struct HubLimitNotice: Codable, Hashable {
    let window: String?
    let resetsAt: Date?
    let text: String

    init(window: String?, resetsAt: Date?, text: String) {
        self.window = window
        self.resetsAt = resetsAt
        self.text = text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        window = c.string("window")
        resetsAt = hubDate(c.double("resets_at"))
        text = c.string("text") ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encodeIfPresent(window, forKey: DynamicKey("window"))
        try c.encodeIfPresent(resetsAt?.timeIntervalSince1970, forKey: DynamicKey("resets_at"))
        try c.encode(text, forKey: DynamicKey("text"))
    }
}

struct HubDevice: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let createdAt: Date?
    let lastSeen: Date?
    let current: Bool
    let via: String?
    let addedBy: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.int("id") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no device id"))
        }
        self.id = id
        name = c.string("name") ?? String(localized: "Device")
        createdAt = hubDate(c.double("created_at"))
        lastSeen = hubDate(c.double("last_seen"))
        current = c.bool("current") ?? false
        via = c.string("via")
        addedBy = c.int("added_by")
    }
}

struct HubPairCode: Decodable {
    let code: String
    let link: URL?
    let expiresAt: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let code = c.string("code") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no code"))
        }
        self.code = code
        link = (c.string("qr") ?? c.string("url")).flatMap(URL.init(string:))
        expiresAt = hubDate(c.double("expires_at"))
    }
}

struct HubKey: Decodable {
    let apiKey: String
    let name: String?
    let display: String?
    let email: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let key = c.string("api_key") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no api key"))
        }
        apiKey = key
        name = c.string("name")
        display = c.string("display")
        email = c.string("email")
    }
}

struct HubCodeResult: Decodable {
    let ok: Bool
    let reason: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        ok = c.bool("ok") ?? false
        reason = c.string("reason")
    }
}

struct HubCapabilities: Decodable {
    let features: [String: Bool]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        var features: [String: Bool] = [:]
        if let nested = try? c.nestedContainer(keyedBy: DynamicKey.self, forKey: DynamicKey("features")) {
            for key in nested.allKeys {
                if let value = try? nested.decode(Bool.self, forKey: key) {
                    features[key.stringValue] = value
                } else if let list = try? nested.decode([String].self, forKey: key) {
                    features[key.stringValue] = !list.isEmpty
                }
            }
        }
        self.features = features
    }
}

struct HubEmpty: Decodable {
    init(from decoder: Decoder) throws {}
}
