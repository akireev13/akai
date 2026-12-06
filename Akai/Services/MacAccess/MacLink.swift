#if os(macOS)
import Foundation

enum MacLinkState: Equatable {
    case off
    case signedOut
    case unsupported
    case refused
    case connecting
    case online(since: Date)
    case offline(retry: Date?, reason: String?)
}

final class MacOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !used else { return false }
        used = true
        return true
    }
}

final class MacOutputPump: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [String: Data] = [:]
    private var order: [String] = []

    func add(_ stream: String, _ data: Data) {
        lock.lock()
        if pending[stream] == nil {
            order.append(stream)
        }
        pending[stream, default: Data()].append(data)
        lock.unlock()
    }

    func take(all: Bool) -> [(String, String)] {
        lock.lock()
        defer { lock.unlock() }
        var out: [(String, String)] = []
        for stream in order {
            guard var data = pending[stream], !data.isEmpty else { continue }
            var cut = data.count
            if !all {
                cut = Self.boundary(data)
            }
            guard cut > 0 else { continue }
            let piece = data.prefix(cut)
            data.removeFirst(cut)
            pending[stream] = data
            out.append((stream, String(decoding: piece, as: UTF8.self)))
        }
        return out
    }

    private static func boundary(_ data: Data) -> Int {
        let bytes = [UInt8](data.suffix(4))
        var index = bytes.count - 1
        var back = 0
        while index >= 0 && back < 4 {
            let byte = bytes[index]
            back += 1
            if byte & 0x80 == 0 {
                return data.count
            }
            if byte & 0xC0 == 0xC0 {
                let need = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : 2
                return need <= back ? data.count : data.count - back
            }
            index -= 1
        }
        return data.count
    }
}

@MainActor
final class MacLink {
    static let delays: [TimeInterval] = [1, 2, 5, 10, 30]

    let credentials: HubCredentials
    private weak var owner: MacAccess?
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var generation = 0
    private var attempt = 0
    private var retryWork: Task<Void, Never>?
    private var pingWork: Task<Void, Never>?
    private var calls: [String: MacCancel] = [:]
    private var onlineSince: Date?
    private var refused: String?
    private var stopped = true
    private var sentHello: Data?

    init(owner: MacAccess, credentials: HubCredentials) {
        self.owner = owner
        self.credentials = credentials
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    func start() {
        guard stopped else { return }
        stopped = false
        attempt = 0
        connect()
    }

    func stop() {
        stopped = true
        generation += 1
        retryWork?.cancel()
        pingWork?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        onlineSince = nil
        cancelCalls()
    }

    func retryNow() {
        guard !stopped else { return }
        if onlineSince != nil {
            checkAlive()
            return
        }
        attempt = 0
        connect()
    }

    func stopCall(_ id: String) {
        calls[id]?.cancel()
    }

    func sendUpdate() {
        guard let task, onlineSince != nil, let owner else { return }
        sentHello = Self.fingerprint(owner.helloFields())
        var message = owner.helloFields()
        message["type"] = "update"
        post(message, on: task, generation)
    }

    private static func fingerprint(_ fields: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
    }

    private func post(_ message: [String: Any], on task: URLSessionWebSocketTask, _ gen: Int) {
        Task {
            do {
                try await send(message, on: task)
            } catch {
                fail(task, gen, error)
            }
        }
    }

    private var url: URL? {
        guard var components = URLComponents(url: credentials.baseURL, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        var base = components.percentEncodedPath
        while base.hasSuffix("/") {
            base.removeLast()
        }
        components.percentEncodedPath = base + "/x/mac/ws"
        components.query = nil
        return components.url
    }

    private func connect() {
        guard !stopped, let owner, let url else { return }
        generation += 1
        let gen = generation
        retryWork?.cancel()
        pingWork?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        cancelCalls()
        onlineSince = nil
        refused = nil
        owner.linkChanged(.connecting)
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(AppLanguage.code, forHTTPHeaderField: "Accept-Language")
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 16 * 1024 * 1024
        self.task = task
        task.resume()
        Task {
            await run(task, gen)
        }
    }

    private func run(_ task: URLSessionWebSocketTask, _ gen: Int) async {
        guard let owner else { return }
        var hello = owner.helloFields()
        hello["type"] = "hello"
        sentHello = Self.fingerprint(owner.helloFields())
        do {
            try await send(hello, on: task)
        } catch {
            fail(task, gen, error)
            return
        }
        while gen == generation {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                fail(task, gen, error)
                return
            }
            guard gen == generation else { return }
            handle(message, task, gen)
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message, _ task: URLSessionWebSocketTask, _ gen: Int) {
        let data: Data
        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let bytes):
            data = bytes
        @unknown default:
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = object["type"] as? String else { return }
        switch type {
        case "ready":
            if let mac = object["mac"] as? String, !mac.isEmpty {
                owner?.linkReady(mac: mac)
            }
            if onlineSince == nil {
                let now = Date()
                onlineSince = now
                owner?.linkChanged(.online(since: now))
                startPinging(task, gen)
                if let owner, Self.fingerprint(owner.helloFields()) != sentHello {
                    sendUpdate()
                }
            }
        case "error":
            refused = object["code"] as? String
            owner?.linkRefused(object["message"] as? String ?? refused)
        case "call":
            perform(object, task, gen)
        case "cancel":
            if let id = object["id"] as? String {
                calls.removeValue(forKey: id)?.cancel()
            }
        default:
            break
        }
    }

    private func perform(_ object: [String: Any], _ task: URLSessionWebSocketTask, _ gen: Int) {
        guard let owner, let id = object["id"] as? String else { return }
        let tool = object["tool"] as? String ?? ""
        let args = object["args"] as? [String: Any] ?? [:]
        let cancel = MacCancel()
        calls[id] = cancel
        let tools = owner.tools
        let helper = owner.fullAvailable ? MacHelper.scriptURL : nil
        let activity = owner.record(tool: tool, args: args, call: id)
        let pump = MacOutputPump()
        Task.detached {
            var reply: [String: Any] = ["type": "result", "id": id]
            var failure: String?
            var exit: Int32?
            do {
                let result: [String: Any]
                if tool == "run" {
                    result = try await self.runCommand(id, args, tools: tools, helper: helper, cancel: cancel, pump: pump, task: task, gen: gen)
                    exit = (result["exit"] as? NSNumber)?.int32Value
                } else {
                    result = try await withCheckedThrowingContinuation { continuation in
                        DispatchQueue.global(qos: .userInitiated).async {
                            do {
                                continuation.resume(returning: try tools.perform(tool, args))
                            } catch {
                                continuation.resume(throwing: error)
                            }
                        }
                    }
                }
                reply["ok"] = true
                reply["result"] = result
            } catch let error as MacFailure {
                failure = error.code
                reply["ok"] = false
                reply["error"] = ["code": error.code, "message": error.message]
            } catch {
                let code = Self.code(for: error)
                failure = code
                reply["ok"] = false
                reply["error"] = ["code": code, "message": error.localizedDescription]
            }
            await self.answer(id, reply, task, gen, activity: activity, failure: failure, exit: exit)
        }
    }

    nonisolated private func runCommand(_ id: String, _ args: [String: Any], tools: MacTools, helper: URL?, cancel: MacCancel, pump: MacOutputPump, task: URLSessionWebSocketTask, gen: Int) async throws -> [String: Any] {
        guard let command = args["command"] as? String, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MacFailure("failed", "command is required")
        }
        let directory: MacTools.Target
        if let cwd = args["cwd"] as? String, !cwd.isEmpty {
            directory = try tools.target(cwd, key: "cwd")
        } else if let first = tools.scopes.first {
            directory = try tools.target(first.name, key: "cwd")
        } else {
            throw MacFailure("denied", "No folders are shared on this Mac")
        }
        guard let info = MacTools.info(directory.real), info.dir else {
            throw MacFailure("not_found", "\(directory.path) is not a folder on this Mac")
        }
        let timeout = min(max((args["timeout"] as? NSNumber)?.doubleValue ?? MacRunner.defaultTimeout, 1), MacRunner.maxTimeout)
        let flusher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                await self?.flush(id, pump, all: false, task: task, gen: gen)
            }
        }
        let result: MacRunResult
        do {
            result = try await MacRunner.run(command: command, directory: directory.real, timeout: timeout, helper: helper, cancel: cancel, sink: { stream, data in
                pump.add(stream, data)
            })
        } catch {
            flusher.cancel()
            throw error
        }
        flusher.cancel()
        await flush(id, pump, all: true, task: task, gen: gen)
        if result.cancelled {
            throw MacFailure("cancelled", "The command was stopped")
        }
        return [
            "exit": result.exit.map { NSNumber(value: $0) as Any } ?? NSNull(),
            "stdout": result.stdout,
            "stderr": result.stderr,
            "duration": (result.duration * 1000).rounded() / 1000,
            "mode": result.mode,
            "timed_out": result.timedOut,
        ]
    }

    private func flush(_ id: String, _ pump: MacOutputPump, all: Bool, task: URLSessionWebSocketTask, gen: Int) async {
        guard gen == generation, calls[id] != nil else { return }
        for (stream, text) in pump.take(all: all) where !text.isEmpty {
            var offset = text.startIndex
            while offset < text.endIndex {
                let end = text.index(offset, offsetBy: 64 * 1024, limitedBy: text.endIndex) ?? text.endIndex
                try? await send(["type": "output", "id": id, "stream": stream, "data": String(text[offset..<end])], on: task)
                offset = end
            }
        }
    }

    nonisolated private static func code(for error: Error) -> String {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            switch error.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                return "not_found"
            case NSFileWriteFileExistsError:
                return "exists"
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return "denied"
            default:
                return "failed"
            }
        }
        if error.domain == NSPOSIXErrorDomain {
            switch Int32(error.code) {
            case ENOENT:
                return "not_found"
            case EEXIST:
                return "exists"
            case EACCES, EPERM:
                return "denied"
            default:
                return "failed"
            }
        }
        return "failed"
    }

    private func answer(_ id: String, _ reply: [String: Any], _ task: URLSessionWebSocketTask, _ gen: Int, activity: UUID?, failure: String?, exit: Int32?) async {
        owner?.finish(activity, call: id, failure: failure, exit: exit)
        guard calls.removeValue(forKey: id) != nil, gen == generation else { return }
        do {
            try await send(reply, on: task)
        } catch {
            fail(task, gen, error)
        }
    }

    private func send(_ object: [String: Any], on task: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func cancelCalls() {
        let pending = calls.values
        calls = [:]
        pending.forEach { $0.cancel() }
    }

    private func startPinging(_ task: URLSessionWebSocketTask, _ gen: Int) {
        pingWork?.cancel()
        pingWork = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self, gen == self.generation else { return }
                if !(await Self.ping(task)) {
                    guard gen == self.generation else { return }
                    task.cancel(with: .abnormalClosure, reason: nil)
                    self.fail(task, gen, URLError(.networkConnectionLost))
                    return
                }
            }
        }
    }

    private func checkAlive() {
        guard let task else { return }
        let gen = generation
        Task {
            if !(await Self.ping(task)), gen == generation {
                task.cancel(with: .abnormalClosure, reason: nil)
                fail(task, gen, URLError(.networkConnectionLost))
            }
        }
    }

    nonisolated private static func ping(_ task: URLSessionWebSocketTask) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = MacOnce()
            task.sendPing { error in
                if once.claim() {
                    continuation.resume(returning: error == nil)
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                if once.claim() {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func fail(_ task: URLSessionWebSocketTask, _ gen: Int, _ error: Error?) {
        guard gen == generation, !stopped else { return }
        generation += 1
        let failedGen = generation
        pingWork?.cancel()
        cancelCalls()
        let wasOnline = onlineSince
        onlineSince = nil
        self.task = nil
        let close = task.closeCode.rawValue
        let status = (task.response as? HTTPURLResponse)?.statusCode
        if close == 4003 {
            stop()
            owner?.revoked()
            return
        }
        if status == 401 {
            stop()
            owner?.linkChanged(.signedOut)
            AccountStore.shared.handle(HubError.unauthorized)
            return
        }
        if status == 404 {
            owner?.linkChanged(.unsupported)
            schedule(600, failedGen)
            return
        }
        if close == 4001 || refused == "invalid_params" {
            owner?.linkChanged(.refused)
            schedule(120, failedGen)
            return
        }
        if let wasOnline, Date().timeIntervalSince(wasOnline) > 60 {
            attempt = 0
        }
        var delay = Self.delays[min(attempt, Self.delays.count - 1)]
        attempt += 1
        if close == 4000 {
            delay = max(delay, 30)
        } else if close == 1012 {
            delay = 1
        }
        owner?.linkChanged(.offline(retry: Date().addingTimeInterval(delay), reason: Self.describe(error, status: status)))
        schedule(delay, failedGen)
    }

    private func schedule(_ delay: TimeInterval, _ gen: Int) {
        retryWork?.cancel()
        retryWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, gen == self.generation else { return }
            self.connect()
        }
    }

    private static func describe(_ error: Error?, status: Int?) -> String? {
        if let status, !(200..<300).contains(status), status != 101 {
            return String(localized: "Server error \(status).")
        }
        guard let error = error as? URLError else { return nil }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return String(localized: "No internet connection.")
        case .timedOut:
            return String(localized: "The server took too long to answer. Try again.")
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return String(localized: "Can't reach your AK.AI server.")
        default:
            return nil
        }
    }
}
#endif
