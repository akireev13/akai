#if os(macOS)
import Darwin
import Foundation

struct MacRunResult {
    var exit: Int32?
    var stdout: String
    var stderr: String
    var duration: TimeInterval
    var mode: String
    var timedOut: Bool
    var cancelled: Bool
}

typealias MacOutputSink = @Sendable (_ stream: String, _ data: Data) -> Void

final class MacTailBuffer: @unchecked Sendable {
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

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

final class MacStopState: @unchecked Sendable {
    private let lock = NSLock()
    private var reason: String?

    func mark(_ value: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard reason == nil else { return false }
        reason = value
        return true
    }

    var timedOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return reason == "timeout"
    }

    var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return reason == "cancel"
    }
}

enum MacRunner {
    static let keep = 1024 * 1024
    static let defaultTimeout: TimeInterval = 600
    static let maxTimeout: TimeInterval = 3600

    static func run(command: String, directory: String, timeout: TimeInterval, helper: URL?, cancel: MacCancel, sink: MacOutputSink?) async throws -> MacRunResult {
        if let helper {
            return try await full(command: command, directory: directory, timeout: timeout, helper: helper, cancel: cancel, sink: sink)
        }
        return try await sandbox(command: command, directory: directory, timeout: timeout, cancel: cancel, sink: sink)
    }

    private static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["TERM"] = "dumb"
        environment["NO_COLOR"] = "1"
        if environment["LANG"] == nil {
            environment["LANG"] = "en_US.UTF-8"
        }
        return environment
    }

    private static func sandbox(command: String, directory: String, timeout: TimeInterval, cancel: MacCancel, sink: MacOutputSink?) async throws -> MacRunResult {
        let started = Date()
        let output = Pipe()
        let errors = Pipe()
        let stdout = MacTailBuffer(limit: keep)
        let stderr = MacTailBuffer(limit: keep)

        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, 1)
        posix_spawn_file_actions_adddup2(&actions, errors.fileHandleForWriting.fileDescriptor, 2)
        posix_spawn_file_actions_addchdir_np(&actions, directory)

        var attributes: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attributes, 0)
        var unblocked: sigset_t = 0
        posix_spawnattr_setsigmask(&attributes, &unblocked)
        var defaults = [SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGTERM, SIGTSTP, SIGTTIN, SIGTTOU, SIGUSR1, SIGUSR2].reduce(sigset_t(0)) { mask, signal in mask | (sigset_t(1) << sigset_t(signal - 1)) }
        posix_spawnattr_setsigdefault(&attributes, &defaults)

        let arguments = ["/bin/zsh", "-l", "-c", command]
        let argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment().map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }

        var pid: pid_t = 0
        let status = posix_spawn(&pid, "/bin/zsh", &actions, &attributes, argv, envp)
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
        guard status == 0 else {
            throw MacFailure("failed", "Could not start the shell: \(String(cString: strerror(status)))")
        }

        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            stdout.append(chunk)
            if !chunk.isEmpty {
                sink?("stdout", chunk)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            stderr.append(chunk)
            if !chunk.isEmpty {
                sink?("stderr", chunk)
            }
        }

        let state = MacStopState()
        let group = pid
        let stop: (String) -> Void = { reason in
            guard state.mark(reason) else { return }
            kill(-group, SIGINT)
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                kill(-group, SIGTERM)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                kill(-group, SIGKILL)
            }
        }
        cancel.onCancel { stop("cancel") }
        let timer = DispatchWorkItem { stop("timeout") }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)

        let code: Int32 = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var raw: Int32 = 0
                while waitpid(pid, &raw, 0) == -1 && errno == EINTR {}
                let signal = raw & 0x7f
                continuation.resume(returning: signal == 0 ? (raw >> 8) & 0xff : 128 + signal)
            }
        }
        timer.cancel()
        try? await Task.sleep(for: .milliseconds(300))
        output.fileHandleForReading.readabilityHandler = nil
        errors.fileHandleForReading.readabilityHandler = nil
        try? output.fileHandleForReading.close()
        try? errors.fileHandleForReading.close()

        return MacRunResult(
            exit: state.timedOut ? nil : code,
            stdout: stdout.text,
            stderr: stderr.text,
            duration: Date().timeIntervalSince(started),
            mode: "sandbox",
            timedOut: state.timedOut,
            cancelled: state.cancelled
        )
    }

    private static func full(command: String, directory: String, timeout: TimeInterval, helper: URL, cancel: MacCancel, sink: MacOutputSink?) async throws -> MacRunResult {
        let started = Date()
        let task: NSUserUnixTask
        do {
            task = try NSUserUnixTask(url: helper)
        } catch {
            throw MacFailure("failed", "The helper for full access is missing on this Mac: \(error.localizedDescription)")
        }
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        task.standardInput = input.fileHandleForReading
        task.standardOutput = output.fileHandleForWriting
        task.standardError = errors.fileHandleForWriting

        let token = "AKAI-EXIT-\(UUID().uuidString)"
        let stdout = MacTailBuffer(limit: keep)
        let stderr = MacTailBuffer(limit: keep + 256)
        let marker = Data(token.utf8)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            stdout.append(chunk)
            if !chunk.isEmpty {
                sink?("stdout", chunk)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            stderr.append(chunk)
            if !chunk.isEmpty && chunk.range(of: marker) == nil {
                sink?("stderr", chunk)
            }
        }

        let state = MacStopState()
        let stop: (String) -> Void = { reason in
            guard state.mark(reason) else { return }
            try? input.fileHandleForWriting.close()
        }
        cancel.onCancel { stop("cancel") }
        let timer = DispatchWorkItem { stop("timeout") }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)

        let failure: Error? = await withCheckedContinuation { continuation in
            task.execute(withArguments: [directory, command, token]) { error in
                continuation.resume(returning: error)
            }
        }
        timer.cancel()
        try? output.fileHandleForWriting.close()
        try? errors.fileHandleForWriting.close()
        try? await Task.sleep(for: .milliseconds(300))
        output.fileHandleForReading.readabilityHandler = nil
        errors.fileHandleForReading.readabilityHandler = nil
        try? output.fileHandleForReading.close()
        try? errors.fileHandleForReading.close()
        try? input.fileHandleForWriting.close()

        var err = stderr.text
        var code: Int32?
        if let range = err.range(of: token, options: .backwards) {
            let tail = err[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            code = Int32(tail.split(separator: "\n").first.map(String.init) ?? "")
            err = String(err[..<range.lowerBound])
        }
        guard let code else {
            if let failure {
                throw MacFailure("failed", "The helper could not run the command: \(failure.localizedDescription)")
            }
            throw MacFailure("failed", "The helper ended without reporting the command's result")
        }
        let out = stdout.text
        if code == 126 && out.isEmpty && err.isEmpty {
            throw MacFailure("not_found", "The folder for the command does not exist on this Mac")
        }
        return MacRunResult(
            exit: state.timedOut ? nil : code,
            stdout: out,
            stderr: err,
            duration: Date().timeIntervalSince(started),
            mode: "full",
            timedOut: state.timedOut,
            cancelled: state.cancelled
        )
    }
}
#endif
