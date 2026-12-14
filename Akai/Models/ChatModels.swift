import Foundation

typealias Conversation = HubSession

extension HubSession {
    var name: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return String(localized: "New chat")
    }
}

extension HubSession: Encodable {
    enum EncodingKeys: String, CodingKey {
        case id, title, preview, last_active, pinned, unread, archived, hidden, project_id, group_id, group_by, level, effort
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
        try c.encodeIfPresent(projectID, forKey: .project_id)
        try c.encodeIfPresent(groupID, forKey: .group_id)
        try c.encodeIfPresent(groupBy, forKey: .group_by)
        try c.encodeIfPresent(level, forKey: .level)
        try c.encodeIfPresent(effort, forKey: .effort)
    }
}

struct ChatAttachment: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var mime: String?
    var size: Int64?
    var url: URL?
    var path: String?
    var modified: Double?
    var etag: String?
    var itemKind: String?
    var folder: String?
    var mac: String?
    var macName: String?

    static let macFolderKind = "mac_folder"

    static let rasterExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"]
    static let rasterTypes: Set<String> = ["image/*", "image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp", "image/heic", "image/heif", "image/bmp", "image/x-ms-bmp", "image/tiff"]

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    var isMacFolder: Bool {
        itemKind == Self.macFolderKind
    }

    var isImage: Bool {
        if isMacFolder {
            return false
        }
        if ChatAttachment.rasterExtensions.contains(fileExtension) {
            return true
        }
        let type = (mime ?? "").lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return ChatAttachment.rasterTypes.contains(type)
    }

    var isAvailable: Bool {
        url != nil
    }

    var isDeleted: Bool {
        !isMacFolder && url == nil && path != nil
    }

    var serverPath: String? {
        if let path, !path.isEmpty {
            return path
        }
        return url.flatMap(SignedFileLink.init)?.path
    }

    var matchKeys: Set<String> {
        var keys: Set<String> = []
        if let serverPath {
            keys.insert("path:" + serverPath)
        }
        if let url {
            keys.insert("url:" + url.absoluteString)
        }
        return keys
    }

    var version: String? {
        if let etag, !etag.isEmpty {
            return "e" + etag
        }
        if let modified {
            return "m\(modified)"
        }
        return nil
    }

    var cacheKey: String? {
        guard let url else { return nil }
        guard let link = SignedFileLink(url), size != nil || version != nil else {
            return url.absoluteString
        }
        if let etag, !etag.isEmpty {
            return "\(link.person):\(link.path):e\(etag)"
        }
        var key = "\(link.person):\(link.path):\(size.map(String.init) ?? "")"
        if let version {
            key += ":" + version
        }
        return key
    }

    init(id: String = UUID().uuidString, name: String, mime: String? = nil, size: Int64? = nil, url: URL? = nil, path: String? = nil, modified: Double? = nil, etag: String? = nil) {
        self.id = id
        self.name = name
        self.mime = mime
        self.size = size
        self.url = url
        self.path = path
        self.modified = modified
        self.etag = etag
    }

    init(_ file: HubFile) {
        self.init(id: file.path ?? file.url?.absoluteString ?? UUID().uuidString, name: file.name, mime: file.mime, size: file.size, url: file.url, path: file.path, modified: file.modified, etag: file.etag)
        if file.kind == Self.macFolderKind {
            itemKind = file.kind
            folder = file.folder
            mac = file.mac
            macName = file.macName
            id = "mac:\(file.mac ?? ""):\(file.folder ?? file.name)"
        }
    }

    static func macFolder(id: String, name: String, path: String, mac: String? = nil, macName: String?) -> ChatAttachment {
        var item = ChatAttachment(id: "mac::\(id)", name: name, path: path)
        item.itemKind = macFolderKind
        item.folder = id
        item.mac = mac
        item.macName = macName
        return item
    }

    var runItem: [String: String]? {
        guard isMacFolder, let folder else { return nil }
        var item = ["mac_folder": folder, "name": name]
        if let path {
            item["path"] = path
        }
        if let mac {
            item["mac"] = mac
        }
        return item
    }
}

struct SignedFileLink: Equatable {
    var person: String
    var path: String

    init?(_ url: URL) {
        guard let fields = Self.fields(of: url) else { return nil }
        person = String(fields[0])
        path = String(fields[2])
    }

    static func expiry(of url: URL) -> TimeInterval? {
        fields(of: url).flatMap { TimeInterval(String($0[1])) }
    }

    private static func fields(of url: URL) -> [Substring]? {
        let parts = url.pathComponents
        guard let index = parts.indices.dropLast(2).first(where: { parts[$0] == "x" && parts[$0 + 1] == "f" }) else { return nil }
        let token = parts[index + 2]
        guard let body = token.split(separator: ".", maxSplits: 1).first else { return nil }
        var base64 = body.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), let payload = String(data: data, encoding: .utf8) else { return nil }
        let fields = payload.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count == 3, !fields[2].isEmpty else { return nil }
        return fields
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
    var anchor: Int?
    var connection: String?

    var isOpen: Bool {
        state == .open || state == .sending
    }
}

struct ChatMessage: Identifiable, Hashable, Codable {
    var id: String
    var role: String
    var content: String
    var reasoning: String = ""
    var reasoningSeconds: Int?
    var attachments: [ChatAttachment] = []
    var tools: [ToolActivity] = []
    var prompts: [ChatPrompt] = []
    var createdAt: Date = .now
    var done: Bool = true
    var error: Bool = false
    var stopped: Bool = false
    var runID: String?
    var joinedRunID: String?
    var wake: Bool?
    var limit: HubLimitNotice?

    var isUser: Bool {
        role == "user"
    }

    var isWake: Bool {
        wake == true
    }

    var visibleContent: String {
        ChatMessage.split(content).text
    }

    var linkedFiles: [ChatAttachment] {
        ChatMessage.split(content).files
    }

    var allAttachments: [ChatAttachment] {
        var seen = attachments.reduce(into: Set<String>()) { $0.formUnion($1.matchKeys) }
        let names = Set(attachments.map(\.name))
        let extra = linkedFiles.filter { file in
            let keys = file.matchKeys
            if !keys.isDisjoint(with: seen) {
                return false
            }
            if file.serverPath == nil, names.contains(file.name) {
                return false
            }
            seen.formUnion(keys)
            return true
        }
        return attachments + extra
    }

    mutating func addFiles(_ files: [HubFile]) {
        for file in files {
            let item = ChatAttachment(file)
            guard item.isAvailable || item.serverPath != nil else { continue }
            if let index = attachments.firstIndex(where: { !$0.matchKeys.isDisjoint(with: item.matchKeys) }) {
                attachments[index] = item
            } else {
                attachments.append(item)
            }
        }
    }

    var openPrompts: [ChatPrompt] {
        prompts.filter(\.isOpen)
    }

    static func split(_ source: String) -> (text: String, files: [ChatAttachment]) {
        guard source.unicodeScalars.contains("\u{1F4CE}") else {
            return (source, [])
        }
        let text = normalized(source)
        var kept: [String] = []
        var files: [ChatAttachment] = []
        for line in text.components(separatedBy: "\n") {
            guard line.contains("📎") else {
                kept.append(line)
                continue
            }
            let parts = line.components(separatedBy: "📎")
            var rest = parts[0]
            var found = false
            for part in parts.dropFirst() {
                if let link = fileLink(in: part) {
                    files.append(link.file)
                    rest += link.tail
                    found = true
                } else {
                    rest += "📎" + part
                }
            }
            let leftover = rest.trimmingCharacters(in: .whitespaces)
            if !found {
                kept.append(line)
            } else if leftover.rangeOfCharacter(from: .alphanumerics) != nil, !isSizeNote(leftover) {
                kept.append(leftover.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " "))
            }
        }
        let joined = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (joined, files)
    }

    private static let sizeNote = try! NSRegularExpression(pattern: #"^[\s\-–—·,(\[]*[0-9.,]+\s*(?:B|KB|MB|GB|Б|КБ|МБ|ГБ)[\s)\]]*$"#, options: [.caseInsensitive])

    private static func isSizeNote(_ text: String) -> Bool {
        sizeNote.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }

    private static func normalized(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            if scalar == "\u{FE0F}", previous == "\u{1F4CE}" {
                previous = scalar
                continue
            }
            scalars.append(scalar)
            previous = scalar
        }
        return String(scalars)
    }

    private static func fileLink(in part: String) -> (file: ChatAttachment, tail: String)? {
        let text = part.drop { $0 == " " || $0 == "\t" }
        guard text.first == "[", let close = text.firstIndex(of: "]") else { return nil }
        let name = text[text.index(after: text.startIndex)..<close]
        let open = text.index(after: close)
        guard open < text.endIndex, text[open] == "(" else { return nil }
        let start = text.index(after: open)
        var depth = 0
        var index = start
        var end: Substring.Index?
        while index < text.endIndex {
            let character = text[index]
            if character == "(" {
                depth += 1
            } else if character == ")" {
                if depth == 0 {
                    end = index
                    break
                }
                depth -= 1
            }
            index = text.index(after: index)
        }
        guard let end else { return nil }
        var raw = text[start..<end].trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("<") && raw.hasSuffix(">") {
            raw = String(raw.dropFirst().dropLast())
        }
        guard let url = fileURL(raw) else { return nil }
        let title = name.trimmingCharacters(in: .whitespaces)
        let file = ChatAttachment(id: url.absoluteString, name: title.isEmpty ? url.lastPathComponent : title, url: url)
        return (file, String(text[text.index(after: end)...]))
    }

    static func fileURL(_ raw: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        var parsed = URL(string: raw)
        if parsed == nil, let encoded = raw.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlFragmentAllowed.union(CharacterSet(charactersIn: "%"))) {
            parsed = URL(string: encoded)
        }
        guard let url = parsed else { return nil }
        if url.scheme == nil, raw.hasPrefix("/") {
            let server = UserDefaults.standard.string(forKey: "serverURL").flatMap(URL.init(string:)) ?? AkaiServer.defaultBaseURL
            return URL(string: url.absoluteString, relativeTo: server)?.absoluteURL
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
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
