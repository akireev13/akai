import Foundation

typealias Conversation = HubSession

extension HubSession {
    var name: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let snippet = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        return snippet.isEmpty ? String(localized: "New chat") : String(snippet.prefix(60))
    }
}

extension HubSession: Encodable {
    enum EncodingKeys: String, CodingKey {
        case id, title, preview, last_active, pinned, unread, archived, hidden
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: EncodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(preview, forKey: .preview)
        try c.encode(updatedAt.timeIntervalSince1970, forKey: .last_active)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(unread, forKey: .unread)
        try c.encode(archived, forKey: .archived)
        try c.encode(hidden, forKey: .hidden)
    }
}

struct ChatAttachment: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var mime: String?
    var size: Int64?
    var url: URL?
    var path: String?

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    var isImage: Bool {
        if let mime, mime.hasPrefix("image/") {
            return true
        }
        return ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif"].contains(fileExtension)
    }

    init(id: String = UUID().uuidString, name: String, mime: String? = nil, size: Int64? = nil, url: URL? = nil, path: String? = nil) {
        self.id = id
        self.name = name
        self.mime = mime
        self.size = size
        self.url = url
        self.path = path
    }

    init(_ file: HubFile) {
        self.init(id: file.path ?? file.url?.absoluteString ?? UUID().uuidString, name: file.name, mime: file.mime, size: file.size, url: file.url, path: file.path)
    }
}

struct ToolActivity: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var preview: String
    var done: Bool
    var failed: Bool
}

struct ChatPrompt: Identifiable, Hashable, Codable {
    enum Kind: String, Codable {
        case approval
        case clarify
    }

    enum State: Hashable, Codable {
        case open
        case sending
        case answered(String)
        case expired
    }

    var id: String
    var kind: Kind
    var text: String
    var choices: [String]
    var multiSelect: Bool
    var runID: String
    var state: State = .open

    var isOpen: Bool {
        state == .open || state == .sending
    }
}

struct ChatMessage: Identifiable, Hashable, Codable {
    var id: String
    var role: String
    var content: String
    var reasoning: String = ""
    var attachments: [ChatAttachment] = []
    var tools: [ToolActivity] = []
    var prompts: [ChatPrompt] = []
    var createdAt: Date = .now
    var done: Bool = true
    var error: Bool = false
    var stopped: Bool = false
    var runID: String?

    var isUser: Bool {
        role == "user"
    }

    var visibleContent: String {
        ChatMessage.split(content).text
    }

    var linkedFiles: [ChatAttachment] {
        ChatMessage.split(content).files
    }

    var allAttachments: [ChatAttachment] {
        attachments + linkedFiles
    }

    var openPrompts: [ChatPrompt] {
        prompts.filter(\.isOpen)
    }

    static let fileLine = try! NSRegularExpression(pattern: #"^\s*📎\s*\[([^\]]*)\]\(([^)\s]+)\)\s*$"#)

    static func split(_ text: String) -> (text: String, files: [ChatAttachment]) {
        guard text.contains("📎") else {
            return (text, [])
        }
        var kept: [String] = []
        var files: [ChatAttachment] = []
        for line in text.components(separatedBy: "\n") {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = fileLine.firstMatch(in: line, range: range),
               let nameRange = Range(match.range(at: 1), in: line),
               let urlRange = Range(match.range(at: 2), in: line),
               let url = URL(string: String(line[urlRange])) {
                let name = String(line[nameRange])
                files.append(ChatAttachment(id: url.absoluteString, name: name.isEmpty ? url.lastPathComponent : name, url: url))
            } else {
                kept.append(line)
            }
        }
        let joined = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (joined, files)
    }
}

struct PendingAttachment: Identifiable, Hashable {
    enum State: Hashable {
        case uploading
        case ready(HubFile)
        case failed(String)
    }

    let id: UUID
    let name: String
    let mime: String
    let size: Int64
    let preview: Data?
    var state: State = .uploading

    var isImage: Bool {
        mime.hasPrefix("image/")
    }

    var isUploading: Bool {
        state == .uploading
    }

    var file: HubFile? {
        if case .ready(let file) = state {
            return file
        }
        return nil
    }
}
