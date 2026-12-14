import Foundation
import SwiftUI

struct ChatDraft: Equatable {
    var text = ""
    var attachments: [PendingAttachment] = []
    var folders: [ChatAttachment] = []

    var isEmpty: Bool {
        text.isEmpty && attachments.isEmpty && folders.isEmpty
    }
}

struct SavedDraft: Codable {
    struct File: Codable {
        var id: UUID
        var name: String
        var mime: String
        var size: Int64
        var preview: Data?
        var file: ChatAttachment
    }

    var text: String
    var files: [File]
    var folders: [ChatAttachment]

    init?(_ draft: ChatDraft) {
        text = draft.text
        files = draft.attachments.compactMap { item in
            guard let file = item.file, file.path?.isEmpty == false else { return nil }
            return File(id: item.id, name: item.name, mime: item.mime, size: item.size, preview: item.preview, file: ChatAttachment(file))
        }
        folders = draft.folders
        if text.isEmpty && files.isEmpty && folders.isEmpty {
            return nil
        }
    }

    var draft: ChatDraft {
        let attachments = files.map { item in
            let file = HubFile(name: item.file.name, path: item.file.path, size: item.file.size, mime: item.file.mime, url: item.file.url, modified: item.file.modified, etag: item.file.etag)
            return PendingAttachment(id: item.id, name: item.name, mime: item.mime, size: item.size, preview: item.preview, state: .ready(file))
        }
        return ChatDraft(text: text, attachments: attachments, folders: folders)
    }
}

extension ConversationStore {
    static let homeDraftKey = "new"

    static func projectDraftKey(_ projectID: String) -> String {
        "new:" + projectID
    }

    static func isNewChatKey(_ key: String) -> Bool {
        key == homeDraftKey || key.hasPrefix("new:")
    }

    var composerKey: String {
        if let selectedConversation {
            return selectedConversation.id
        }
        if let draftProjectID {
            return Self.projectDraftKey(draftProjectID)
        }
        return Self.homeDraftKey
    }

    var draft: [PendingAttachment] {
        get { drafts[composerKey]?.attachments ?? [] }
        set { changeDraft(composerKey) { $0.attachments = newValue } }
    }

    var draftFolders: [ChatAttachment] {
        get { drafts[composerKey]?.folders ?? [] }
        set { changeDraft(composerKey) { $0.folders = newValue } }
    }

    var composerText: String {
        editing != nil ? editText : drafts[composerKey]?.text ?? ""
    }

    var canSendDraft: Bool {
        guard !draftIsUploading else { return false }
        return !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.contains(where: { $0.file != nil }) || !draftFolders.isEmpty
    }

    func composerBinding() -> Binding<String> {
        let key = composerKey
        let edit = editing?.id
        return Binding(
            get: { [weak self] in
                self?.text(for: key, editing: edit) ?? ""
            },
            set: { [weak self] value in
                self?.setText(value, for: key, editing: edit)
            }
        )
    }

    var editBinding: Binding<ChatMessage?> {
        let current = editing
        return Binding(
            get: {
                current
            },
            set: { [weak self] message in
                self?.setEditing(message)
            }
        )
    }

    func setEditing(_ message: ChatMessage?) {
        guard let message else {
            cancelEdit()
            return
        }
        editing = message
        editText = message.content
    }

    func cancelEdit() {
        guard editing != nil else { return }
        editing = nil
        editText = ""
    }

    @discardableResult
    func sendDraft() -> Bool {
        let key = composerKey
        let edited = editing
        guard send(text: composerText, editing: edited) else { return false }
        withAnimation {
            if edited != nil {
                cancelEdit()
            } else {
                changeDraft(key) { $0.text = "" }
            }
        }
        return true
    }

    private func text(for key: String, editing edit: String?) -> String {
        if let edit {
            return editing?.id == edit && composerKey == key ? editText : ""
        }
        return drafts[key]?.text ?? ""
    }

    private func setText(_ value: String, for key: String, editing edit: String?) {
        if let edit {
            if editing?.id == edit && composerKey == key {
                editText = value
            }
            return
        }
        guard (drafts[key]?.text ?? "") != value else { return }
        changeDraft(key) { $0.text = value }
    }

    func changeDraft(_ key: String, _ change: (inout ChatDraft) -> Void) {
        var item = drafts[key] ?? ChatDraft()
        change(&item)
        drafts[key] = item.isEmpty ? nil : item
        scheduleDraftSave()
    }

    func settleAttachment(_ id: UUID, _ state: PendingAttachment.State) {
        for (key, item) in drafts {
            if let index = item.attachments.firstIndex(where: { $0.id == id }) {
                drafts[key]?.attachments[index].state = state
                scheduleDraftSave()
                return
            }
        }
    }

    func carryDraft(from old: String, to key: String) {
        guard old != key, let item = drafts[old] else { return }
        drafts[old] = nil
        var target = drafts[key] ?? ChatDraft()
        target.text += item.text
        target.attachments += item.attachments
        target.folders += item.folders.filter { folder in !target.folders.contains(where: { $0.folder == folder.folder }) }
        drafts[key] = target
        scheduleDraftSave()
    }

    func dropDrafts(_ keys: [String]) {
        var changed = false
        for key in keys where drafts[key] != nil && key != composerKey {
            for item in drafts[key]?.attachments ?? [] {
                cancelUpload(item.id)
            }
            drafts[key] = nil
            changed = true
        }
        if changed {
            scheduleDraftSave()
        }
    }

    func pruneDrafts(sessions: Set<String>) {
        dropDrafts(drafts.keys.filter { !Self.isNewChatKey($0) && !sessions.contains($0) })
    }

    static func loadDrafts() -> [String: ChatDraft] {
        guard persistsDrafts else { return [:] }
        return ChatCache.loadDrafts().mapValues(\.draft)
    }

    private static var persistsDrafts: Bool {
#if DEBUG
        return !DemoMode.isOn
#else
        return true
#endif
    }

    func scheduleDraftSave() {
        guard Self.persistsDrafts else { return }
        draftSave?.cancel()
        draftSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveDraftsNow()
        }
    }

    func saveDraftsNow() {
        draftSave?.cancel()
        draftSave = nil
        guard Self.persistsDrafts else { return }
        ChatCache.saveDrafts(drafts.compactMapValues { SavedDraft($0) })
    }
}
