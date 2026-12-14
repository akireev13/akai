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

    enum Activity: Equatable {
        case idle
        case background
        case queued
        case working
        case waiting
    }

    struct LiveRun: Equatable {
        enum Status: Equatable {
            case starting
            case queued
            case joining
            case joined
            case running
            case waiting
        }

        let token: String
        let order: Int
        var runID: String?
        var key: String
        var userMessageID: String?
        var assistantID: String?
        var status: Status
        var segments: [String] = []
        var joining: [String] = []
        var kind: String?
    }

    private struct RunBuffer {
        var text = ""
        var reasoning = ""
        var reasoningStartedAt: Date?
        var reasoningSeconds = 0
    }

    var conversations: [Conversation] = []
    var selectedConversation: Conversation?
    var messages: [ChatMessage] = []
    var drafts: [String: ChatDraft] = [:]
    var editing: ChatMessage?
    var editText = ""
    var draftProjectID: String?
    var isLoadingMessages = false
    private(set) var liveRuns: [String: LiveRun] = [:]
    private var failure: String?
    private var forking = false
    private var draftKey = ConversationStore.newDraftKey()
    private(set) var listKey = UUID()

    @ObservationIgnored private var stash: [String: [ChatMessage]] = [:]
    @ObservationIgnored private var scrollMarks: [String: ChatScrollMark] = [:]
    @ObservationIgnored private var scrollOrder: [String] = []
    @ObservationIgnored private var followers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var starts: [String: Task<HubRunStarted, Error>] = [:]
    @ObservationIgnored private var sequences: [String: Int] = [:]
    @ObservationIgnored private var buffers: [String: RunBuffer] = [:]
    @ObservationIgnored private var uploads: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var reloading: Set<String> = []
    @ObservationIgnored var visible = true {
        didSet {
            if !visible {
                saveDraftsNow()
            }
        }
    }
    @ObservationIgnored var draftSave: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshSoon: Task<Void, Never>?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var settled: Set<String> = []
    @ObservationIgnored private var runCounter = 0
    @ObservationIgnored private var flushScheduled = false
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private var replaying = false
    @ObservationIgnored private var choosing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var meSoon: Task<Void, Never>?

    private static let reasoningEvents: Set<String> = ["reasoning.delta", "response.reasoning.delta", "response.reasoning_text.delta"]

    init() {
        conversations = ChatCache.loadConversations()
        drafts = Self.loadDrafts()
#if os(macOS)
        _ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveDraftsNow()
            }
        }
#endif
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

    private static func newDraftKey() -> String {
        "draft-" + UUID().uuidString
    }

    var currentKey: String {
        selectedConversation?.id ?? draftKey
    }

    var conversationState: ConversationState {
        if forking || hasLiveRuns(currentKey) {
            return .loading
        }
        if let failure {
            return .error(message: failure)
        }
        return .completed
    }

    var isRunning: Bool {
        conversationState == .loading
    }

    var showsProject: Bool {
        draftProjectID != nil && selectedConversation == nil && messages.isEmpty && !forking
    }

    var currentProjectID: String? {
        if let selectedConversation {
            return selectedConversation.projectID
        }
        return draftProjectID
    }

    var queuedMessageIDs: Set<String> {
        captions(currentKey).queued
    }

    var joiningMessageIDs: Set<String> {
        captions(currentKey).joining
    }

    private func captions(_ key: String) -> (queued: Set<String>, joining: Set<String>) {
        let local = runs(for: key)
        let turnQueued = local.first(where: { $0.status != .joining && $0.status != .joined })?.status == .queued
        var queued = Set<String>()
        var joining = Set<String>()
        for run in local {
            switch run.status {
            case .queued:
                if let id = run.userMessageID {
                    queued.insert(id)
                }
                queued.formUnion(run.joining)
            case .joining:
                if let id = run.userMessageID {
                    if turnQueued {
                        queued.insert(id)
                    } else {
                        joining.insert(id)
                    }
                }
            default:
                joining.formUnion(run.joining)
            }
        }
        return (queued, joining)
    }

    private var joinSupported: Bool {
        SpeechCapabilities.shared.flag("hub_join") == true
    }

    private var chatModels: Bool {
        SpeechCapabilities.shared.flag("hub_chat_models") == true
    }

    var modelChoice: ModelChoice {
        if let conversation = selectedConversation, let level = conversation.level {
            return ModelChoice(level: level, effort: conversation.effort)
        }
        return account.choice
    }

    private var chosenChat: Conversation? {
        guard let conversation = selectedConversation, conversation.level != nil || chatModels else { return nil }
        return conversation
    }

    func selectLevel(_ id: String) {
        guard let conversation = chosenChat else {
            account.selectLevel(id)
            return
        }
        guard modelChoice.level != id else { return }
        let choice = ModelChoice(level: id, effort: account.chosenEffort(ModelChoice(level: id, effort: account.efforts[id])))
        update(conversation.id) { $0.level = choice.level; $0.effort = choice.effort }
        account.remember(choice)
        choose(conversation.id, choice)
    }

    func selectEffort(_ id: String) {
        guard let conversation = chosenChat else {
            account.selectEffort(id)
            return
        }
        let current = modelChoice
        guard account.effortOptions(current).contains(id) else { return }
        let choice = ModelChoice(level: current.level, effort: account.chosenEffort(ModelChoice(level: current.level, effort: id)))
        update(conversation.id) { $0.level = choice.level; $0.effort = choice.effort }
        account.remember(choice)
        choose(conversation.id, choice)
    }

    private func choose(_ id: String, _ choice: ModelChoice) {
        guard let client else { return }
        let previous = choosing[id]
        choosing[id] = Task { @MainActor [weak self] in
            await previous?.value
            do {
                try await client.updateSession(id, fields: ["model": choice.level, "effort": choice.effort ?? "default"])
            } catch {
                self?.account.handle(error)
            }
        }
    }

    private func refreshMe() {
        meSoon?.cancel()
        meSoon = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.meSoon = nil
            await self.account.refresh()
        }
    }

    var background: [HubBackgroundTask] {
        selectedConversation?.background ?? []
    }

    private func chatMessages(_ key: String) -> [ChatMessage]? {
        key == currentKey ? messages : stash[key]
    }

    func activity(for conversation: Conversation) -> Activity {
        let local = liveRuns.values.filter { $0.key == conversation.id }
        let followed = Set(local.compactMap(\.runID))
        let remote = conversation.runs.filter { !followed.contains($0.runID) }
        if local.contains(where: { $0.status == .waiting }) || remote.contains(where: { $0.status == .waiting }) {
            return .waiting
        }
        if local.contains(where: { $0.status != .queued }) || remote.contains(where: { $0.status != .queued }) {
            return .working
        }
        if local.isEmpty && remote.isEmpty {
            return conversation.background.isEmpty ? .idle : .background
        }
        return .queued
    }

    private func hasLiveRuns(_ key: String) -> Bool {
        liveRuns.values.contains { $0.key == key }
    }

    private func runs(for key: String) -> [LiveRun] {
        liveRuns.values.filter { $0.key == key }.sorted { $0.order < $1.order }
    }

    private func isFollowing(_ runID: String) -> Bool {
        liveRuns.values.contains { $0.runID == runID }
    }

    private func nextOrder() -> Int {
        runCounter += 1
        return runCounter
    }

    func reset() {
        stopListening()
        refreshSoon?.cancel()
        refreshSoon = nil
        for task in followers.values {
            task.cancel()
        }
        followers = [:]
        settled = []
        starts = [:]
        sequences = [:]
        buffers = [:]
        stash = [:]
        scrollMarks = [:]
        scrollOrder = []
        refreshTask?.cancel()
        refreshTask = nil
        liveRuns = [:]
        conversations = []
        messages = []
        selectedConversation = nil
        for id in uploads.keys {
            cancelUpload(id)
        }
        draftSave?.cancel()
        draftSave = nil
        drafts = [:]
        editing = nil
        editText = ""
        draftProjectID = nil
        failure = nil
        forking = false
        draftKey = Self.newDraftKey()
        ChatCache.clear()
        ProjectStore.shared.reset()
    }

    func loadConversations() async {
        guard let client else { return }
        Task {
            await SpeechCapabilities.shared.refresh(client)
            await ProjectStore.shared.load()
        }
        listen()
        do {
            let list = try await client.sessions().filter { !$0.archived && !$0.hidden }
            var sorted = list.sorted { $0.updatedAt > $1.updatedAt }
            if let selected = selectedConversation, !sorted.contains(where: { $0.id == selected.id }), hasLiveRuns(selected.id) {
                sorted.insert(selected, at: 0)
            }
            withAnimation {
                conversations = sorted
            }
            pruneDrafts(sessions: Set(sorted.map(\.id)))
            if let selected = selectedConversation, let fresh = sorted.first(where: { $0.id == selected.id }) {
                selectedConversation = fresh
            }
            ChatCache.saveConversations(sorted)
            if let selected = selectedConversation, !reloading.contains(selected.id), selected.runs.contains(where: { ref in !isFollowing(ref.runID) }) {
                if !hasLiveRuns(selected.id) {
                    await reloadMessages(selected.id)
                }
                await attach(selected.id)
            } else if visible, let selected = selectedConversation, selected.unread, !reloading.contains(selected.id), !hasLiveRuns(selected.id) {
                update(selected.id, save: false) { $0.unread = false }
                reloading.insert(selected.id)
                await reloadMessages(selected.id)
                reloading.remove(selected.id)
            }
            scheduleRefresh()
        } catch {
            account.handle(error)
        }
    }

    private func scheduleRefresh() {
        let pending = conversations.contains { conversation in
            conversation.runs.contains { ref in !isFollowing(ref.runID) }
        }
        guard pending, refreshTask == nil else { return }
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self else { return }
            self.refreshTask = nil
            await self.loadConversations()
        }
    }

    func selectConversation(_ conversation: Conversation) async {
        if selectedConversation?.id == conversation.id, !messages.isEmpty {
            return
        }
        cancelEdit()
        park()
        listKey = UUID()
        selectedConversation = conversation
        draftProjectID = nil
        failure = nil
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            if conversations[index].unread {
                patch(conversation.id, ["unread": false])
            }
            conversations[index].unread = false
        }
        if let parked = stash.removeValue(forKey: conversation.id) {
            messages = parked
            return
        }
        detachUnseen(conversation.id)
        messages = ChatCache.loadMessages(conversation.id)
        reloading.insert(conversation.id)
        await reloadMessages(conversation.id)
        reloading.remove(conversation.id)
        await attach(conversation.id)
    }

    func scrollMark(for key: String) -> ChatScrollMark? {
        scrollMarks[key]
    }

    func remember(_ mark: ChatScrollMark?, for key: String) {
        scrollOrder.removeAll { $0 == key }
        scrollMarks[key] = mark
        guard mark != nil else { return }
        scrollOrder.append(key)
        while scrollOrder.count > 20 {
            scrollMarks[scrollOrder.removeFirst()] = nil
        }
    }

    private func park() {
        let key = currentKey
        guard hasLiveRuns(key) else { return }
        stash[key] = messages
    }

    func reloadMessages(_ sessionID: String) async {
        guard let client else { return }
        isLoadingMessages = messages.isEmpty
        defer { isLoadingMessages = false }
        do {
            let rows = try await client.messages(sessionID)
            guard selectedConversation?.id == sessionID, !hasLiveRuns(sessionID) else { return }
            let mapped = ConversationStore.carryLinks(from: messages, into: ConversationStore.carryPrompts(from: messages, into: ConversationStore.map(rows)))
            messages = mapped
            ChatCache.saveMessages(mapped, for: sessionID)
        } catch {
            if case HubError.server(let status, _, _) = error, status == 404 {
                conversations.removeAll { $0.id == sessionID }
                if selectedConversation?.id == sessionID {
                    cancelEdit()
                    selectedConversation = nil
                    messages = []
                }
                dropDrafts([sessionID])
                return
            }
            account.handle(error)
        }
    }

    func attach(_ sessionID: String, adding extra: HubRunRef? = nil) async {
        guard let client, currentKey == sessionID else { return }
        let fresh = try? await client.session(sessionID)
        guard currentKey == sessionID else { return }
        var refs = fresh?.runs ?? selectedConversation?.runs ?? []
        if let extra, !refs.contains(where: { $0.runID == extra.runID }), !messages.contains(where: { $0.runID == extra.runID }) {
            refs.append(extra)
        }
        if let fresh {
            update(sessionID, save: false) { conversation in
                conversation.runs = refs
                conversation.background = fresh.background
            }
        }
        guard !liveRuns.values.contains(where: { $0.key == sessionID && $0.runID == nil }) else { return }
        let missing = refs.filter { !isFollowing($0.runID) }
        guard !missing.isEmpty else { return }
        let owners = Self.askers(of: refs, in: messages)
        for ref in missing {
            let token = UUID().uuidString
            let userID = owners[ref.runID]
            if let userID, let index = messages.firstIndex(where: { $0.id == userID }) {
                messages[index].runID = ref.runID
            }
            let status: LiveRun.Status
            switch ref.status {
            case .queued:
                status = .queued
            case .running:
                status = .running
            case .waiting:
                status = .waiting
            }
            let waiting = messages.indices.filter { index in
                messages[index].isUser && messages[index].joinedRunID == ref.runID && !messages[(index + 1)...].contains { !$0.isUser && $0.runID == ref.runID }
            }.map { messages[$0].id }
            liveRuns[token] = LiveRun(token: token, order: nextOrder(), runID: ref.runID, key: sessionID, userMessageID: userID, assistantID: nil, status: status, joining: waiting, kind: ref.kind)
            if status != .queued {
                withAssistant(token) { message in
                    if ref.isWake {
                        message.wake = true
                    }
                }
            }
            followers[token] = Task { @MainActor [weak self] in
                await self?.follow(token)
            }
        }
    }

    private func detachUnseen(_ key: String) {
        for run in runs(for: key) {
            guard let runID = run.runID else { continue }
            followers[run.token]?.cancel()
            followers[run.token] = nil
            sequences[run.token] = nil
            buffers[run.token] = nil
            liveRuns[run.token] = nil
            let ref = HubRunRef(runID: runID, status: run.status == .waiting ? .waiting : run.status == .queued ? .queued : .running, kind: run.kind)
            update(key, save: false) { conversation in
                if !conversation.runs.contains(where: { $0.runID == runID }) {
                    conversation.runs.append(ref)
                }
            }
        }
    }

    func listen() {
        guard visible, events == nil, client != nil else { return }
        events = Task { @MainActor [weak self] in
            await self?.listenToEvents()
            if !Task.isCancelled {
                self?.events = nil
            }
        }
    }

    func stopListening() {
        events?.cancel()
        events = nil
    }

    private func listenToEvents() async {
        var failures = 0
        var reconnecting = false
        while !Task.isCancelled, let client {
            await SpeechCapabilities.shared.refresh(client)
            guard !Task.isCancelled, SpeechCapabilities.shared.flag("hub_events") == true else { return }
            let stream = client.personEvents()
            if reconnecting {
                refreshList()
                await account.refresh()
            }
            do {
                for try await event in stream {
                    if Task.isCancelled { return }
                    failures = 0
                    handle(personEvent: event)
                }
            } catch {
                if Task.isCancelled { return }
                if let hubError = error as? HubError, hubError == .unauthorized {
                    account.handle(error)
                    return
                }
                failures += 1
            }
            reconnecting = true
            try? await Task.sleep(for: .seconds(failures == 0 ? 1 : min(failures * 2, 30)))
        }
    }

    private func handle(personEvent event: HubRunEvent) {
        if event.event == "me.updated" {
            if let display = event.display {
                account.apply(display: display)
            }
            return
        }
        if event.event == "limits.updated" {
            if let limits = event.limits {
                account.apply(limits: limits)
            }
            return
        }
        if event.event == "project.updated" {
            if let projectID = event.projectID {
                Task {
                    await ProjectStore.shared.refresh(projectID)
                }
            }
            refreshList()
            return
        }
        guard let sessionID = event.sessionID else { return }
        switch event.event {
        case "run.created":
            guard let runID = event.runID, !isFollowing(runID) else { return }
            let ref = HubRunRef(runID: runID, status: .running, kind: event.kind)
            if ref.isWake {
                wake(sessionID, ref)
            } else if !liveRuns.values.contains(where: { $0.runID == nil }) {
                refreshList()
            }
        case "run.finished":
            guard let runID = event.runID, !isFollowing(runID), !settled.contains(runID) else { return }
            update(sessionID, save: false) { conversation in
                conversation.runs.removeAll { $0.runID == runID }
            }
            refreshList()
        case "session.background":
            let tasks = event.background ?? []
            update(sessionID, save: false) { $0.background = tasks }
        case "session.updated":
            if event.carriesGroup {
                let groupID = event.groupID
                let groupBy = event.groupBy
                regroup([sessionID]) { $0.groupID = groupID; $0.groupBy = groupBy }
            }
            if let level = event.level {
                let effort = event.effort
                update(sessionID) { $0.level = level; $0.effort = effort }
            }
            if event.level != nil || !event.carriesGroup {
                refreshMe()
            }
        default:
            break
        }
    }

    private func wake(_ sessionID: String, _ ref: HubRunRef) {
        guard conversations.contains(where: { $0.id == sessionID }) || selectedConversation?.id == sessionID else {
            refreshList()
            return
        }
        update(sessionID, save: false) { conversation in
            if !conversation.runs.contains(where: { $0.runID == ref.runID }) {
                conversation.runs.append(ref)
            }
        }
        if sessionID == currentKey {
            guard !reloading.contains(sessionID) else { return }
            Task {
                await attach(sessionID, adding: ref)
            }
            return
        }
        let token = UUID().uuidString
        liveRuns[token] = LiveRun(token: token, order: nextOrder(), runID: ref.runID, key: sessionID, userMessageID: nil, assistantID: nil, status: .running, kind: ref.kind)
        withAssistant(token) { $0.wake = true }
        followers[token] = Task { @MainActor [weak self] in
            await self?.follow(token)
        }
    }

    private func refreshList() {
        refreshSoon?.cancel()
        refreshSoon = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.refreshSoon = nil
            await self.loadConversations()
        }
    }

    func stopBackground(_ task: HubBackgroundTask? = nil) {
        guard let sessionID = selectedConversation?.id, let client else { return }
        Haptics.shared.mediumTap()
        withAnimation(.easeOut(duration: 0.2)) {
            update(sessionID, save: false) { conversation in
                conversation.background.removeAll { task == nil || $0.id == task?.id }
            }
        }
        Task {
            do {
                try await client.stopBackground(sessionID, taskID: task?.id)
            } catch {
                account.handle(error)
                refreshList()
            }
        }
    }

    static func askers(of refs: [HubRunRef], in messages: [ChatMessage]) -> [String: String] {
        var owners: [String: String] = [:]
        for ref in refs {
            if let message = messages.last(where: { $0.isUser && $0.runID == ref.runID }) {
                owners[ref.runID] = message.id
            }
        }
        return owners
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

    static func carryLinks(from old: [ChatMessage], into fresh: [ChatMessage], now: Date = .now) -> [ChatMessage] {
        let previous = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let validUntil = now.timeIntervalSince1970 + 86_400
        return fresh.map { message in
            guard let before = previous[message.id], !message.attachments.isEmpty else { return message }
            var carried = message
            for index in carried.attachments.indices {
                let item = carried.attachments[index]
                guard item.url != nil, let kept = before.attachments.first(where: { $0.id == item.id }), let url = kept.url, url != item.url,
                      let expiry = SignedFileLink.expiry(of: url), expiry > validUntil else { continue }
                var same = kept
                same.url = item.url
                if same == item {
                    carried.attachments[index].url = url
                }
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
                result.append(ChatMessage(id: row.id, role: "user", content: row.text, attachments: attachments, createdAt: row.createdAt ?? .now, runID: row.runID, joinedRunID: row.joinedRunID))
            case "assistant":
                let tools = row.toolCalls.map { ToolActivity(id: $0.id, name: $0.name, preview: $0.preview, done: true, failed: false) }
                let prompts = row.prompts.map { prompt in
                    ChatPrompt(id: prompt.id, kind: prompt.approval ? .approval : .clarify, text: prompt.text, choices: prompt.choices, multiSelect: prompt.multiSelect, runID: row.runID ?? "", state: prompt.answered ? .answered(prompt.answer ?? "") : .expired, anchor: prompt.anchor.map { characterOffset(row.text, scalars: $0) })
                }
                let content = row.limit.map { UsageLimits.strip(row.text, notice: $0) } ?? row.text
                result.append(ChatMessage(id: row.id, role: "assistant", content: content, attachments: row.attachments.map { ChatAttachment($0) }, tools: tools, prompts: prompts, createdAt: row.createdAt ?? .now, runID: row.runID, wake: row.wake ? true : nil, limit: row.limit))
            case "tool":
                guard row.toolFailed, let toolID = row.toolCallID, let index = result.lastIndex(where: { $0.role == "assistant" }) else { continue }
                if let toolIndex = result[index].tools.firstIndex(where: { $0.id == toolID }) {
                    result[index].tools[toolIndex].failed = true
                }
            default:
                continue
            }
        }
        return grouped(result.filter { !$0.content.isEmpty || !$0.attachments.isEmpty || !$0.tools.isEmpty || !$0.prompts.isEmpty || $0.limit != nil })
    }

    static func grouped(_ messages: [ChatMessage]) -> [ChatMessage] {
        guard messages.contains(where: { $0.isUser && $0.runID != nil }) else { return messages }
        var result: [ChatMessage] = []
        for message in messages {
            guard !message.isUser, let runID = message.runID,
                  let last = result.lastIndex(where: { $0.runID == runID || ($0.isUser && $0.joinedRunID == runID) }) else {
                result.append(message)
                continue
            }
            result.insert(message, at: last + 1)
        }
        return result
    }

    static func characterOffset(_ text: String, scalars offset: Int) -> Int {
        let scalars = text.unicodeScalars
        let at = scalars.index(scalars.startIndex, offsetBy: min(max(offset, 0), scalars.count))
        return text.distance(from: text.startIndex, to: at)
    }

    static func answerSlot(in list: [ChatMessage], after userID: String?) -> Int {
        guard let userID, let user = list.firstIndex(where: { $0.id == userID }) else { return list.count }
        var index = user + 1
        while index < list.count, !list[index].isUser {
            index += 1
        }
        return index
    }

    func newConversation(project: String? = nil) {
        cancelEdit()
        park()
        withAnimation(.easeOut(duration: 0.3)) {
            draftKey = Self.newDraftKey()
            listKey = UUID()
            selectedConversation = nil
            messages = []
            failure = nil
            draftProjectID = project
        }
    }

    func openProject(_ id: String) {
        guard !showsProject || draftProjectID != id else { return }
        newConversation(project: id)
    }

    func move(_ conversation: Conversation, to projectID: String?) async throws {
        guard let client else { throw HubError.notSignedIn }
        do {
            try await client.moveSession(conversation.id, to: projectID)
        } catch {
            account.handle(error)
            throw error
        }
        withAnimation {
            update(conversation.id) { $0.projectID = projectID; $0.groupID = nil; $0.groupBy = nil }
        }
        Task {
            await ProjectStore.shared.load()
        }
    }

    func conversation(_ id: String) -> Conversation? {
        conversations.first { $0.id == id } ?? (selectedConversation?.id == id ? selectedConversation : nil)
    }

    func regroup(_ ids: [String], _ change: (inout Conversation) -> Void) {
        guard !ids.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            for id in ids {
                update(id, save: false, change)
            }
        }
        ChatCache.saveConversations(conversations)
    }

    func removeProjectChats(_ projectID: String) {
        let gone = conversations.filter { $0.projectID == projectID }
        for conversation in gone {
            for run in runs(for: conversation.id) {
                followers[run.token]?.cancel()
                finish(run.token)
            }
            stash[conversation.id] = nil
            ChatCache.removeMessages(conversation.id)
        }
        withAnimation {
            conversations.removeAll { $0.projectID == projectID }
        }
        ChatCache.saveConversations(conversations)
        if selectedConversation?.projectID == projectID || (selectedConversation == nil && draftProjectID == projectID) {
            newConversation()
        }
        dropDrafts(gone.map(\.id) + [Self.projectDraftKey(projectID)])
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
        for run in runs(for: conversation.id) {
            followers[run.token]?.cancel()
            finish(run.token)
        }
        stash[conversation.id] = nil
        withAnimation {
            conversations.removeAll { $0.id == conversation.id }
        }
        if selectedConversation?.id == conversation.id {
            newConversation()
        }
        dropDrafts([conversation.id])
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

    private func update(_ id: String, save: Bool = true, _ change: (inout Conversation) -> Void) {
        if let index = conversations.firstIndex(where: { $0.id == id }) {
            change(&conversations[index])
        }
        if var selected = selectedConversation, selected.id == id {
            change(&selected)
            selectedConversation = selected
        }
        if save {
            ChatCache.saveConversations(conversations)
        }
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
        let item = PendingAttachment(id: UUID(), name: name, mime: mime, size: Int64(data.count), preview: mime.hasPrefix("image/") ? AttachmentLoader.jpeg(from: data, maxPixel: AttachmentLoader.previewDimension) ?? data : nil)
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
            settleAttachment(item.id, state)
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

    func cancelUpload(_ id: UUID) {
        uploads[id]?.cancel()
        uploads[id] = nil
    }

    func removeAttachment(_ id: UUID) {
        cancelUpload(id)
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
        guard !forking, !draftIsUploading else { return false }
        guard editing == nil || !isRunning else { return false }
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
        let project = previous == nil ? draftProjectID : previous?.projectID
        let choice = modelChoice
        let origin = composerKey
        guard let client else { return }
        messages = before
        failure = nil
        forking = true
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
                    id = try await client.createSession(title: previous?.title, projectID: project)
                }
                var conversation = Conversation(id: id, title: previous?.title ?? "", preview: text, updatedAt: .now, projectID: project)
                if isFork, let previous, previous.groupID != nil {
                    conversation.groupID = previous.groupID
                    conversation.groupBy = previous.groupBy
                }
                if chatModels {
                    conversation.level = choice.level
                    conversation.effort = account.chosenEffort(choice)
                }
                withAnimation {
                    if let previous {
                        conversations.removeAll { $0.id == previous.id }
                    }
                    conversations.insert(conversation, at: 0)
                }
                selectedConversation = conversation
                carryDraft(from: origin, to: conversation.id)
                if let previous {
                    ChatCache.removeMessages(previous.id)
                    try? await client.updateSession(previous.id, fields: ["hidden": true])
                }
                forking = false
                start(text: text, attachments: attachments, history: isFork ? nil : history, sessionID: id)
            } catch {
                account.handle(error)
                forking = false
                failure = error.localizedDescription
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
        let key = currentKey
        let busy = hasLiveRuns(key)
        let join = !voice && joinSupported
        let project = sessionID == nil ? draftProjectID : nil
        let token = UUID().uuidString
        let user = ChatMessage(id: "local-\(UUID().uuidString)", role: "user", content: text, attachments: attachments)
        var assistantID: String?
        withAnimation {
            messages.append(user)
            if !busy {
                let assistant = ChatMessage(id: "local-\(UUID().uuidString)", role: "assistant", content: "", done: false)
                messages.append(assistant)
                assistantID = assistant.id
            }
            failure = nil
            liveRuns[token] = LiveRun(token: token, order: nextOrder(), runID: nil, key: key, userMessageID: user.id, assistantID: assistantID, status: busy ? (join ? .joining : .queued) : .starting)
        }
        Haptics.shared.mediumTap()
        let choice = modelChoice
        let level = choice.level
        let effort = account.runEffort(choice)
        followers[token] = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let folders = attachments.compactMap(\.runItem)
#if os(macOS)
                if !folders.isEmpty {
                    await MacAccess.shared.waitUntilOnline(seconds: 8)
                }
#endif
                var chat = sessionID
                if chat == nil, busy {
                    chat = await self.adoptedSession(token)
                    guard !Task.isCancelled, self.liveRuns[token] != nil else { return }
                }
                let request = Task { [chat] in
                    try await client.startRun(input: text, sessionID: chat, attachments: attachments.filter { !$0.isMacFolder }.compactMap(\.path), folders: folders, model: level, effort: effort, history: history, voice: voice, join: join, projectID: chat == nil ? project : nil)
                }
                self.starts[token] = request
                let started = try await request.value
                self.starts[token] = nil
                if Task.isCancelled { return }
                guard self.liveRuns[token] != nil else { return }
                self.liveRuns[token]?.runID = started.runID
                if let session = started.sessionID ?? chat {
                    self.adopt(token, session: session, firstMessage: text, project: chat == nil ? project : nil, choice: choice)
                }
                if let run = self.liveRuns[token] {
                    self.edit(run.key) { list in
                        for index in list.indices where list[index].id == run.userMessageID || list[index].id == run.assistantID {
                            list[index].runID = started.runID
                            if list[index].id == run.userMessageID, started.status == "joined" {
                                list[index].joinedRunID = started.joined
                            }
                        }
                    }
                }
                if started.status == "joined", let target = started.joined {
                    self.joined(token, target: target)
                    return
                }
                if let status = self.liveRuns[token]?.status, status == .joining || status == .joined, let key = self.liveRuns[token]?.key {
                    let ahead = self.runs(for: key).contains { $0.token != token && $0.runID != nil && $0.status != .joining && $0.status != .joined }
                    self.setStatus(token, ahead ? .queued : .starting)
                    if !ahead {
                        self.withAssistant(token) { _ in }
                    }
                }
                await self.follow(token)
            } catch {
                if Task.isCancelled { return }
                self.account.handle(error)
                self.fail(token, error.localizedDescription)
            }
        }
    }

    private func adoptedSession(_ token: String) async -> String? {
        while let run = liveRuns[token], !Task.isCancelled {
            if !run.key.hasPrefix("draft-") {
                return run.key
            }
            guard liveRuns.values.contains(where: { $0.key == run.key && $0.order < run.order }) else { return nil }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    private func adopt(_ token: String, session: String, firstMessage: String, project: String? = nil, choice: ModelChoice? = nil) {
        guard let run = liveRuns[token] else { return }
        let old = run.key
        let wasCurrent = old == currentKey
        if old != session {
            for (other, item) in liveRuns where item.key == old {
                liveRuns[other]?.key = session
            }
            if !wasCurrent, let parked = stash.removeValue(forKey: old) {
                stash[session] = parked
            }
        }
        var conversation: Conversation
        if let index = conversations.firstIndex(where: { $0.id == session }) {
            conversation = conversations[index]
            conversation.updatedAt = .now
            conversation.preview = firstMessage
            withAnimation {
                conversations.remove(at: index)
                conversations.insert(conversation, at: 0)
            }
        } else {
            conversation = Conversation(id: session, title: "", preview: firstMessage, updatedAt: .now, projectID: project)
            if chatModels, let choice {
                conversation.level = choice.level
                conversation.effort = account.chosenEffort(choice)
            }
            withAnimation {
                conversations.insert(conversation, at: 0)
            }
        }
        if wasCurrent {
            let composing = composerKey
            selectedConversation = conversation
            carryDraft(from: composing, to: session)
        }
    }

    private func follow(_ token: String) async {
        var failures = 0
        while let run = liveRuns[token], let runID = run.runID, !Task.isCancelled {
            guard let client else { return }
            do {
                for try await event in client.runEvents(runID, after: sequences[token]) {
                    if Task.isCancelled { return }
                    failures = 0
                    if let seq = event.seq {
                        sequences[token] = seq
                    }
                    replaying = event.timestamp.map { Date.now.timeIntervalSince1970 - $0 > 3 } ?? false
                    let done = apply(event, to: token)
                    replaying = false
                    if done {
                        return
                    }
                }
            } catch {
                if Task.isCancelled { return }
                if let hubError = error as? HubError, hubError == .unauthorized {
                    account.handle(error)
                    fail(token, hubError.localizedDescription)
                    return
                }
                if case HubError.server(let status, _, _) = error, status == 404 {
                    await recoverFinished(token)
                    return
                }
            }
            if Task.isCancelled || liveRuns[token] == nil { return }
            if let status = try? await client.runStatus(runID) {
                failures = 0
                if status.isTerminal {
                    complete(token, output: status.output, status: status.status)
                    return
                }
                restorePrompts(status.pending, token: token)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            } else {
                failures += 1
                if failures > 20 {
                    fail(token, String(localized: "Lost connection to the server. The answer will appear when you open the chat again."))
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(min(failures * 2, 15)) * 1_000_000_000)
            }
        }
    }

    private func recoverFinished(_ token: String) async {
        guard let client, let run = liveRuns[token], let runID = run.runID else { return }
        if let status = try? await client.runStatus(runID), status.isTerminal {
            complete(token, output: status.output, status: status.status)
        } else if !run.key.hasPrefix("draft-") {
            let key = run.key
            complete(token, output: nil, status: "completed")
            if key == currentKey, !hasLiveRuns(key) {
                await reloadMessages(key)
            }
        } else {
            fail(token, String(localized: "The answer was interrupted."))
        }
    }

    private func animate(_ animation: Animation? = .default, _ body: () -> Void) {
        if replaying {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction, body)
        } else {
            withAnimation(animation, body)
        }
    }

    private func edit(_ key: String, _ change: (inout [ChatMessage]) -> Void) {
        if key == currentKey {
            change(&messages)
        } else if var list = stash[key] {
            change(&list)
            stash[key] = list
        }
    }

    private func setStatus(_ token: String, _ status: LiveRun.Status) {
        if let current = liveRuns[token]?.status, current != status {
            liveRuns[token]?.status = status
        }
    }

    private func started(_ token: String) {
        guard let status = liveRuns[token]?.status, status == .starting || status == .queued else { return }
        animate {
            setStatus(token, .running)
        }
        withAssistant(token) { _ in }
    }

    private func withAssistant(_ token: String, create: Bool = true, animation: Animation? = nil, _ change: (inout ChatMessage) -> Void) {
        guard let run = liveRuns[token] else { return }
        var created: String?
        if let animation {
            animate(animation) {
                created = mutateAssistant(run, create: create, change)
            }
        } else {
            created = mutateAssistant(run, create: create, change)
        }
        if let created {
            liveRuns[token]?.assistantID = created
        }
    }

    private func mutateAssistant(_ run: LiveRun, create: Bool, _ change: (inout ChatMessage) -> Void) -> String? {
        var created: String?
        edit(run.key) { list in
            var index = run.assistantID.flatMap { id in list.lastIndex(where: { $0.id == id }) }
            if index == nil, create {
                let message = ChatMessage(id: "local-\(UUID().uuidString)", role: "assistant", content: "", done: false, runID: run.runID)
                let at = Self.answerSlot(in: list, after: run.userMessageID)
                list.insert(message, at: at)
                index = at
                created = message.id
            }
            if let index {
                change(&list[index])
            }
        }
        return created
    }

    private func settleEarlierTool(_ token: String, id: String, failed: Bool, preview: String?) -> Bool {
        guard let run = liveRuns[token], !run.segments.isEmpty else { return false }
        var found = false
        edit(run.key) { list in
            for segment in run.segments.reversed() {
                guard let index = list.lastIndex(where: { $0.id == segment }), let toolIndex = list[index].tools.firstIndex(where: { $0.id == id }) else { continue }
                list[index].tools[toolIndex].done = true
                list[index].tools[toolIndex].failed = failed
                if let preview, !preview.isEmpty {
                    list[index].tools[toolIndex].preview = preview
                }
                found = true
                return
            }
        }
        return found
    }

    private func joined(_ token: String, target: String) {
        guard let run = liveRuns[token] else { return }
        let key = run.key
        let owner = liveRuns.values.first(where: { $0.runID == target }) ?? runs(for: key).first(where: { $0.token != token && $0.runID == nil && $0.status != .joining && $0.status != .joined })
        if run.status != .joined, let bubble = run.userMessageID, let owner, !owner.joining.contains(bubble) {
            liveRuns[owner.token]?.joining.append(bubble)
        }
        dropEmptyAssistant(token)
        finish(token)
        if !isFollowing(target), key == currentKey {
            Task {
                await attach(key)
            }
        }
    }

    private func pendingBubble(_ token: String, userMessageID: String?, joinedRunID: String?) -> String? {
        guard let run = liveRuns[token], let shown = chatMessages(run.key) else { return nil }
        if let id = userMessageID, shown.contains(where: { $0.id == id }) {
            return id
        }
        if let joinedRunID, let message = shown.first(where: { $0.isUser && $0.runID == joinedRunID }) {
            return message.id
        }
        if let first = run.joining.first {
            return first
        }
        if let pending = runs(for: run.key).first(where: { $0.status == .joining }) {
            setStatus(pending.token, .joined)
            return pending.userMessageID
        }
        return nil
    }

    private func fold(_ token: String, event: HubRunEvent) {
        flush(token)
        guard let bubble = pendingBubble(token, userMessageID: event.userMessageID, joinedRunID: event.joinedRunID), let run = liveRuns[token] else { return }
        let key = run.key
        liveRuns[token]?.joining.removeAll { $0 == bubble }
        let closedID = event.messageID.flatMap { id in chatMessages(key)?.contains(where: { $0.id == id && $0.id != run.assistantID }) == true ? id : nil }
        var anchor = closedID
        animate(.easeOut(duration: 0.2)) {
            if let id = run.assistantID {
                var kept = false
                edit(key) { list in
                    guard let index = list.lastIndex(where: { $0.id == id }) else { return }
                    let message = list[index]
                    let empty = message.content.isEmpty && message.reasoning.isEmpty && message.tools.isEmpty && message.prompts.isEmpty && message.attachments.isEmpty
                    if empty || closedID != nil {
                        list.remove(at: index)
                        return
                    }
                    if let output = event.output, !output.isEmpty {
                        list[index].content = output
                    }
                    list[index].done = true
                    for promptIndex in list[index].prompts.indices where list[index].prompts[promptIndex].isOpen {
                        list[index].prompts[promptIndex].state = .expired
                    }
                    kept = true
                }
                if kept {
                    liveRuns[token]?.segments.append(id)
                    anchor = id
                }
            }
            edit(key) { list in
                guard let from = list.firstIndex(where: { $0.id == bubble }) else { return }
                list[from].joinedRunID = list[from].joinedRunID ?? run.runID
                guard let anchor, let index = list.lastIndex(where: { $0.id == anchor }), index > from else { return }
                let item = list.remove(at: from)
                list.insert(item, at: index)
            }
            liveRuns[token]?.assistantID = nil
            liveRuns[token]?.userMessageID = bubble
        }
        withAssistant(token) { _ in }
    }

    private func requeue(_ token: String, event: HubRunEvent) {
        guard let followup = event.followupRunID, !isFollowing(followup), let run = liveRuns[token] else { return }
        let bubble = pendingBubble(token, userMessageID: event.userMessageID, joinedRunID: nil)
        if let bubble {
            liveRuns[token]?.joining.removeAll { $0 == bubble }
            edit(run.key) { list in
                if let index = list.firstIndex(where: { $0.id == bubble }) {
                    list[index].runID = followup
                    list[index].joinedRunID = nil
                }
            }
        }
        let next = UUID().uuidString
        liveRuns[next] = LiveRun(token: next, order: nextOrder(), runID: followup, key: run.key, userMessageID: bubble, assistantID: nil, status: .queued)
        followers[next] = Task { @MainActor [weak self] in
            await self?.follow(next)
        }
    }

    private func dropEmptyAssistant(_ token: String) {
        guard let run = liveRuns[token], let id = run.assistantID else { return }
        var dropped = false
        edit(run.key) { list in
            if let index = list.lastIndex(where: { $0.id == id }) {
                let message = list[index]
                if message.content.isEmpty, message.reasoning.isEmpty, message.tools.isEmpty, message.prompts.isEmpty, message.attachments.isEmpty {
                    list.remove(at: index)
                    dropped = true
                }
            }
        }
        if dropped {
            liveRuns[token]?.assistantID = nil
        }
    }

    private func apply(_ event: HubRunEvent, to token: String) -> Bool {
        guard liveRuns[token] != nil else { return true }
        let name = event.event
        if !Self.reasoningEvents.contains(name) {
            closeReasoning(token)
        }
        switch name {
        case "message.delta", "response.output_text.delta", "assistant.delta":
            buffer(token, text: event.delta ?? "")
        case "reasoning.delta", "response.reasoning.delta", "response.reasoning_text.delta":
            buffer(token, reasoning: event.delta ?? "")
        case "run.queued":
            guard let status = liveRuns[token]?.status, status == .starting || status == .queued else { break }
            animate {
                setStatus(token, .queued)
                dropEmptyAssistant(token)
            }
        case "run.running", "run.started":
            started(token)
        case "message.joined":
            fold(token, event: event)
        case "message.requeued":
            requeue(token, event: event)
        case "tool.started":
            flush(token)
            started(token)
            let id = event.toolCallID ?? UUID().uuidString
            withAssistant(token, animation: .easeOut(duration: 0.2)) { message in
                if !message.tools.contains(where: { $0.id == id }) {
                    message.tools.append(ToolActivity(id: id, name: event.tool ?? "", preview: event.preview ?? "", done: false, failed: false))
                }
            }
        case "tool.completed", "tool.failed":
            if let id = event.toolCallID, settleEarlierTool(token, id: id, failed: event.failed || name == "tool.failed", preview: event.preview) {
                break
            }
            withAssistant(token, create: false) { message in
                if let id = event.toolCallID, let toolIndex = message.tools.firstIndex(where: { $0.id == id }) {
                    message.tools[toolIndex].done = true
                    message.tools[toolIndex].failed = event.failed || name == "tool.failed"
                    if let preview = event.preview, !preview.isEmpty {
                        message.tools[toolIndex].preview = preview
                    }
                } else if let toolIndex = message.tools.lastIndex(where: { !$0.done }) {
                    message.tools[toolIndex].done = true
                }
            }
        case "approval.request", "clarify.request":
            flush(token)
            started(token)
            guard let promptID = event.promptID, let runID = liveRuns[token]?.runID else { break }
            var added = false
            withAssistant(token, animation: .default) { message in
                if !message.prompts.contains(where: { $0.id == promptID }) {
                    message.prompts.append(ChatPrompt(id: promptID, kind: name == "approval.request" ? .approval : .clarify, text: event.text ?? "", choices: event.choices, multiSelect: event.multiSelect, runID: runID, anchor: message.content.count, connection: event.connection))
                    added = true
                }
            }
            setStatus(token, .waiting)
            if added, liveRuns[token]?.key == currentKey {
                Haptics.shared.mediumTap()
            }
        case "approval.settled", "clarify.settled":
            guard let promptID = event.promptID else { break }
            var waiting = false
            withAssistant(token, create: false, animation: .default) { message in
                if let promptIndex = message.prompts.firstIndex(where: { $0.id == promptID }), message.prompts[promptIndex].state == .open {
                    message.prompts[promptIndex].state = .expired
                }
                waiting = message.prompts.contains { $0.state == .open }
            }
            if !waiting, liveRuns[token]?.status == .waiting {
                setStatus(token, .running)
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
        case "file.created":
            if let file = event.file {
                withAssistant(token) { $0.addFiles([file]) }
            }
        case "run.completed":
            if let background = event.background, let key = liveRuns[token]?.key {
                update(key, save: false) { $0.background = background }
            }
            if !event.files.isEmpty {
                withAssistant(token) { $0.addFiles(event.files) }
            }
            complete(token, output: event.output, status: "completed", limit: event.limit)
            return true
        case "run.cancelled", "run.canceled", "run.stopped":
            complete(token, output: nil, status: "cancelled")
            return true
        case "run.failed", "run.interrupted", "error":
            complete(token, output: event.output, status: name == "run.interrupted" ? "interrupted" : "failed", limit: event.limit)
            return true
        default:
            if name.contains("delta"), !name.contains("reasoning") {
                buffer(token, text: event.delta ?? "")
            }
        }
        return false
    }

    private func buffer(_ token: String, text: String) {
        guard !text.isEmpty else { return }
        started(token)
        buffers[token, default: RunBuffer()].text += text
        closeReasoning(token)
        scheduleFlush()
    }

    private func buffer(_ token: String, reasoning: String) {
        guard !reasoning.isEmpty else { return }
        started(token)
        buffers[token, default: RunBuffer()].reasoning += reasoning
        if buffers[token]?.reasoningStartedAt == nil {
            buffers[token]?.reasoningStartedAt = .now
        }
        scheduleFlush()
    }

    private func closeReasoning(_ token: String) {
        guard let started = buffers[token]?.reasoningStartedAt else { return }
        buffers[token]?.reasoningStartedAt = nil
        buffers[token]?.reasoningSeconds += max(0, Int(Date.now.timeIntervalSince(started).rounded()))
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
            self?.flushAll()
        }
    }

    private func flushAll() {
        for token in buffers.keys {
            flush(token)
        }
    }

    private func flush(_ token: String) {
        guard let buffer = buffers[token], !buffer.text.isEmpty || !buffer.reasoning.isEmpty || buffer.reasoningSeconds > 0 else { return }
        lastFlush = .now
        buffers[token]?.text = ""
        buffers[token]?.reasoning = ""
        buffers[token]?.reasoningSeconds = 0
        withAssistant(token) { message in
            message.content += buffer.text
            message.reasoning += buffer.reasoning
            if buffer.reasoningSeconds > 0 {
                message.reasoningSeconds = (message.reasoningSeconds ?? 0) + buffer.reasoningSeconds
            }
        }
    }

    private func complete(_ token: String, output: String?, status: String, limit: HubLimitNotice? = nil) {
        closeReasoning(token)
        flush(token)
        guard let run = liveRuns[token] else { return }
        let stopped = status == "cancelled" || status == "canceled" || status == "stopped"
        let hasOutput = !(output ?? "").isEmpty
        withAssistant(token, create: hasOutput || limit != nil || status == "failed" || status == "interrupted") { message in
            if let output, !output.isEmpty {
                message.content = output
            }
            if let limit {
                message.content = UsageLimits.strip(message.content, notice: limit)
                message.limit = limit
            }
            message.done = true
            message.stopped = stopped
            message.error = status == "failed" && message.content.isEmpty && message.limit == nil
            for promptIndex in message.prompts.indices where message.prompts[promptIndex].isOpen {
                message.prompts[promptIndex].state = .expired
            }
            for toolIndex in message.tools.indices {
                message.tools[toolIndex].done = true
            }
            if status == "interrupted", message.content.isEmpty {
                message.content = String(localized: "The answer was interrupted by a server restart. Send the message again.")
            }
        }
        let current = run.key == currentKey
        finish(token)
        if current {
            Haptics.shared.mediumTap()
        }
        let seen = current && visible && run.kind == "wake" && !run.key.hasPrefix("draft-")
        let ready = !current && !stopped && !run.key.hasPrefix("draft-")
        if ready {
            update(run.key, save: false) { $0.unread = true }
        }
        let client = client
        Task {
            if seen, let client {
                try? await client.updateSession(run.key, fields: ["unread": false])
            } else if ready, let client {
                try? await client.updateSession(run.key, fields: ["unread": true])
            }
            await loadConversations()
        }
    }

    private func fail(_ token: String, _ message: String) {
        closeReasoning(token)
        flush(token)
        guard let run = liveRuns[token] else { return }
        withAssistant(token) { item in
            item.done = true
            item.error = true
        }
        let current = run.key == currentKey
        finish(token)
        if current {
            withAnimation {
                failure = message
            }
        }
    }

    private func finish(_ token: String) {
        guard let run = liveRuns[token] else { return }
        followers[token] = nil
        starts[token] = nil
        sequences[token] = nil
        buffers[token] = nil
        animate {
            liveRuns[token] = nil
        }
        if let runID = run.runID {
            settled.insert(runID)
            for index in conversations.indices where conversations[index].runs.contains(where: { $0.runID == runID }) {
                conversations[index].runs.removeAll { $0.runID == runID }
            }
            if var selected = selectedConversation, selected.runs.contains(where: { $0.runID == runID }) {
                selected.runs.removeAll { $0.runID == runID }
                selectedConversation = selected
            }
        }
        let key = run.key
        guard !key.hasPrefix("draft-") else { return }
        if key == currentKey {
            ChatCache.saveMessages(messages, for: key)
        } else if let list = stash[key] {
            ChatCache.saveMessages(list, for: key)
            if !hasLiveRuns(key) {
                stash[key] = nil
            }
        }
    }

    private func restorePrompts(_ pending: [HubPrompt], token: String) {
        guard !pending.isEmpty, let runID = liveRuns[token]?.runID else { return }
        withAssistant(token) { message in
            for prompt in pending where !message.prompts.contains(where: { $0.id == prompt.id }) {
                message.prompts.append(ChatPrompt(id: prompt.id, kind: prompt.kind == .approval ? .approval : .clarify, text: prompt.text, choices: prompt.choices, multiSelect: prompt.multiSelect, runID: runID, anchor: message.content.count, connection: prompt.connection))
            }
        }
        setStatus(token, .waiting)
    }

    func stopGenerate() {
        let candidates = runs(for: currentKey).filter { $0.status != .joining && $0.status != .joined }
        guard let run = candidates.first(where: { $0.status != .queued }) ?? candidates.first else {
            if let index = messages.lastIndex(where: { !$0.isUser && !$0.done }) {
                messages[index].done = true
                messages[index].stopped = true
            }
            return
        }
        Haptics.shared.mediumTap()
        stopRun(run)
    }

    private func stopRun(_ run: LiveRun) {
        let token = run.token
        let request = starts[token]
        followers[token]?.cancel()
        complete(token, output: nil, status: "cancelled")
        guard let client else { return }
        if let runID = run.runID {
            Task {
                try? await client.stopRun(runID)
            }
        } else if let request {
            Task {
                if let started = try? await request.value {
                    try? await client.stopRun(started.runID)
                }
            }
        }
    }

    func stopAll() {
        while let run = runs(for: currentKey).last {
            stopRun(run)
        }
    }

    func resumeIfNeeded() {
        for (token, run) in liveRuns where run.runID != nil {
            followers[token]?.cancel()
            followers[token] = Task { @MainActor [weak self] in
                await self?.follow(token)
            }
        }
        if let selected = selectedConversation, !hasLiveRuns(selected.id) {
            let id = selected.id
            Task {
                reloading.insert(id)
                await reloadMessages(id)
                reloading.remove(id)
                await attach(id)
            }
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
    func demoThinking() {
        let token = "demo-thinking"
        liveRuns[token] = LiveRun(token: token, order: nextOrder(), runID: nil, key: currentKey, userMessageID: nil, assistantID: nil, status: .running)
    }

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
            startDemoRun(user: user.id, assistant: assistant.id)
        }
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
                _ = apply(event, to: "demo")
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        if let event = Self.demoEvent(["event": "run.completed", "output": Self.demoAnswer]) {
            _ = apply(event, to: "demo")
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
            startDemoRun(user: user.id, assistant: assistant.id)
        }
        try? await Task.sleep(for: .seconds(1.2))
        await typeDemo(Self.demoIntro)
        for (index, item) in Self.demoQuestions.enumerated() {
            try? await Task.sleep(for: .seconds(0.6))
            let id = "demo-q.\(index)"
            if let event = Self.demoEvent(["event": "clarify.request", "prompt_id": id, "question": item.question, "choices": item.choices, "multi_select": item.multi]) {
                _ = apply(event, to: "demo")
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
            _ = apply(event, to: "demo")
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
                _ = apply(event, to: "demo")
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func answerDemo(_ prompt: ChatPrompt, with answer: String) {
        setPromptState(prompt.id, .sending)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if let event = Self.demoEvent(["event": "clarify.settled", "prompt_id": prompt.id]) {
                _ = self?.apply(event, to: "demo")
            }
            try? await Task.sleep(for: .milliseconds(350))
            self?.setPromptState(prompt.id, .answered(answer))
        }
    }

    private func startDemoRun(user: String, assistant: String) {
        liveRuns["demo"] = LiveRun(token: "demo", order: nextOrder(), runID: "demo", key: currentKey, userMessageID: user, assistantID: assistant, status: .running)
    }

    func openRequestedChat() async {
        if let project = UserDefaults.standard.string(forKey: "AkaiOpenProject"), !project.isEmpty {
            openProject(project)
            return
        }
        guard let id = UserDefaults.standard.string(forKey: "AkaiOpenChat"), !id.isEmpty, selectedConversation?.id != id else { return }
        let conversation = conversations.first(where: { $0.id == id }) ?? Conversation(id: id, title: "")
        await selectConversation(conversation)
    }

    private static func demoEvent(_ fields: [String: Any]) -> HubRunEvent? {
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder().decode(HubRunEvent.self, from: data)
    }
}
#endif
