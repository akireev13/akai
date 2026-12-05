import Foundation
import Observation

@MainActor
@Observable
final class FileTransfer {
    enum Phase: Equatable {
        case idle
        case loading
        case ready(URL)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var received: Int64 = 0
    private(set) var expected: Int64?
    @ObservationIgnored private var task: URLSessionDownloadTask?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var generation = 0

    var isLoading: Bool {
        phase == .loading
    }

    var localURL: URL? {
        if case .ready(let url) = phase {
            return url
        }
        return nil
    }

    var fraction: Double? {
        guard let expected, expected > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(expected)))
    }

    func load(_ file: ChatAttachment) {
        guard let remote = file.url else { return }
        switch phase {
        case .loading, .ready:
            return
        case .idle, .failed:
            break
        }
        let name = file.name
        let key = file.cacheKey
        if let cached = FileDownloader.cachedCopy(of: remote, name: name, key: key) {
            phase = .ready(cached)
            return
        }
        generation += 1
        let current = generation
        received = 0
        expected = file.size
        phase = .loading
        let task = URLSession.shared.downloadTask(with: remote) { [weak self] temporary, response, error in
            let result: Result<URL, Error>
            if let error {
                result = .failure(error)
            } else if let temporary {
                result = Result { try FileDownloader.store(temporary, response: response, for: remote, name: name, key: key) }
            } else {
                result = .failure(URLError(.badServerResponse))
            }
            Task { @MainActor in
                self?.finish(result, generation: current)
            }
        }
        let gate = ProgressGate()
        observation = task.progress.observe(\.completedUnitCount) { [weak self] progress, _ in
            let done = progress.completedUnitCount
            let total = progress.totalUnitCount
            guard gate.shouldReport(done: done, total: total) else { return }
            Task { @MainActor in
                self?.update(done: done, total: total, generation: current)
            }
        }
        self.task = task
        task.resume()
    }

    func retry(_ file: ChatAttachment) {
        if case .loading = phase {
            return
        }
        phase = .idle
        load(file)
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        observation = nil
        if phase == .loading {
            phase = .idle
        }
    }

    private func update(done: Int64, total: Int64, generation current: Int) {
        guard current == generation, phase == .loading else { return }
        received = done
        if total > 0 {
            expected = total
        }
    }

    private func finish(_ result: Result<URL, Error>, generation current: Int) {
        guard current == generation else { return }
        task = nil
        observation = nil
        switch result {
        case .success(let url):
            phase = .ready(url)
        case .failure(let error):
            if (error as? URLError)?.code == .cancelled {
                phase = .idle
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}

private final class ProgressGate: @unchecked Sendable {
    private let lock = NSLock()
    private var lastStep: Int64 = -1

    func shouldReport(done: Int64, total: Int64) -> Bool {
        let step = total > 0 ? done * 200 / total : done / 131_072
        lock.lock()
        defer { lock.unlock() }
        guard step != lastStep else { return false }
        lastStep = step
        return true
    }
}
