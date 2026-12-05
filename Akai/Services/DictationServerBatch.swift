import Foundation
import AVFoundation

final class ServerBatchDictation: DictationEngine, @unchecked Sendable {
    static let sampleRate = 16000
    static let longest = sampleRate * 2 * 60 * 12

    let kind = DictationEngineKind.serverBatch
    var onPartial: ((String) -> Void)?
    var onEnded: ((Result<String, Error>) -> Void)?

    private let client: HubClient
    private let lock = SpeechLock()
    private var samples = Data()
    private var cancelled = false

    init(client: HubClient) {
        self.client = client
    }

    func start() throws {}

    func append(_ buffer: AVAudioPCMBuffer) {
        let chunk = SpeechAudioIO.data(of: buffer)
        guard !chunk.isEmpty else { return }
        lock.run {
            guard !cancelled, samples.count + chunk.count <= Self.longest else { return }
            samples.append(chunk)
        }
    }

    func finish() async throws -> String {
        let (audio, cancelled) = lock.run { (samples, self.cancelled) }
        if cancelled {
            throw CancellationError()
        }
        guard audio.count >= Self.sampleRate / 2 else { return "" }
        let wav = SpeechWAV.encode(pcm16: audio, sampleRate: Self.sampleRate)
        lock.run {
            samples = Data()
        }
        let text = try await client.transcribe(wav: wav)
        try Task.checkCancellation()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        lock.run {
            cancelled = true
            samples = Data()
        }
    }
}
