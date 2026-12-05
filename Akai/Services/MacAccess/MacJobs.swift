#if os(macOS)
import Foundation

final class MacCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handlers: [() -> Void] = []

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        cancelled = true
        let pending = handlers
        handlers = []
        lock.unlock()
        pending.forEach { $0() }
    }

    func onCancel(_ handler: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        handlers.append(handler)
        lock.unlock()
    }
}

final class MacJob: @unchecked Sendable, Identifiable {
    static let keep = 2 * 1024 * 1024
    static let chunk = 256 * 1024

    let id: String
    let command: String
    let cwd: String
    let started = Date()

    private let lock = NSLock()
    private var base: Int64 = 0
    private var data = Data()
    private var code: Int32?
    private var ended: Date?
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var stopper: (() -> Void)?
    private var stopRequested = false

    init(id: String, command: String, cwd: String) {
        self.id = id
        self.command = command
        self.cwd = cwd
    }

    var exitCode: Int32? {
        lock.lock()
        defer { lock.unlock() }
        return code
    }

    var finished: Date? {
        lock.lock()
        defer { lock.unlock() }
        return ended
    }

    var isDone: Bool {
        finished != nil
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        if data.count > Self.keep {
            let drop = data.count - Self.keep
            data.removeFirst(drop)
            base += Int64(drop)
        }
        lock.unlock()
    }

    func finish(_ exit: Int32) {
        lock.lock()
        guard ended == nil else {
            lock.unlock()
            return
        }
        code = exit
        ended = Date()
        let pending = waiters
        waiters = [:]
        stopper = nil
        lock.unlock()
        pending.values.forEach { $0.resume() }
    }

    func setStopper(_ stop: @escaping () -> Void) {
        lock.lock()
        let already = stopRequested
        stopper = stop
        lock.unlock()
        if already {
            stop()
        }
    }

    func stop() {
        lock.lock()
        stopRequested = true
        let stop = stopper
        stopper = nil
        lock.unlock()
        stop?()
    }

    func wait(timeout: TimeInterval, cancel: MacCancel) async {
        let token = UUID()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if ended != nil {
                lock.unlock()
                continuation.resume()
                return
            }
            waiters[token] = continuation
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.release(token)
            }
            cancel.onCancel { [weak self] in
                self?.release(token)
            }
        }
    }

    private func release(_ token: UUID) {
        lock.lock()
        let continuation = waiters.removeValue(forKey: token)
        lock.unlock()
        continuation?.resume()
    }

    func output(since: Int64) -> (start: Int64, text: String, next: Int64) {
        lock.lock()
        defer { lock.unlock() }
        let end = base + Int64(data.count)
        let start = min(max(since, base), end)
        var stop = min(start + Int64(Self.chunk), end)
        if stop < end {
            var probe = stop
            while probe > start && probe > stop - 4 {
                let byte = data[data.startIndex + Int(probe - base)]
                if byte & 0xC0 != 0x80 {
                    break
                }
                probe -= 1
            }
            if probe > start {
                stop = probe
            }
        }
        let slice = data[(data.startIndex + Int(start - base))..<(data.startIndex + Int(stop - base))]
        return (start, String(decoding: slice, as: UTF8.self), stop)
    }

    func tail(_ count: Int) -> String {
        lock.lock()
        defer { lock.unlock() }
        let slice = data.suffix(count)
        return String(decoding: slice, as: UTF8.self)
    }
}

final class MacJobs: @unchecked Sendable {
    static let keepFinished: TimeInterval = 30 * 60

    private let lock = NSLock()
    private var jobs: [String: MacJob] = [:]
    private var activity: NSObjectProtocol?
    var onChange: (() -> Void)?

    var all: [MacJob] {
        lock.lock()
        defer { lock.unlock() }
        return jobs.values.sorted { $0.started > $1.started }
    }

    func job(_ id: String) -> MacJob? {
        lock.lock()
        defer { lock.unlock() }
        return jobs[id]
    }

    static var home: String {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }

    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func start(_ args: [String: Any], helper: URL) throws -> MacJob {
        guard let command = args["command"] as? String, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MacFailure("failed", "command is required")
        }
        let requested = (args["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? Self.home
        guard requested.hasPrefix("/") else {
            throw MacFailure("failed", "cwd must be an absolute path")
        }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: requested, isDirectory: &isDirectory)
        if exists && !isDirectory.boolValue {
            throw MacFailure("not_a_folder", "\(requested) is a file")
        }
        var prefix = ""
        if let env = args["env"] as? [String: Any] {
            for (key, value) in env.sorted(by: { $0.key < $1.key }) {
                guard key.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
                    throw MacFailure("failed", "\(key) is not a valid variable name")
                }
                prefix += "export \(key)=\(Self.quote("\(value)")); "
            }
        }
        let job = MacJob(id: "j" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased(), command: command, cwd: requested)
        let task: NSUserUnixTask
        do {
            task = try NSUserUnixTask(url: helper)
        } catch {
            throw MacFailure("failed", "The helper for commands is missing on this Mac. Ask the person to turn Commands on again in AK.AI → Settings → Access to this Mac.")
        }
        lock.lock()
        prune()
        jobs[job.id] = job
        lock.unlock()
        updateActivity()
        run(job, task: task, command: prefix + command)
        onChange?()
        return job
    }

    private func run(_ job: MacJob, task: NSUserUnixTask, command: String) {
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        task.standardInput = input.fileHandleForReading
        task.standardOutput = output.fileHandleForWriting
        task.standardError = errors.fileHandleForWriting
        let status = MacOutputBuffer(limit: 4096)
        output.fileHandleForReading.readabilityHandler = { handle in
            job.append(handle.availableData)
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            status.append(handle.availableData)
        }
        job.setStopper {
            try? input.fileHandleForWriting.close()
        }
        let token = "AKAI-EXIT-\(UUID().uuidString)"
        task.execute(withArguments: [job.cwd, command, token]) { [weak self] error in
            try? output.fileHandleForWriting.close()
            try? errors.fileHandleForWriting.close()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
                output.fileHandleForReading.readabilityHandler = nil
                errors.fileHandleForReading.readabilityHandler = nil
                try? output.fileHandleForReading.close()
                try? errors.fileHandleForReading.close()
                try? input.fileHandleForWriting.close()
                let report = status.text()
                var code: Int32?
                if let range = report.range(of: token, options: .backwards) {
                    code = Int32(report[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? "")
                }
                if code == 126 && job.tail(1).isEmpty {
                    job.append(Data("AK.AI: the folder \(job.cwd) does not exist on this Mac.\n".utf8))
                }
                if code == nil {
                    let reason = error?.localizedDescription ?? "the helper ended without reporting the result"
                    job.append(Data("AK.AI: the command could not run: \(reason)\n".utf8))
                }
                job.finish(code ?? 127)
                self?.updateActivity()
                self?.onChange?()
            }
        }
    }

    func wait(_ args: [String: Any], cancel: MacCancel) async throws -> [String: Any] {
        guard let id = args["job"] as? String, let job = job(id) else {
            throw MacFailure("not_found", "No such job")
        }
        let since = (args["since"] as? NSNumber)?.int64Value ?? 0
        let timeout = min(max((args["timeout"] as? NSNumber)?.doubleValue ?? 30, 0), 50)
        if !job.isDone && timeout > 0 {
            await job.wait(timeout: timeout, cancel: cancel)
        }
        let chunk = job.output(since: since)
        var result: [String: Any] = [
            "start": chunk.start,
            "output": chunk.text,
            "next": chunk.next,
            "done": job.isDone,
        ]
        if let code = job.exitCode {
            result["exit_code"] = Int(code)
        } else {
            result["exit_code"] = NSNull()
        }
        return result
    }

    func stop(_ args: [String: Any]) throws -> [String: Any] {
        guard let id = args["job"] as? String, let job = job(id) else {
            throw MacFailure("not_found", "No such job")
        }
        job.stop()
        return [:]
    }

    func stopAll() {
        all.filter { !$0.isDone }.forEach { $0.stop() }
    }

    private func prune() {
        let now = Date()
        jobs = jobs.filter { _, job in
            guard let finished = job.finished else { return true }
            return now.timeIntervalSince(finished) < Self.keepFinished
        }
    }

    private func updateActivity() {
        lock.lock()
        let running = jobs.values.contains { !$0.isDone }
        if running && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Claude is running a command on this Mac")
        } else if !running, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        lock.unlock()
    }
}

final class MacOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        if data.count > limit {
            data.removeFirst(data.count - limit)
        }
        lock.unlock()
    }

    func text() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
#endif
