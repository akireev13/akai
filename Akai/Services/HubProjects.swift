import Foundation

struct HubProjectSkill: Codable, Hashable, Identifiable {
    var name: String
    var description: String
    var updatedAt: Date?

    var id: String {
        name
    }

    init(name: String, description: String, updatedAt: Date? = nil) {
        self.name = name
        self.description = description
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let name = c.string("name"), !name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "skill without name"))
        }
        self.name = name
        description = c.string("description") ?? ""
        updatedAt = hubDate(c.double("updated_at"))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encode(name, forKey: DynamicKey("name"))
        try c.encode(description, forKey: DynamicKey("description"))
        try c.encodeIfPresent(updatedAt?.timeIntervalSince1970, forKey: DynamicKey("updated_at"))
    }
}

struct HubSkillDetail: Decodable, Hashable {
    var name: String
    var description: String
    var body: String
    var files: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let name = c.string("name"), !name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "skill without name"))
        }
        self.name = name
        description = c.string("description") ?? ""
        body = c.string("body") ?? ""
        files = c.strings("files") ?? []
    }
}

struct HubProjectFolder: Codable, Hashable, Identifiable {
    var mac: String?
    var folder: String
    var name: String
    var path: String
    var macName: String?
    var online: Bool

    var id: String {
        "\(mac ?? ""):\(folder)"
    }

    init(mac: String?, folder: String, name: String, path: String, macName: String?, online: Bool) {
        self.mac = mac
        self.folder = folder
        self.name = name
        self.path = path
        self.macName = macName
        self.online = online
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let folder = c.string("folder"), !folder.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "folder without id"))
        }
        self.folder = folder
        mac = c.string("mac")
        path = c.string("path") ?? ""
        let name = c.string("name") ?? ""
        self.name = name.isEmpty ? ((path as NSString).lastPathComponent.isEmpty ? folder : (path as NSString).lastPathComponent) : name
        macName = c.string("mac_name")
        online = c.bool("online") ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encodeIfPresent(mac, forKey: DynamicKey("mac"))
        try c.encode(folder, forKey: DynamicKey("folder"))
        try c.encode(name, forKey: DynamicKey("name"))
        try c.encode(path, forKey: DynamicKey("path"))
        try c.encodeIfPresent(macName, forKey: DynamicKey("mac_name"))
        try c.encode(online, forKey: DynamicKey("online"))
    }

    var patchItem: [String: Any] {
        var item: [String: Any] = ["folder": folder, "name": name, "path": path]
        if let mac, !mac.isEmpty {
            item["mac"] = mac
        }
        return item
    }
}

struct HubProjectFile: Codable, Hashable, Identifiable {
    var name: String
    var path: String
    var dir: Bool
    var size: Int64?
    var mime: String?
    var modified: Double?
    var etag: String?
    var url: URL?

    var id: String {
        path.isEmpty ? name : path
    }

    var attachment: ChatAttachment {
        ChatAttachment(id: id, name: name, mime: mime, size: size, url: url, path: path.isEmpty ? nil : path, modified: modified, etag: etag)
    }

    init(name: String, path: String, dir: Bool = false, size: Int64? = nil, mime: String? = nil, modified: Double? = nil, etag: String? = nil, url: URL? = nil) {
        self.name = name
        self.path = path
        self.dir = dir
        self.size = size
        self.mime = mime
        self.modified = modified
        self.etag = etag
        self.url = url
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        let path = c.string("path") ?? ""
        let name = c.string("name") ?? path.split(separator: "/").last.map(String.init) ?? ""
        guard !name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "file without name"))
        }
        self.name = name
        self.path = path
        dir = c.bool("dir") ?? false
        size = c.double("size").map { Int64($0) }
        mime = c.string("mime")
        modified = c.double("modified")
        etag = c.string("etag")
        url = c.string("url").flatMap(URL.init(string:))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encode(name, forKey: DynamicKey("name"))
        try c.encode(path, forKey: DynamicKey("path"))
        try c.encode(dir, forKey: DynamicKey("dir"))
        try c.encodeIfPresent(size.map(Double.init), forKey: DynamicKey("size"))
        try c.encodeIfPresent(mime, forKey: DynamicKey("mime"))
        try c.encodeIfPresent(modified, forKey: DynamicKey("modified"))
        try c.encodeIfPresent(etag, forKey: DynamicKey("etag"))
        try c.encodeIfPresent(url?.absoluteString, forKey: DynamicKey("url"))
    }
}

struct HubProjectGroup: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var createdAt: Date?

    init(id: String, name: String, createdAt: Date? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "group without id"))
        }
        self.id = id
        name = c.string("name") ?? ""
        createdAt = hubDate(c.double("created_at"))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encode(id, forKey: DynamicKey("id"))
        try c.encode(name, forKey: DynamicKey("name"))
        try c.encodeIfPresent(createdAt?.timeIntervalSince1970, forKey: DynamicKey("created_at"))
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Group") : trimmed
    }

    static func clean(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    static func fits(_ name: String) -> Bool {
        let cleaned = clean(name)
        return !cleaned.isEmpty && cleaned.unicodeScalars.count <= 40 && !cleaned.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    static func same(_ first: String, _ second: String) -> Bool {
        clean(first).folding(options: [.caseInsensitive], locale: nil) == clean(second).folding(options: [.caseInsensitive], locale: nil)
    }
}

struct HubProject: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var description: String
    var instructions: String
    var skills: [HubProjectSkill]
    var folders: [HubProjectFolder]
    var files: [HubProjectFile]
    var groups: [HubProjectGroup]
    var chats: Int
    var createdAt: Date?
    var updatedAt: Date?
    var lastActive: Date?

    init(id: String, name: String, description: String = "", instructions: String = "", skills: [HubProjectSkill] = [], folders: [HubProjectFolder] = [], files: [HubProjectFile] = [], groups: [HubProjectGroup] = [], chats: Int = 0, lastActive: Date? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.instructions = instructions
        self.skills = skills
        self.folders = folders
        self.files = files
        self.groups = groups
        self.chats = chats
        self.createdAt = lastActive
        self.updatedAt = lastActive
        self.lastActive = lastActive
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "project without id"))
        }
        self.id = id
        name = c.string("name") ?? ""
        description = c.string("description") ?? ""
        instructions = c.string("instructions") ?? ""
        skills = c.decode("skills", as: [Lenient<HubProjectSkill>].self)?.compactMap(\.value) ?? []
        folders = c.decode("folders", as: [Lenient<HubProjectFolder>].self)?.compactMap(\.value) ?? []
        files = c.decode("files", as: [Lenient<HubProjectFile>].self)?.compactMap(\.value) ?? []
        groups = c.decode("groups", as: [Lenient<HubProjectGroup>].self)?.compactMap(\.value) ?? []
        chats = c.int("chats") ?? 0
        createdAt = hubDate(c.double("created_at"))
        updatedAt = hubDate(c.double("updated_at"))
        lastActive = hubDate(c.double("last_active")) ?? updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encode(id, forKey: DynamicKey("id"))
        try c.encode(name, forKey: DynamicKey("name"))
        try c.encode(description, forKey: DynamicKey("description"))
        try c.encode(instructions, forKey: DynamicKey("instructions"))
        try c.encode(skills, forKey: DynamicKey("skills"))
        try c.encode(folders, forKey: DynamicKey("folders"))
        try c.encode(files, forKey: DynamicKey("files"))
        try c.encode(groups, forKey: DynamicKey("groups"))
        try c.encode(chats, forKey: DynamicKey("chats"))
        try c.encodeIfPresent(createdAt?.timeIntervalSince1970, forKey: DynamicKey("created_at"))
        try c.encodeIfPresent(updatedAt?.timeIntervalSince1970, forKey: DynamicKey("updated_at"))
        try c.encodeIfPresent(lastActive?.timeIntervalSince1970, forKey: DynamicKey("last_active"))
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Project") : trimmed
    }
}

struct HubMacFolder: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var path: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "folder without id"))
        }
        self.id = id
        path = c.string("path") ?? ""
        let name = c.string("name") ?? ""
        self.name = name.isEmpty ? (path as NSString).lastPathComponent : name
    }
}

struct HubMac: Decodable, Hashable, Identifiable {
    var id: String
    var name: String
    var online: Bool
    var folders: [HubMacFolder]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let id = c.string("id"), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "mac without id"))
        }
        self.id = id
        let name = c.string("name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = name.isEmpty ? "Mac" : name
        online = c.bool("online") ?? false
        folders = c.decode("folders", as: [Lenient<HubMacFolder>].self)?.compactMap(\.value) ?? []
    }
}

private struct HubProjectList: Decodable {
    let projects: [HubProject]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        projects = c.decode("projects", as: [Lenient<HubProject>].self)?.compactMap(\.value) ?? []
    }
}

private struct HubProjectEnvelope: Decodable {
    let project: HubProject?
    let skill: HubSkillDetail?
    let group: HubProjectGroup?
    let session: HubSession?
    let deletedChats: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        project = c.decode("project", as: HubProject.self)
        skill = c.decode("skill", as: HubSkillDetail.self)
        group = c.decode("group", as: HubProjectGroup.self)
        session = c.decode("session", as: HubSession.self)
        deletedChats = c.int("chats")
    }
}

struct HubGroupChange {
    var project: HubProject?
    var group: HubProjectGroup?
    var session: HubSession?
}

private struct HubMacList: Decodable {
    let macs: [HubMac]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        macs = c.decode("macs", as: [Lenient<HubMac>].self)?.compactMap(\.value) ?? []
    }
}

struct HubUploadItem {
    var data: Data
    var filename: String
    var mime: String
}

extension HubClient {
    func projects() async throws -> [HubProject] {
        let list: HubProjectList = try await send("GET", "/x/projects")
        return list.projects
    }

    func project(_ id: String) async throws -> HubProject {
        let envelope: HubProjectEnvelope = try await send("GET", Self.projectPath(id))
        guard let project = envelope.project else { throw HubError.invalidResponse }
        return project
    }

    func createProject(name: String, description: String) async throws -> HubProject {
        var body: [String: Any] = ["name": name]
        if !description.isEmpty {
            body["description"] = description
        }
        let envelope: HubProjectEnvelope = try await send("POST", "/x/projects", json: body)
        guard let project = envelope.project else { throw HubError.invalidResponse }
        return project
    }

    func updateProject(_ id: String, fields: [String: Any]) async throws -> HubProject {
        let envelope: HubProjectEnvelope = try await send("PATCH", Self.projectPath(id), json: fields)
        guard let project = envelope.project else { throw HubError.invalidResponse }
        return project
    }

    func deleteProject(_ id: String) async throws {
        _ = try await send("DELETE", Self.projectPath(id), timeout: 120, as: HubEmpty.self)
    }

    func projectSkill(_ id: String, name: String) async throws -> HubSkillDetail {
        let envelope: HubProjectEnvelope = try await send("GET", Self.projectPath(id, "skills", name))
        guard let skill = envelope.skill else { throw HubError.invalidResponse }
        return skill
    }

    func saveProjectSkill(_ id: String, name: String, description: String, body: String) async throws -> HubProject? {
        let envelope: HubProjectEnvelope = try await send("PUT", Self.projectPath(id, "skills", name), json: ["description": description, "body": body])
        return envelope.project
    }

    func deleteProjectSkill(_ id: String, name: String) async throws -> HubProject? {
        let envelope: HubProjectEnvelope = try await send("DELETE", Self.projectPath(id, "skills", name))
        return envelope.project
    }

    func importProjectSkill(_ id: String, item: HubUploadItem) async throws -> HubProject? {
        let envelope: HubProjectEnvelope = try await multipart(Self.projectPath(id, "skills"), items: [item])
        return envelope.project
    }

    func uploadProjectFiles(_ id: String, items: [HubUploadItem]) async throws -> HubProject? {
        let envelope: HubProjectEnvelope = try await multipart(Self.projectPath(id, "files"), items: items)
        return envelope.project
    }

    func deleteProjectFile(_ id: String, name: String) async throws -> HubProject? {
        let envelope: HubProjectEnvelope = try await send("DELETE", Self.projectPath(id, "files"), query: [URLQueryItem(name: "name", value: name)])
        return envelope.project
    }

    func macs() async throws -> [HubMac] {
        let list: HubMacList = try await send("GET", "/x/macs")
        return list.macs
    }

    func moveSession(_ id: String, to projectID: String?) async throws {
        let value: Any = projectID.map { $0 as Any } ?? NSNull()
        try await perform("PATCH", "/api/sessions/\(id)", json: ["project_id": value])
    }

    func setSessionGroup(_ id: String, to groupID: String?) async throws {
        let value: Any = groupID.map { $0 as Any } ?? NSNull()
        try await perform("PATCH", "/api/sessions/\(id)", json: ["group_id": value])
    }

    func createGroup(_ projectID: String, name: String, sessionID: String) async throws -> HubGroupChange {
        let envelope: HubProjectEnvelope = try await send("POST", Self.projectPath(projectID, "groups"), json: ["name": name, "session_id": sessionID])
        return HubGroupChange(project: envelope.project, group: envelope.group, session: envelope.session)
    }

    func renameGroup(_ projectID: String, group groupID: String, to name: String) async throws -> HubGroupChange {
        let envelope: HubProjectEnvelope = try await send("PATCH", Self.projectPath(projectID, "groups", groupID), json: ["name": name])
        return HubGroupChange(project: envelope.project, group: envelope.group)
    }

    func deleteGroup(_ projectID: String, group groupID: String) async throws -> HubGroupChange {
        let envelope: HubProjectEnvelope = try await send("DELETE", Self.projectPath(projectID, "groups", groupID))
        return HubGroupChange(project: envelope.project)
    }

    private func multipart<T: Decodable>(_ path: String, items: [HubUploadItem]) async throws -> T {
        let boundary = "akai-\(UUID().uuidString)"
        var upload = request("POST", path, timeout: 600)
        upload.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        var body = Data()
        for item in items {
            let encodedName = item.filename.addingPercentEncoding(withAllowedCharacters: allowed) ?? "file"
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(encodedName)\"\r\n".utf8))
            body.append(Data("Content-Type: \(item.mime)\r\n\r\n".utf8))
            body.append(item.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        let (data, response) = try await URLSession.shared.upload(for: upload, from: body)
        try check(response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func projectPath(_ id: String, _ parts: String...) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return (["/x/projects", id] + parts).enumerated().map { index, part in
            index == 0 ? part : (part.addingPercentEncoding(withAllowedCharacters: unreserved) ?? part)
        }.joined(separator: "/")
    }
}
