import Foundation

enum ChatCache {
    private static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let url = base.appendingPathComponent("Akai/Cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(_ name: String) -> URL? {
        let safe = name.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" ? $0 : "_" }
        return folder?.appendingPathComponent(String(safe) + ".json")
    }

    static func loadConversations() -> [Conversation] {
        guard let url = file("conversations"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Conversation].self, from: data)) ?? []
    }

    static func saveConversations(_ conversations: [Conversation]) {
        guard let url = file("conversations"), let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func loadProjects() -> [HubProject] {
        guard let url = file("projects"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([HubProject].self, from: data)) ?? []
    }

    static func saveProjects(_ projects: [HubProject]) {
        guard let url = file("projects"), let data = try? JSONEncoder().encode(projects) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func loadMessages(_ sessionID: String) -> [ChatMessage] {
        guard let url = file("messages-" + sessionID), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ChatMessage].self, from: data)) ?? []
    }

    static func saveMessages(_ messages: [ChatMessage], for sessionID: String) {
        guard let url = file("messages-" + sessionID), let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func removeMessages(_ sessionID: String) {
        guard let url = file("messages-" + sessionID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func loadDrafts() -> [String: SavedDraft] {
        guard let url = file("drafts"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: SavedDraft].self, from: data)) ?? [:]
    }

    static func saveDrafts(_ drafts: [String: SavedDraft]) {
        guard let url = file("drafts") else { return }
        if drafts.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
