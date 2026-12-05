#if os(macOS)
import Foundation

enum MacLinkState: Equatable {
    case off
    case signedOut
    case unsupported
    case outdated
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

@MainActor
final class MacLink {
    static let protocolVersion = 1
    static let delays: [TimeInterval] = [1, 2, 5, 10, 30]

    let credentials: HubCredentials
    private weak var owner: MacAccess?
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var generation = 0
    private var attempt = 0
    private var retryWork: Task<Void, Never>?
    private var pingWork: Task<Void, Never>?
    private var requests: [String: MacCancel] = [:]
    private var onlineSince: Date?
    private var refused: String?
    private var stopped = true

    init(owner: MacAccess, credentials: HubCredentials) {
        self.owner = owner
        self.credentials = credentials
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    var isOnline: Bool {
        onlineSince != nil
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
        cancelRequests()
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

    func sendUpdate() {
        guard let task, onlineSince != nil, let owner else { return }
        var message = owner.helloFields()
        message["type"] = "update"
        let gen = generation
        Task {
            do {
                try await send(message, on: task)
            } catch {
                fail(task, gen, error)
            }
        }
    }

    func sendChanged(_ folder: String) {
        guard let task, onlineSince != nil else { return }
        let gen = generation
        Task {
            do {
                try await send(["type": "changed", "folder": folder], on: task)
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
        components.percentEncodedPath = base + "/x/mac/link"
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
        cancelRequests()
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
        hello["protocol"] = Self.protocolVersion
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
            if onlineSince == nil {
                let now = Date()
                onlineSince = now
                owner?.linkChanged(.online(since: now))
                startPinging(task, gen)
            }
            owner?.ready(object)
        case "error":
            refused = object["code"] as? String
            owner?.linkRefused(code: refused, message: object["message"] as? String)
        case "request":
            perform(object, task, gen)
        case "cancel":
            if let id = object["id"] as? String {
                requests.removeValue(forKey: id)?.cancel()
            }
        case "sync":
            owner?.syncChanged(object)
        default:
            break
        }
    }

    private func perform(_ object: [String: Any], _ task: URLSessionWebSocketTask, _ gen: Int) {
        guard let owner, let id = object["id"] as? String else { return }
        let op = object["op"] as? String ?? ""
        let args = object["args"] as? [String: Any] ?? [:]
        let cancel = MacCancel()
        requests[id] = cancel
        let files = owner.files
        let jobs = owner.jobs
        let helper = owner.commandsAvailable ? MacHelper.scriptURL : nil
        let commandsOn = owner.commands
        let activity = owner.record(op: op, args: args)
        Task.detached {
            var reply: [String: Any] = ["type": "response", "id": id]
            var failure: String?
            do {
                let result: [String: Any]
                switch op {
                case "exec.start":
                    guard commandsOn else {
                        throw MacFailure("denied", "Commands are turned off on this Mac")
                    }
                    guard let helper else {
                        throw MacFailure("failed", "The helper for commands is not installed on this Mac. Ask the person to turn Commands on again in AK.AI → Settings → Access to this Mac.")
                    }
                    let job = try jobs.start(args, helper: helper)
                    result = ["job": job.id]
                case "exec.wait":
                    result = try await jobs.wait(args, cancel: cancel)
                case "exec.stop":
                    result = try jobs.stop(args)
                default:
                    guard op.hasPrefix("fs.") else {
                        throw MacFailure("unsupported", "This Mac does not know \(op)")
                    }
                    result = try await withCheckedThrowingContinuation { continuation in
                        DispatchQueue.global(qos: .userInitiated).async {
                            do {
                                continuation.resume(returning: try files.perform(op, args))
                            } catch {
                                continuation.resume(throwing: error)
                            }
                        }
                    }
                }
                reply["result"] = result
            } catch let error as MacFailure {
                failure = error.code
                reply["error"] = ["code": error.code, "message": error.message]
            } catch {
                let code = Self.code(for: error)
                failure = code
                reply["error"] = ["code": code, "message": error.localizedDescription]
            }
            await self.answer(id, reply, task, gen, activity: activity, failure: failure)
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

    private func answer(_ id: String, _ reply: [String: Any], _ task: URLSessionWebSocketTask, _ gen: Int, activity: UUID?, failure: String?) async {
        owner?.finish(activity, failure: failure)
        guard requests.removeValue(forKey: id) != nil, gen == generation else { return }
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

    private func cancelRequests() {
        let pending = requests.values
        requests = [:]
        pending.forEach { $0.cancel() }
    }

    private func startPinging(_ task: URLSessionWebSocketTask, _ gen: Int) {
        pingWork?.cancel()
        pingWork = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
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
        cancelRequests()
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
        if refused == "protocol" {
            owner?.linkChanged(.outdated)
            schedule(600, failedGen)
            return
        }
        if status == 404 {
            owner?.linkChanged(.unsupported)
            schedule(600, failedGen)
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
