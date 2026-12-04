import Foundation
import Observation
import WatchKit

struct ChatRoute: Hashable {
    let key: String
}

extension HubSession {
    var watchTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let snippet = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        return snippet.isEmpty ? String(localized: "New chat") : String(snippet.prefix(60))
    }
}

@MainActor
@Observable
final class WatchStore {
    static let shared = WatchStore()

    var credentials: HubCredentials?
    var sessions: [HubSession] = []
    var isLoadingSessions = false
    var sessionsError: String?
    var path: [ChatRoute] = []
    var isRequestingKey = false

    @ObservationIgnored private var chats: [String: WatchChat] = [:]
    @ObservationIgnored private var rejectedKeys: Set<String> = []
    @ObservationIgnored private var isRefreshing = false

    init() {
        credentials = CredentialStore.load()
    }

    var client: HubClient? {
        credentials.map { HubClient($0) }
    }

    func connect() {
        WatchSession.shared.requestKey()
    }

    func becameActive() {
        WatchSession.shared.activate()
        if credentials == nil {
            WatchSession.shared.requestKey()
        } else {
            Task {
                await refresh()
            }
        }
        for chat in chats.values {
            chat.wake()
        }
    }

    func receive(_ message: PhoneMessage) {
        isRequestingKey = false
        switch message {
        case .credentials(let received):
            guard !rejectedKeys.contains(received.apiKey), received != credentials else { return }
            if received.apiKey != credentials?.apiKey || received.baseURL != credentials?.baseURL {
                reset()
            }
            CredentialStore.save(received)
            credentials = received
            Task {
                await refresh()
            }
        case .signedOut:
            guard credentials != nil else { return }
            signOut()
        }
    }

    func signOut() {
        CredentialStore.save(nil)
        credentials = nil
        reset()
        Speaker.shared.stop()
    }

    @discardableResult
    func handle(_ error: Error, client: HubClient) -> Bool {
        guard let hubError = error as? HubError, hubError == .unauthorized else { return false }
        guard let current = credentials, current.apiKey == client.apiKey else { return true }
        rejectedKeys.insert(current.apiKey)
        signOut()
        WatchSession.shared.requestKey(reason: "unauthorized")
        return true
    }

    func refresh() async {
        guard let client = self.client, !isRefreshing else { return }
        isRefreshing = true
        isLoadingSessions = sessions.isEmpty
        defer {
            isRefreshing = false
            isLoadingSessions = false
        }
        do {
            let all = try await client.sessions()
            guard client.apiKey == credentials?.apiKey else { return }
            let visible = all
                .filter { !$0.archived && !$0.hidden }
                .sorted { $0.updatedAt > $1.updatedAt }
            sessions = Array(visible.prefix(15))
            sessionsError = nil
            for session in sessions where !session.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chats[session.id]?.title = session.watchTitle
            }
        } catch {
            if Task.isCancelled { return }
            if handle(error, client: client) { return }
            if sessions.isEmpty {
                sessionsError = error.localizedDescription
            }
        }
    }

    func chat(for route: ChatRoute) -> WatchChat {
        if let chat = chats[route.key] {
            return chat
        }
        let isLocal = route.key.hasPrefix("local-")
        let title = sessions.first(where: { $0.id == route.key })?.watchTitle ?? String(localized: "Chat")
        let chat = WatchChat(key: route.key, sessionID: isLocal ? nil : route.key, title: title, store: self)
        chats[route.key] = chat
        return chat
    }

    func register(_ chat: WatchChat, sessionID: String) {
        chats[sessionID] = chat
    }

    func startNewChat(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, credentials != nil else { return }
        let key = "local-" + UUID().uuidString
        let chat = WatchChat(key: key, sessionID: nil, title: WatchText.title(from: input), store: self)
        chats[key] = chat
        path = [ChatRoute(key: key)]
        chat.send(input)
    }

    private func reset() {
        for chat in chats.values {
            chat.cancel()
        }
        chats = [:]
        sessions = []
        sessionsError = nil
        path = []
    }
}

struct WatchPrompt: Identifiable, Equatable {
    enum State: Equatable {
        case open
        case sending
        case answered(String)
    }

    let prompt: HubPrompt
    var state: State = .open

    var id: String {
        prompt.id
    }
}

struct WatchMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
    }

    let id: String
    let role: Role
    let text: String
    let rendered: AttributedString
    var speech: String?
    var failed: Bool
    var runID: String?

    init(id: String, role: Role, text: String, speech: String? = nil, failed: Bool = false, runID: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.rendered = role == .assistant && !failed ? WatchText.render(text) : AttributedString(text)
        self.speech = speech
        self.failed = failed
        self.runID = runID
    }

    var spokenText: String {
        if let speech, !speech.isEmpty {
            return speech
        }
        return WatchText.speech(from: text)
    }

    static func map(_ rows: [HubHistoryRow], speech: [String: String]) -> [WatchMessage] {
        var result: [WatchMessage] = []
        for row in rows {
            switch row.role {
            case "user":
                var text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    let names = row.attachments.map(\.name)
                    if names.isEmpty && row.images.isEmpty {
                        continue
                    }
                    text = "📎 " + (names.isEmpty ? String(localized: "Photo") : names.joined(separator: ", "))
                }
                result.append(WatchMessage(id: row.id, role: .user, text: text))
            case "assistant":
                let text = WatchText.visible(row.text)
                if text.isEmpty {
                    continue
                }
                if let last = result.last, last.role == .assistant, !last.failed {
                    result[result.count - 1] = WatchMessage(id: last.id, role: .assistant, text: last.text + "\n\n" + text, runID: row.runID ?? last.runID)
                } else {
                    result.append(WatchMessage(id: row.id, role: .assistant, text: text, runID: row.runID))
                }
            default:
                continue
            }
        }
        for (runID, spoken) in speech {
            if let index = result.lastIndex(where: { $0.runID == runID }) {
                result[index].speech = spoken
            }
        }
        return Array(result.suffix(12))
    }
}

enum WatchText {
    static var inlineOptions: AttributedString.MarkdownParsingOptions {
        AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    }

    static func visible(_ text: String) -> String {
        guard text.contains("📎") else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("📎") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func render(_ text: String) -> AttributedString {
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                continue
            }
            if let title = heading(trimmed) {
                lines.append("**" + title + "**")
            } else {
                lines.append(line)
            }
        }
        let prepared = lines.joined(separator: "\n")
        if let rendered = try? AttributedString(markdown: prepared, options: inlineOptions) {
            return rendered
        }
        return AttributedString(text)
    }

    static func speech(from text: String) -> String {
        var lines: [String] = []
        for line in visible(text).components(separatedBy: "\n") {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                continue
            }
            if let title = heading(trimmed) {
                trimmed = title
            }
            for marker in ["> ", "- ", "* ", "+ "] where trimmed.hasPrefix(marker) {
                trimmed = String(trimmed.dropFirst(marker.count))
            }
            lines.append(trimmed)
        }
        let joined = lines.joined(separator: "\n")
        guard let parsed = try? AttributedString(markdown: joined, options: inlineOptions) else {
            return joined.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(parsed.characters).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func heading(_ line: String) -> String? {
        guard line.hasPrefix("#") else { return nil }
        let rest = line.drop(while: { $0 == "#" })
        guard rest.count < line.count, rest.first == " " else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    static func title(from text: String) -> String {
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        return line.count > 40 ? String(line.prefix(40)) + "…" : line
    }
}

@MainActor
@Observable
final class WatchChat {
    enum Phase: Equatable {
        case idle
        case waiting
        case reconnecting
    }

    let key: String
    var sessionID: String?
    var title: String
    var messages: [WatchMessage] = []
    var prompts: [WatchPrompt] = []
    var phase: Phase = .idle
    var isLoading = false
    var loadError: String?
    var retryInput: String?

    @ObservationIgnored private weak var store: WatchStore?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var runID: String?
    @ObservationIgnored private var lastInput: String?
    @ObservationIgnored private var wakeUp = false
    @ObservationIgnored private var speech: [String: String] = [:]

    init(key: String, sessionID: String?, title: String, store: WatchStore) {
        self.key = key
        self.sessionID = sessionID
        self.title = title
        self.store = store
    }

    func load() async {
        guard let sessionID, phase == .idle, let store, let client = store.client else { return }
        isLoading = messages.isEmpty
        defer {
            isLoading = false
        }
        do {
            let rows = try await client.messages(sessionID)
            guard phase == .idle, self.sessionID == sessionID else { return }
            messages = WatchMessage.map(rows, speech: speech)
            loadError = nil
        } catch {
            if Task.isCancelled { return }
            if store.handle(error, client: client) { return }
            if messages.isEmpty {
                loadError = error.localizedDescription
            }
        }
    }

    func send(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, phase == .idle else { return }
        Speaker.shared.stop()
        retryInput = nil
        loadError = nil
        append(WatchMessage(id: "local-" + UUID().uuidString, role: .user, text: input))
        start(input)
    }

    func retry() {
        guard let input = retryInput, phase == .idle else { return }
        retryInput = nil
        if let last = messages.last, last.role == .assistant, last.failed {
            messages.removeLast()
        }
        start(input)
    }

    func answer(_ item: WatchPrompt, with value: String) {
        let reply = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty, item.state == .open, let runID, let store, let client = store.client else { return }
        setState(.sending, for: item.id)
        Task {
            do {
                switch item.prompt.kind {
                case .approval:
                    try await client.answerApproval(runID, promptID: item.id, choice: reply)
                case .clarify:
                    try await client.answerClarify(runID, promptID: item.id, answer: reply)
                }
                setState(.answered(reply), for: item.id)
            } catch {
                if store.handle(error, client: client) { return }
                if case HubError.server(let status, _, _) = error, status == 404 || status == 409 {
                    prompts.removeAll { $0.id == item.id }
                } else {
                    setState(.open, for: item.id)
                    WKInterfaceDevice.current().play(.failure)
                }
            }
            wake()
        }
    }

    func wake() {
        wakeUp = true
    }

    func cancel() {
        runTask?.cancel()
        runTask = nil
        prompts = []
        phase = .idle
    }

    private func start(_ input: String) {
        lastInput = input
        prompts = []
        phase = .waiting
        runTask?.cancel()
        runTask = Task { [weak self] in
            await self?.run(input)
        }
    }

    private func run(_ input: String) async {
        guard let store, let client = store.client else {
            phase = .idle
            return
        }
        guard let started = await begin(input, client: client, store: store) else { return }
        runID = started.runID
        adopt(started.sessionID)
        await follow(started.runID, client: client, store: store)
    }

    private func begin(_ input: String, client: HubClient, store: WatchStore) async -> HubRunStarted? {
        var attempt = 0
        while !Task.isCancelled {
            wakeUp = false
            do {
                let started = try await client.startRun(input: input, sessionID: sessionID, attachments: [], model: nil, history: nil)
                phase = .waiting
                return started
            } catch {
                if Task.isCancelled { return nil }
                if store.handle(error, client: client) { return nil }
                attempt += 1
                guard attempt < 5, Self.isOffline(error) else {
                    fail(error.localizedDescription)
                    return nil
                }
                phase = .reconnecting
                await pause(seconds: Double(attempt) * 2)
            }
        }
        return nil
    }

    private func follow(_ runID: String, client: HubClient, store: WatchStore) async {
        var failures = 0
        while !Task.isCancelled {
            wakeUp = false
            do {
                let status = try await client.runStatus(runID, wait: 25)
                if Task.isCancelled { return }
                failures = 0
                adopt(status.sessionID)
                if status.isTerminal {
                    complete(status)
                    return
                }
                phase = .waiting
                syncPrompts(status.pending)
                if !status.pending.isEmpty {
                    await pause(seconds: 3)
                }
            } catch {
                if Task.isCancelled { return }
                if store.handle(error, client: client) { return }
                if case HubError.server(let status, _, _) = error, status == 404 {
                    fail(error.localizedDescription)
                    return
                }
                failures += 1
                phase = .reconnecting
                await pause(seconds: min(20, pow(2, Double(failures))))
            }
        }
    }

    private func pause(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !wakeUp, !Task.isCancelled, Date() < deadline {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private func adopt(_ id: String?) {
        guard let id, !id.isEmpty, sessionID != id else { return }
        sessionID = id
        store?.register(self, sessionID: id)
    }

    private func syncPrompts(_ pending: [HubPrompt]) {
        let updated = pending.map { prompt in
            prompts.first(where: { $0.id == prompt.id }) ?? WatchPrompt(prompt: prompt)
        }
        let arrived = updated.contains { item in
            !prompts.contains(where: { $0.id == item.id })
        }
        if updated != prompts {
            prompts = updated
        }
        if arrived {
            WKInterfaceDevice.current().play(.notification)
        }
    }

    private func setState(_ state: WatchPrompt.State, for id: String) {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return }
        prompts[index].state = state
    }

    private func complete(_ status: HubRunStatus) {
        runTask = nil
        prompts = []
        phase = .idle
        var text = WatchText.visible(status.output ?? "")
        var failed = false
        if text.isEmpty {
            let error = (status.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !error.isEmpty {
                text = error
                failed = true
            } else {
                switch status.status {
                case "completed":
                    text = String(localized: "Done.")
                case "cancelled", "canceled", "stopped":
                    text = String(localized: "Stopped.")
                case "interrupted":
                    text = String(localized: "The answer was interrupted by a server restart. Send the message again.")
                    failed = true
                default:
                    text = String(localized: "Something went wrong. Try again.")
                    failed = true
                }
            }
        }
        if failed {
            retryInput = lastInput
        }
        let spoken = (status.speechText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let speechText = spoken.isEmpty ? WatchText.speech(from: text) : spoken
        if let runID {
            speech[runID] = speechText
        }
        append(WatchMessage(id: "run-" + (runID ?? UUID().uuidString), role: .assistant, text: text, speech: speechText, failed: failed, runID: runID))
        WKInterfaceDevice.current().play(failed ? .failure : .notification)
        Task {
            await store?.refresh()
        }
    }

    private func fail(_ text: String) {
        runTask = nil
        prompts = []
        phase = .idle
        retryInput = lastInput
        append(WatchMessage(id: "error-" + UUID().uuidString, role: .assistant, text: text, failed: true))
        WKInterfaceDevice.current().play(.failure)
    }

    private func append(_ message: WatchMessage) {
        messages.append(message)
        if messages.count > 30 {
            messages.removeFirst(messages.count - 30)
        }
    }

    private static func isOffline(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        let codes: [URLError.Code] = [
            .notConnectedToInternet,
            .cannotConnectToHost,
            .cannotFindHost,
            .dnsLookupFailed,
            .dataNotAllowed,
            .internationalRoamingOff,
            .secureConnectionFailed,
        ]
        return codes.contains(urlError.code)
    }
}
