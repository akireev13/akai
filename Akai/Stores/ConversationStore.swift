//
//  ChatsStore.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import SwiftUI

@MainActor
@Observable
final class ConversationStore {
    static let shared = ConversationStore()

    var conversations: [Conversation] = []
    var selectedConversation: Conversation?
    var messages: [ChatMessage] = []
    var conversationState: ConversationState = .completed
    var draft: [PendingAttachment] = []
    var draftFolders: [ChatAttachment] = []
    var isLoadingMessages = false

    private var runTask: Task<Void, Never>?
    private var activeRun: ActiveRun?
    private var uploads: [UUID: Task<Void, Never>] = [:]
    private var pendingText = ""
    private var pendingReasoning = ""
    private var reasoningStartedAt: Date?
    private var pendingReasoningSeconds = 0
    private var startRequest: Task<HubRunStarted, Error>?
    private var flushScheduled = false
    private var lastFlush = Date.distantPast

    private struct ActiveRun {
        let runID: String
        let assistantID: String
        var sessionID: String?
        var lastSeq: Int?
        var finished = false
    }

    init() {
        conversations = ChatCache.loadConversations()
#if DEBUG
        if UserDefaults.standard.bool(forKey: "AkaiStream") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                await self?.replayDemoStream()
            }
        }
        if UserDefaults.standard.bool(forKey: "AkaiHistoryPrompts") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.showDemoHistoryPrompts()
            }
        }
        if let mode = UserDefaults.standard.string(forKey: "AkaiQuestions") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                await self?.replayDemoQuestions(auto: mode != "manual")
            }
        }
#endif
    }

    private var account: AccountStore {
        AccountStore.shared
    }

    private var client: HubClient? {
        account.client
    }

    var isRunning: Bool {
        conversationState == .loading
    }

    func reset() {
        runTask?.cancel()
        runTask = nil
        activeRun = nil
        conversations = []
        messages = []
        selectedConversation = nil
        draft = []
        draftFolders = []
        conversationState = .completed
        ChatCache.clear()
    }

    func loadConversations() async {
        guard let client else { return }
        do {
            let list = try await client.sessions().filter { !$0.archived && !$0.hidden }
            var sorted = list.sorted { $0.updatedAt > $1.updatedAt }
            if let selected = selectedConversation, !sorted.contains(where: { $0.id == selected.id }), isRunning {
                sorted.insert(selected, at: 0)
            }
            withAnimation {
                conversations = sorted
            }
            if let selected = selectedConversation, let fresh = sorted.first(where: { $0.id == selected.id }) {
                selectedConversation = fresh
            }
            ChatCache.saveConversations(sorted)
        } catch {
            account.handle(error)
        }
    }

    func selectConversation(_ conversation: Conversation) async {
        if selectedConversation?.id == conversation.id, !messages.isEmpty {
            return
        }
        if isRunning {
            detachRun()
        }
        selectedConversation = conversation
        conversationState = .completed
        messages = ChatCache.loadMessages(conversation.id)
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index].unread = false
        }
        await reloadMessages(conversation.id)
    }

    func reloadMessages(_ sessionID: String) async {
        guard let client else { return }
        isLoadingMessages = messages.isEmpty
        defer { isLoadingMessages = false }
        do {
            let rows = try await client.messages(sessionID)
            guard selectedConversation?.id == sessionID, activeRun == nil else { return }
            let mapped = ConversationStore.carryPrompts(from: messages, into: ConversationStore.map(rows))
            messages = mapped
            ChatCache.saveMessages(mapped, for: sessionID)
        } catch {
            if case HubError.server(let status, _, _) = error, status == 404 {
                conversations.removeAll { $0.id == sessionID }
                if selectedConversation?.id == sessionID {
                    selectedConversation = nil
                    messages = []
                }
                return
            }
            account.handle(error)
        }
    }

    static func carryPrompts(from old: [ChatMessage], into fresh: [ChatMessage]) -> [ChatMessage] {
        var byRun: [String: [ChatPrompt]] = [:]
        for message in old where !message.isUser && !message.prompts.isEmpty {
            if let runID = message.runID ?? message.prompts.first?.runID {
                byRun[runID, default: []] += message.prompts
            }
        }
        guard !byRun.isEmpty else { return fresh }
        return fresh.map { message in
            guard !message.isUser, message.prompts.isEmpty, let runID = message.runID, let prompts = byRun[runID] else { return message }
            var carried = message
            carried.prompts = prompts.map { prompt in
                var settled = prompt
                if settled.isOpen {
                    settled.state = .expired
                }
                return settled
            }
            return carried
        }
    }

    static func map(_ rows: [HubHistoryRow]) -> [ChatMessage] {
        var result: [ChatMessage] = []
        for row in rows {
            switch row.role {
            case "user":
                var attachments = row.attachments.map { ChatAttachment($0) }
                for url in row.images where row.attachments.isEmpty {
                    let name = url.lastPathComponent.isEmpty ? "image" : url.lastPathComponent
                    attachments.append(ChatAttachment(id: url.absoluteString, name: name, mime: "image/*", url: url))
                }
                result.append(ChatMessage(id: row.id, role: "user", content: row.text, attachments: attachments, createdAt: row.createdAt ?? .now))
            case "assistant":
                let tools = row.toolCalls.map { ToolActivity(id: $0.id, name: $0.name, preview: $0.preview, done: true, failed: false) }
                let prompts = row.prompts.map { prompt in
                    ChatPrompt(id: prompt.id, kind: prompt.approval ? .approval : .clarify, text: prompt.text, choices: prompt.choices, multiSelect: prompt.multiSelect, runID: row.runID ?? "", state: prompt.answered ? .answered(prompt.answer ?? "") : .expired, anchor: prompt.anchor.map { characterOffset(row.text, scalars: $0) })
                }
                result.append(ChatMessage(id: row.id, role: "assistant", content: row.text, attachments: row.attachments.map { ChatAttachment($0) }, tools: tools, prompts: prompts, createdAt: row.createdAt ?? .now, runID: row.runID))
            case "tool":
                guard row.toolFailed, let toolID = row.toolCallID, let index = result.lastIndex(where: { $0.role == "assistant" }) else { continue }
                if let toolIndex = result[index].tools.firstIndex(where: { $0.id == toolID }) {
                    result[index].tools[toolIndex].failed = true
                }
            default:
                continue
            }
        }
        return result.filter { !$0.content.isEmpty || !$0.attachments.isEmpty || !$0.tools.isEmpty || !$0.prompts.isEmpty }
    }

    static func characterOffset(_ text: String, scalars offset: Int) -> Int {
        let scalars = text.unicodeScalars
        let at = scalars.index(scalars.startIndex, offsetBy: min(max(offset, 0), scalars.count))
        return text.distance(from: text.startIndex, to: at)
    }

    func newConversation() {
        if isRunning {
            detachRun()
        }
        withAnimation(.easeOut(duration: 0.3)) {
            selectedConversation = nil
            messages = []
            conversationState = .completed
        }
    }

    func rename(_ conversation: Conversation, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(conversation.id) { $0.title = trimmed }
        patch(conversation.id, ["title": trimmed])
    }

    func togglePin(_ conversation: Conversation) {
        let pinned = !(conversations.first(where: { $0.id == conversation.id })?.pinned ?? conversation.pinned)
        update(conversation.id) { $0.pinned = pinned }
        patch(conversation.id, ["pinned": pinned])
    }

    func delete(_ conversation: Conversation) async {
        withAnimation {
            conversations.removeAll { $0.id == conversation.id }
        }
        if selectedConversation?.id == conversation.id {
            newConversation()
        }
        ChatCache.removeMessages(conversation.id)
        ChatCache.saveConversations(conversations)
        guard let client else { return }
        do {
            try await client.deleteSession(conversation.id)
        } catch {
            account.handle(error)
            await loadConversations()
        }
    }

    private func update(_ id: String, _ change: (inout Conversation) -> Void) {
        if let index = conversations.firstIndex(where: { $0.id == id }) {
            change(&conversations[index])
        }
        if var selected = selectedConversation, selected.id == id {
            change(&selected)
            selectedConversation = selected
        }
        ChatCache.saveConversations(conversations)
    }

    private func patch(_ id: String, _ fields: [String: Any]) {
        guard let client else { return }
        Task {
            do {
                try await client.updateSession(id, fields: fields)
            } catch {
                account.handle(error)
            }
        }
    }

    func addAttachments(_ items: [LoadedAttachment]) {
        for item in items {
            addAttachment(data: item.data, name: item.name, mime: item.mime)
        }
    }

    func addAttachment(data original: Data, name originalName: String, mime originalMime: String) {
        guard let client else { return }
        let prepared = AttachmentLoader.prepared(data: original, name: originalName, mime: originalMime)
        let data = prepared.data
        let name = prepared.name
        let mime = prepared.mime
        let item = PendingAttachment(id: UUID(), name: name, mime: mime, size: Int64(data.count), preview: mime.hasPrefix("image/") ? AttachmentLoader.jpeg(from: data) ?? data : nil)
        withAnimation {
            draft.append(item)
        }
        uploads[item.id] = Task {
            let state: PendingAttachment.State
            do {
                let file = try await client.upload(data: data, filename: name, mime: mime)
                state = .ready(file)
            } catch {
                state = .failed(error.localizedDescription)
            }
            if let index = draft.firstIndex(where: { $0.id == item.id }) {
                draft[index].state = state
            }
            uploads[item.id] = nil
        }
    }

    func addAttachment(fileURL: URL) {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        addAttachment(data: data, name: fileURL.lastPathComponent, mime: FileTypes.mime(for: fileURL))
    }

    func addFolder(_ folder: ChatAttachment) {
        guard !draftFolders.contains(where: { $0.folder == folder.folder }) else { return }
        withAnimation {
            draftFolders.append(folder)
        }
    }

    func removeFolder(_ id: String) {
        withAnimation {
            draftFolders.removeAll { $0.id == id }
        }
    }

    func removeAttachment(_ id: UUID) {
        uploads[id]?.cancel()
        uploads[id] = nil
        withAnimation {
            draft.removeAll { $0.id == id }
        }
    }

    var draftIsUploading: Bool {
        draft.contains(where: \.isUploading)
    }

    @discardableResult
    func send(text: String, editing: ChatMessage? = nil, voice: Bool = false) -> Bool {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ready = draft.compactMap(\.file)
        guard !isRunning, !draftIsUploading else { return false }
        guard !prompt.isEmpty || !ready.isEmpty || !draftFolders.isEmpty else { return false }
        let attachments = draftFolders + ready.map { ChatAttachment($0) }
        withAnimation {
            draft = []
            draftFolders = []
        }
        if let editing, let index = messages.firstIndex(where: { $0.id == editing.id }) {
            branch(at: index, text: prompt, attachments: attachments)
        } else {
            start(text: prompt, attachments: attachments, history: nil, sessionID: selectedConversation?.id, voice: voice)
        }
        return true
    }

    func regenerate(_ message: ChatMessage) {
        guard !isRunning, let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
        guard let userIndex = messages[..<index].lastIndex(where: \.isUser) else { return }
        let user = messages[userIndex]
        branch(at: userIndex, text: user.content, attachments: user.attachments.filter { $0.path != nil })
    }

    private func branch(at index: Int, text: String, attachments: [ChatAttachment]) {
        let before = Array(messages[..<index])
        let target = messages[index]
        let turn = before.filter(\.isUser).count
        let history = before
            .filter { !$0.visibleContent.isEmpty }
            .map { ["role": $0.isUser ? "user" : "assistant", "content": $0.visibleContent] }
        let previous = selectedConversation
        guard let client else { return }
        messages = before
        conversationState = .loading
        Task {
            do {
                var forked: String?
                if let previous {
                    forked = try? await fork(previous.id, before: target, turn: turn, client: client)
                    if let forked, !previous.title.isEmpty {
                        try? await client.updateSession(forked, fields: ["title": previous.title])
                    }
                }
                let isFork = forked != nil
                let id: String
                if let forked {
                    id = forked
                } else {
                    id = try await client.createSession(title: previous?.title)
                }
                let conversation = Conversation(id: id, title: previous?.title ?? "", preview: text, updatedAt: .now)
                withAnimation {
                    if let previous {
                        conversations.removeAll { $0.id == previous.id }
                    }
                    conversations.insert(conversation, at: 0)
                }
                selectedConversation = conversation
                if let previous {
                    ChatCache.removeMessages(previous.id)
                    try? await client.updateSession(previous.id, fields: ["hidden": true])
                }
                conversationState = .completed
                start(text: text, attachments: attachments, history: isFork ? nil : history, sessionID: id)
            } catch {
                account.handle(error)
                fail(error.localizedDescription)
            }
        }
    }

    private func fork(_ sessionID: String, before message: ChatMessage, turn: Int, client: HubClient) async throws -> String {
        var messageID = message.id
        if messageID.hasPrefix("local-") {
            let questions = try await client.messages(sessionID).filter { row in
                row.role == "user" && (!row.text.isEmpty || !row.attachments.isEmpty || !row.images.isEmpty)
            }
            guard turn < questions.count else { throw HubError.invalidResponse }
            messageID = questions[turn].id
        }
        return try await client.forkSession(sessionID, beforeMessageID: messageID)
    }

    private func start(text: String, attachments: [ChatAttachment], history: [[String: String]]?, sessionID: String?, voice: Bool = false) {
        guard let client else { return }
        let user = ChatMessage(id: "local-\(UUID().uuidString)", role: "user", content: text, attachments: attachments)
        let assistant = ChatMessage(id: "local-\(UUID().uuidString)", role: "assistant", content: "", done: false)
        withAnimation {
            messages.append(user)
            messages.append(assistant)
            conversationState = .loading
        }
        Haptics.shared.mediumTap()
        reasoningStartedAt = nil
        pendingReasoningSeconds = 0
        let level = account.level
        runTask?.cancel()
        runTask = Task {
            do {
                let folders = attachments.compactMap(\.runItem)
#if os(macOS)
                if !folders.isEmpty {
                    await MacAccess.shared.waitUntilOnline(seconds: 8)
                }
#endif
                let request = Task {
                    try await client.startRun(input: text, sessionID: sessionID, attachments: attachments.filter { !$0.isMacFolder }.compactMap(\.path), folders: folders, model: level, history: history, voice: voice)
                }
                startRequest = request
                let started = try await request.value
                if startRequest == request {
                    startRequest = nil
                }
                if Task.isCancelled { return }
                let session = started.sessionID ?? sessionID
                activeRun = ActiveRun(runID: started.runID, assistantID: assistant.id, sessionID: session)
                if let index = messages.firstIndex(where: { $0.id == assistant.id }) {
                    messages[index].runID = started.runID
                }
                if let session {
                    adopt(session: session, firstMessage: text)
                }
                await follow()
            } catch {
                if Task.isCancelled { return }
                account.handle(error)
                fail(error.localizedDescription)
            }
        }
    }

    private func adopt(session: String, firstMessage: String) {
        if let index = conversations.firstIndex(where: { $0.id == session }) {
            var conversation = conversations[index]
            conversation.updatedAt = .now
            conversation.preview = firstMessage
            withAnimation {
                conversations.remove(at: index)
                conversations.insert(conversation, at: 0)
            }
            selectedConversation = conversation
        } else {
            let conversation = Conversation(id: session, title: "", preview: firstMessage, updatedAt: .now)
            withAnimation {
                conversations.insert(conversation, at: 0)
            }
            selectedConversation = conversation
        }
    }

    private func follow() async {
        var failures = 0
        while let run = activeRun, !run.finished, !Task.isCancelled {
            guard let client else { return }
            do {
                for try await event in client.runEvents(run.runID, after: activeRun?.lastSeq) {
                    if Task.isCancelled { return }
                    failures = 0
                    if let seq = event.seq {
                        activeRun?.lastSeq = seq
                    }
                    if apply(event) {
                        return
                    }
                }
            } catch {
                if Task.isCancelled { return }
                if let hubError = error as? HubError, hubError == .unauthorized {
                    account.handle(error)
                    fail(hubError.localizedDescription)
                    return
                }
                if case HubError.server(let status, _, _) = error, status == 404 {
                    await recoverFinished(run)
                    return
                }
            }
            if Task.isCancelled { return }
            if let status = try? await client.runStatus(run.runID) {
                failures = 0
                if status.isTerminal {
                    complete(output: status.output, status: status.status)
                    return
                }
                restorePrompts(status.pending, runID: run.runID)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            } else {
                failures += 1
                if failures > 20 {
                    fail(String(localized: "Lost connection to the server. The answer will appear when you open the chat again."))
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(min(failures * 2, 15)) * 1_000_000_000)
            }
        }
    }

    private func recoverFinished(_ run: ActiveRun) async {
        guard let client else { return }
        if let status = try? await client.runStatus(run.runID), status.isTerminal {
            complete(output: status.output, status: status.status)
        } else if let session = run.sessionID {
            activeRun = nil
            conversationState = .completed
            await reloadMessages(session)
        } else {
            fail(String(localized: "The answer was interrupted."))
        }
    }

    private func assistantIndex() -> Int? {
        guard let id = activeRun?.assistantID else { return nil }
        return messages.lastIndex(where: { $0.id == id })
    }

    private func apply(_ event: HubRunEvent) -> Bool {
        let name = event.event
        if !["reasoning.delta", "response.reasoning.delta", "response.reasoning_text.delta"].contains(name) {
            closeReasoning()
        }
        switch name {
        case "message.delta", "response.output_text.delta", "assistant.delta":
            buffer(text: event.delta ?? "")
        case "reasoning.delta", "response.reasoning.delta", "response.reasoning_text.delta":
            buffer(reasoning: event.delta ?? "")
        case "tool.started":
            flush()
            guard let index = assistantIndex() else { break }
            let id = event.toolCallID ?? UUID().uuidString
            if !messages[index].tools.contains(where: { $0.id == id }) {
                withAnimation(.easeOut(duration: 0.2)) {
                    messages[index].tools.append(ToolActivity(id: id, name: event.tool ?? "", preview: event.preview ?? "", done: false, failed: false))
                }
            }
        case "tool.completed", "tool.failed":
            guard let index = assistantIndex() else { break }
            if let id = event.toolCallID, let toolIndex = messages[index].tools.firstIndex(where: { $0.id == id }) {
                messages[index].tools[toolIndex].done = true
                messages[index].tools[toolIndex].failed = event.failed || name == "tool.failed"
                if let preview = event.preview, !preview.isEmpty {
                    messages[index].tools[toolIndex].preview = preview
                }
            } else if let toolIndex = messages[index].tools.lastIndex(where: { !$0.done }) {
                messages[index].tools[toolIndex].done = true
            }
        case "approval.request", "clarify.request":
            flush()
            guard let index = assistantIndex(), let promptID = event.promptID, let runID = activeRun?.runID else { break }
            if !messages[index].prompts.contains(where: { $0.id == promptID }) {
                let prompt = ChatPrompt(id: promptID, kind: name == "approval.request" ? .approval : .clarify, text: event.text ?? "", choices: event.choices, multiSelect: event.multiSelect, runID: runID, anchor: messages[index].content.count, connection: event.connection)
                withAnimation {
                    messages[index].prompts.append(prompt)
                }
                Haptics.shared.mediumTap()
            }
        case "approval.settled", "clarify.settled":
            guard let index = assistantIndex(), let promptID = event.promptID,
                  let promptIndex = messages[index].prompts.firstIndex(where: { $0.id == promptID }) else { break }
            if messages[index].prompts[promptIndex].state == .open {
                withAnimation {
                    messages[index].prompts[promptIndex].state = .expired
                }
            }
        case "login.required":
            let account = self.account
            Task {
                await account.refreshClaude(fresh: true)
            }
        case "model.fallback":
            let account = self.account
            Task {
                await account.refresh()
            }
        case "run.created":
            if let session = event.sessionID, activeRun?.sessionID == nil {
                activeRun?.sessionID = session
            }
        case "file.created":
            if let file = event.file, let index = assistantIndex() {
                messages[index].addFiles([file])
            }
        case "run.completed":
            if !event.files.isEmpty, let index = assistantIndex() {
                messages[index].addFiles(event.files)
            }
            complete(output: event.output, status: "completed")
            return true
        case "run.cancelled", "run.canceled", "run.stopped":
            complete(output: nil, status: "cancelled")
            return true
        case "run.failed", "run.interrupted", "error":
            complete(output: event.output, status: name == "run.interrupted" ? "interrupted" : "failed")
            return true
        default:
            if name.contains("delta"), !name.contains("reasoning") {
                buffer(text: event.delta ?? "")
            }
        }
        return false
    }

    private func buffer(text: String) {
        guard !text.isEmpty else { return }
        pendingText += text
        closeReasoning()
        scheduleFlush()
    }

    private func buffer(reasoning: String) {
        guard !reasoning.isEmpty else { return }
        pendingReasoning += reasoning
        if reasoningStartedAt == nil {
            reasoningStartedAt = .now
        }
        scheduleFlush()
    }

    private func closeReasoning() {
        guard let started = reasoningStartedAt else { return }
        reasoningStartedAt = nil
        pendingReasoningSeconds += max(0, Int(Date.now.timeIntervalSince(started).rounded()))
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        let wait = max(0, 0.08 - Date.now.timeIntervalSince(lastFlush))
        Task { @MainActor [weak self] in
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
            }
            self?.flushScheduled = false
            self?.flush()
        }
    }

    private func flush() {
        guard !pendingText.isEmpty || !pendingReasoning.isEmpty || pendingReasoningSeconds > 0 else { return }
        lastFlush = .now
        guard let index = assistantIndex() else {
            pendingText = ""
            pendingReasoning = ""
            pendingReasoningSeconds = 0
            return
        }
        messages[index].content += pendingText
        messages[index].reasoning += pendingReasoning
        if pendingReasoningSeconds > 0 {
            messages[index].reasoningSeconds = (messages[index].reasoningSeconds ?? 0) + pendingReasoningSeconds
        }
        pendingText = ""
        pendingReasoning = ""
        pendingReasoningSeconds = 0
    }

    private func complete(output: String?, status: String) {
        closeReasoning()
        flush()
        let run = activeRun
        activeRun?.finished = true
        if let index = assistantIndex() {
            if let output, !output.isEmpty {
                messages[index].content = output
            }
            messages[index].done = true
            messages[index].stopped = status == "cancelled" || status == "canceled" || status == "stopped"
            messages[index].error = status == "failed" && messages[index].content.isEmpty
            for promptIndex in messages[index].prompts.indices where messages[index].prompts[promptIndex].isOpen {
                messages[index].prompts[promptIndex].state = .expired
            }
            for toolIndex in messages[index].tools.indices {
                messages[index].tools[toolIndex].done = true
            }
            if status == "interrupted", messages[index].content.isEmpty {
                messages[index].content = String(localized: "The answer was interrupted by a server restart. Send the message again.")
            }
        }
        activeRun = nil
        withAnimation {
            conversationState = .completed
        }
        Haptics.shared.mediumTap()
        if let session = run?.sessionID ?? selectedConversation?.id {
            ChatCache.saveMessages(messages, for: session)
        }
        Task {
            await loadConversations()
        }
    }

    private func fail(_ message: String) {
        closeReasoning()
        flush()
        if let index = assistantIndex() ?? messages.indices.last.flatMap({ messages[$0].isUser ? nil : $0 }) {
            messages[index].done = true
            messages[index].error = true
        }
        activeRun = nil
        withAnimation {
            conversationState = .error(message: message)
        }
    }

    private func restorePrompts(_ pending: [HubPrompt], runID: String) {
        guard let index = assistantIndex() else { return }
        for prompt in pending where !messages[index].prompts.contains(where: { $0.id == prompt.id }) {
            messages[index].prompts.append(ChatPrompt(id: prompt.id, kind: prompt.kind == .approval ? .approval : .clarify, text: prompt.text, choices: prompt.choices, multiSelect: prompt.multiSelect, runID: runID, anchor: messages[index].content.count, connection: prompt.connection))
        }
    }

    private func detachRun() {
        runTask?.cancel()
        runTask = nil
        activeRun = nil
        pendingText = ""
        pendingReasoning = ""
        reasoningStartedAt = nil
        pendingReasoningSeconds = 0
        conversationState = .completed
    }

    func stopGenerate() {
        let run = activeRun
        runTask?.cancel()
        runTask = nil
        if let run {
            activeRun = run
            complete(output: nil, status: "cancelled")
        } else {
            if let index = messages.lastIndex(where: { !$0.isUser && !$0.done }) {
                messages[index].done = true
                messages[index].stopped = true
            }
            if let request = startRequest, let client {
                startRequest = nil
                Task {
                    if let started = try? await request.value {
                        try? await client.stopRun(started.runID)
                    }
                }
            }
            withAnimation {
                conversationState = .completed
            }
        }
        Haptics.shared.mediumTap()
        guard let run, let client else { return }
        Task {
            try? await client.stopRun(run.runID)
        }
    }

    func resumeIfNeeded() {
        guard let run = activeRun, !run.finished else {
            if let selected = selectedConversation, !isRunning {
                Task {
                    await reloadMessages(selected.id)
                }
            }
            return
        }
        runTask?.cancel()
        runTask = Task {
            await follow()
        }
    }

    func answer(_ prompt: ChatPrompt, with answer: String) {
#if DEBUG
        if prompt.runID == "demo" {
            answerDemo(prompt, with: answer)
            return
        }
#endif
        guard let client else { return }
        setPromptState(prompt.id, .sending)
        Task {
            do {
                switch prompt.kind {
                case .approval:
                    try await client.answerApproval(prompt.runID, promptID: prompt.id, choice: answer)
                    if answer == "always", prompt.connection != nil {
                        ConnectionsModel.connectionsChanged()
                    }
                case .clarify:
                    try await client.answerClarify(prompt.runID, promptID: prompt.id, answer: answer)
                }
                setPromptState(prompt.id, .answered(answer))
            } catch {
                if case HubError.server(let status, _, _) = error, status == 409 || status == 404 {
                    setPromptState(prompt.id, .expired)
                } else {
                    setPromptState(prompt.id, .open)
                    account.handle(error)
                }
            }
        }
    }

    private func setPromptState(_ id: String, _ state: ChatPrompt.State) {
        for index in messages.indices {
            if let promptIndex = messages[index].prompts.firstIndex(where: { $0.id == id }) {
                withAnimation {
                    messages[index].prompts[promptIndex].state = state
                }
                return
            }
        }
    }

    func copyChat(_ json: Bool) {
        guard !messages.isEmpty else { return }
        if json {
            let array = messages.map { ["role": $0.role, "content": $0.content] }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes, .prettyPrinted]
            if let data = try? encoder.encode(array), let string = String(data: data, encoding: .utf8) {
                Clipboard.shared.setString(string)
            }
        } else {
            let you = String(localized: "You")
            let body = messages.map { "\($0.isUser ? you : "Claude"): \($0.visibleContent)" }.joined(separator: "\n\n")
            Clipboard.shared.setString(body)
        }
    }
}

#if DEBUG
extension ConversationStore {
    private static let demoAnswer = """
Если в субботу весь день дождь, план почти не ломается: Хельсинки хорошо приспособлен к плохой погоде, и многие места даже уютнее в серый день.

**Утро.** Начните с Атенеума: там собрана главная коллекция финской живописи, и два-три часа пролетают незаметно. Рядом Киасма, если хочется современного искусства, а между ними можно перебежать под зонтом за пару минут.

**День.** Обедайте на крытом рынке Хаканиеми: суп из лосося, свежий хлеб и кофе с булочкой. Потом спуститесь в Amos Rex — выставки там прямо под площадью, и дождь сверху только добавляет атмосферы.

- Библиотека Oodi открыта до вечера, с третьего этажа отличный вид на город.
- Храм в скале хорош именно в пасмурную погоду: свет из-под купола мягкий и ровный.
- Если устанете, в Löyly можно греться в сауне и смотреть на море через стекло.

**Вечер.** Ужин в Kappeli на Эспланаде: старый павильон со стеклянными стенами, где дождь стучит прямо над головой. Бронируйте столик заранее, в выходные там людно.
"""

    private static let demoChunks = [9, 15, 4, 4, 19, 16, 7, 11, 16, 10, 18, 2, 5, 4, 5, 4, 5, 4, 11, 5, 2, 3, 6, 4, 2, 2, 10, 6, 4, 12]

    func replayDemoStream() async {
        let history = messages
        var long: [ChatMessage] = []
        for round in 0..<6 {
            for message in history {
                long.append(ChatMessage(id: "demo-\(round)-\(message.id)", role: message.role, content: message.content))
            }
        }
        messages = long
        try? await Task.sleep(for: .seconds(1))
        let user = ChatMessage(id: "demo-user", role: "user", content: "А если весь день будет дождь?")
        let assistant = ChatMessage(id: "demo-assistant", role: "assistant", content: "", done: false)
        withAnimation {
            messages.append(user)
            messages.append(assistant)
            conversationState = .loading
        }
        activeRun = ActiveRun(runID: "demo", assistantID: assistant.id, sessionID: nil)
        try? await Task.sleep(for: .seconds(1.2))
        let characters = Array(Self.demoAnswer)
        var position = 0
        var step = 0
        while position < characters.count {
            let length = Self.demoChunks[step % Self.demoChunks.count]
            let piece = String(characters[position..<min(position + length, characters.count)])
            position += length
            step += 1
            if let event = Self.demoEvent(["event": "message.delta", "delta": piece]) {
                _ = apply(event)
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        if let event = Self.demoEvent(["event": "run.completed", "output": Self.demoAnswer]) {
            _ = apply(event)
        }
    }

    private static let demoIntro = "Отличная идея! Чтобы план подошёл именно вам, уточню несколько деталей."

    private static let demoQuestions: [(question: String, choices: [String], multi: Bool, answer: String)] = [
        ("Когда вы планируете поездку?", ["Весной (Recommended)", "Летом", "Осенью", "Зимой"], false, "Весной (Recommended)"),
        ("Какой бюджет на день, без жилья?", ["До 80 €", "80–150 €", "Больше 150 €"], false, "80–150 €"),
        ("Что вам интереснее всего?", ["История и архитектура", "Еда и вино", "Океан и пляжи", "Ночная жизнь"], true, "[\"История и архитектура\",\"Еда и вино\"]"),
        ("В каком районе удобнее жить?", ["Алфама", "Байша и Шиаду", "Принсипи-Реал"], false, "Байша и Шиаду"),
    ]

    private static let demoPlan = """
Спасибо! Тогда вот план на четыре весенних дня с упором на историю и еду, с жильём в Байше.

**День 1. Байша и Алфама.** Утро на площади Коммерции, потом подъём через Алфаму к замку Святого Георгия. Обед в таверне у собора Се: сардины на гриле и зелёное вино. Вечером фаду в Mesa de Frades.

**День 2. Белен.** Монастырь Жеронимуш и башня Белен с утра, пока нет очередей. Обязательно пастейш в Pastéis de Belém, а после обеда музей MAAT у реки.

- Трамвай 28 удобнее брать с конечной у Мартин-Мониш.
- Карта Lisboa Card окупается уже за второй день.
- В апреле вечером прохладно, возьмите лёгкую куртку.

**День 3. Синтра.** Электричка с вокзала Росиу, дворец Пена и Кинта-да-Регалейра. Вернитесь к ужину в Time Out Market.

**День 4. Шиаду и Принсипи-Реал.** Книжный Bertrand, кофе в A Brasileira, смотровая площадка Сан-Педру-ди-Алкантара на закате.
"""

    func replayDemoQuestions(auto: Bool) async {
        let history = messages
        var long: [ChatMessage] = []
        for round in 0..<2 {
            for message in history {
                long.append(ChatMessage(id: "demo-\(round)-\(message.id)", role: message.role, content: message.content))
            }
        }
        messages = long
        try? await Task.sleep(for: .seconds(1))
        let user = ChatMessage(id: "demo-user", role: "user", content: "Спланируй мне поездку в Лиссабон на четыре дня")
        let assistant = ChatMessage(id: "demo-assistant", role: "assistant", content: "", done: false, runID: "demo")
        withAnimation {
            messages.append(user)
            messages.append(assistant)
            conversationState = .loading
        }
        activeRun = ActiveRun(runID: "demo", assistantID: assistant.id, sessionID: nil)
        try? await Task.sleep(for: .seconds(1.2))
        await typeDemo(Self.demoIntro)
        for (index, item) in Self.demoQuestions.enumerated() {
            try? await Task.sleep(for: .seconds(0.6))
            let id = "demo-q.\(index)"
            if let event = Self.demoEvent(["event": "clarify.request", "prompt_id": id, "question": item.question, "choices": item.choices, "multi_select": item.multi]) {
                _ = apply(event)
            }
            if auto {
                try? await Task.sleep(for: .seconds(2.4))
                if let prompt = demoPrompt(id), prompt.isOpen {
                    answer(prompt, with: item.answer)
                }
            }
            for _ in 0..<600 {
                if let prompt = demoPrompt(id), !prompt.isOpen {
                    break
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        try? await Task.sleep(for: .seconds(1))
        await typeDemo("\n\n" + Self.demoPlan)
        if let event = Self.demoEvent(["event": "run.completed", "output": Self.demoIntro + "\n\n" + Self.demoPlan]) {
            _ = apply(event)
        }
    }

    private static let demoHistory = #"""
[{"id": "h-user", "role": "user", "content": "Спланируй мне поездку в Лиссабон 🇵🇹", "created_at": 1764900000},
 {"id": "h-assistant", "role": "assistant", "run_id": "h-run", "created_at": 1764900060,
  "content": "Отлично 👍🏽🇵🇹🇵🇹! Уточню пару деталей.\n\nСпасибо! Тогда вот план на четыре весенних дня.\n\n**День 1. Байша и Алфама.** Площадь Коммерции, замок Святого Георгия, фаду вечером.\n\n**День 2. Белен.** Монастырь Жеронимуш, башня Белен и пастейш.",
  "prompts": [
   {"prompt_id": "h.0", "kind": "clarify", "question": "Когда вы планируете поездку?", "header": "Когда", "choices": ["Весной", "Летом"], "multi_select": false, "answer": "Весной", "state": "answered", "anchor": 36},
   {"prompt_id": "h.1", "kind": "clarify", "question": "Что вам интереснее всего?", "header": "Интересы", "choices": ["История", "Еда"], "multi_select": true, "answer": "[\"История\",\"Еда\"]", "state": "answered", "anchor": 36},
   {"prompt_id": "h.2", "kind": "approval", "description": "Claude просит разрешения выполнить команду:\n`ls`", "choices": ["once", "deny"], "multi_select": false, "answer": null, "state": "expired", "anchor": 36}]},
 {"id": "h-user-2", "role": "user", "content": "Спасибо!", "created_at": 1764900120},
 {"id": "h-assistant-2", "role": "assistant", "run_id": "h-run-2", "created_at": 1764900130, "content": "",
  "prompts": [{"prompt_id": "h2.0", "kind": "clarify", "question": "Добавить день в Синтре?", "answer": "Да", "state": "answered", "anchor": 0}]}]
"""#

    func showDemoHistoryPrompts() {
        guard let data = Self.demoHistory.data(using: .utf8), let rows = try? JSONDecoder().decode([HubHistoryRow].self, from: data) else { return }
        messages = ConversationStore.map(rows)
    }

    private func demoPrompt(_ id: String) -> ChatPrompt? {
        messages.last(where: { !$0.isUser })?.prompts.first(where: { $0.id == id })
    }

    private func typeDemo(_ text: String) async {
        let characters = Array(text)
        var position = 0
        var step = 0
        while position < characters.count {
            let length = Self.demoChunks[step % Self.demoChunks.count]
            let piece = String(characters[position..<min(position + length, characters.count)])
            position += length
            step += 1
            if let event = Self.demoEvent(["event": "message.delta", "delta": piece]) {
                _ = apply(event)
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func answerDemo(_ prompt: ChatPrompt, with answer: String) {
        setPromptState(prompt.id, .sending)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if let event = Self.demoEvent(["event": "clarify.settled", "prompt_id": prompt.id]) {
                _ = self?.apply(event)
            }
            try? await Task.sleep(for: .milliseconds(350))
            self?.setPromptState(prompt.id, .answered(answer))
        }
    }

    private static func demoEvent(_ fields: [String: Any]) -> HubRunEvent? {
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder().decode(HubRunEvent.self, from: data)
    }
}
#endif
