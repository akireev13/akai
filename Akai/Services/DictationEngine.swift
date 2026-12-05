import Foundation
import AVFoundation
import Speech

enum DictationEngineKind {
    case appleSpeech
    case serverBatch
    case serverStreaming
}

enum DictationError: LocalizedError {
    case microphoneDenied
    case noMicrophone
    case unavailable
    case nothingRecognised

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
#if os(macOS)
            return String(localized: "Allow AK.AI to use the microphone in System Settings.")
#else
            return String(localized: "Allow AK.AI to use the microphone in Settings.")
#endif
        case .noMicrophone:
            return String(localized: "No microphone is available.")
        case .unavailable:
#if os(macOS)
            return String(localized: "Speech recognition is unavailable. Allow it in System Settings or choose Server recognition.")
#else
            return String(localized: "Speech recognition is unavailable. Allow it in Settings or choose Server recognition.")
#endif
        case .nothingRecognised:
            return String(localized: "Could not make out any words.")
        }
    }
}

protocol DictationEngine: AnyObject {
    var kind: DictationEngineKind { get }
    var onPartial: ((String) -> Void)? { get set }
    var onEnded: ((Result<String, Error>) -> Void)? { get set }
    func start() throws
    func append(_ buffer: AVAudioPCMBuffer)
    func noteSpeech()
    func finish() async throws -> String
    func cancel()
}

extension DictationEngine {
    func noteSpeech() {}
}

final class ChainDictation: DictationEngine, @unchecked Sendable {
    typealias Maker = () -> DictationEngine?

    var onPartial: ((String) -> Void)?
    var onEnded: ((Result<String, Error>) -> Void)?

    private let lock = SpeechLock()
    private var makers: [Maker]
    private var current: DictationEngine
    private var recording = Data()
    private var heardSpeech = false
    private var cancelled = false

    init?(_ makers: [Maker]) {
        var remaining = makers
        while !remaining.isEmpty {
            if let engine = remaining.removeFirst()() {
                current = engine
                self.makers = remaining
                return
            }
        }
        return nil
    }

    var kind: DictationEngineKind {
        lock.run { current.kind }
    }

    func start() throws {
        let engine = lock.run { current }
        wire(engine)
        do {
            try engine.start()
        } catch {
            guard advance(replay: false) else { throw error }
        }
    }

    private func wire(_ engine: DictationEngine) {
        engine.onPartial = { [weak self, weak engine] text in
            guard let self, let engine, self.lock.run({ self.current === engine }) else { return }
            self.onPartial?(text)
        }
        engine.onEnded = { [weak self, weak engine] result in
            guard let self, let engine, self.lock.run({ self.current === engine }) else { return }
            switch result {
            case .success:
                self.onEnded?(result)
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                if !self.advance(replay: true) {
                    self.onEnded?(result)
                }
            }
        }
    }

    @discardableResult
    private func advance(replay: Bool) -> Bool {
        while true {
            let maker: Maker? = lock.run {
                guard !cancelled, !makers.isEmpty else { return nil }
                return makers.removeFirst()
            }
            guard let maker else { return false }
            guard let engine = maker() else { continue }
            wire(engine)
            do {
                try engine.start()
            } catch {
                continue
            }
            let old: DictationEngine = lock.run {
                let old = current
                current = engine
                if replay {
                    for buffer in Self.buffers(from: recording) {
                        engine.append(buffer)
                    }
                }
                return old
            }
            old.cancel()
            return true
        }
    }

    private static func buffers(from data: Data) -> [AVAudioPCMBuffer] {
        var result: [AVAudioPCMBuffer] = []
        let frameBytes = 3200
        var offset = data.startIndex
        while offset < data.endIndex {
            let end = min(offset + frameBytes, data.endIndex)
            let frames = (end - offset) / 2
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: SpeechAudioIO.captureFormat, frameCapacity: AVAudioFrameCount(frames)), let target = buffer.int16ChannelData else { break }
            data[offset..<offset + frames * 2].withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    memcpy(target[0], base, frames * 2)
                }
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            result.append(buffer)
            offset = end
        }
        return result
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let chunk = SpeechAudioIO.data(of: buffer)
        let engine: DictationEngine = lock.run {
            if recording.count + chunk.count <= ServerBatchDictation.longest {
                recording.append(chunk)
            }
            return current
        }
        engine.append(buffer)
    }

    func noteSpeech() {
        lock.run {
            heardSpeech = true
        }
        lock.run { current }.noteSpeech()
    }

    func finish() async throws -> String {
        while true {
            let engine = lock.run { current }
            do {
                let text = try await engine.finish()
                let heard = lock.run { heardSpeech }
                if !text.isEmpty || !heard || Task.isCancelled {
                    return text
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled {
                    throw CancellationError()
                }
                guard advance(replay: true) else { throw error }
                continue
            }
            guard advance(replay: true) else { return "" }
        }
    }

    func cancel() {
        let engine: DictationEngine = lock.run {
            cancelled = true
            return current
        }
        engine.cancel()
    }
}

enum DictationPermissions {
    static func microphone() async -> Bool {
#if os(iOS)
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        default:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
#else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        default:
            return false
        }
#endif
    }

    static func speech() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        default:
            return false
        }
    }
}

@MainActor
enum DictationEngines {
    static var serverAvailable: Bool {
        AccountStore.shared.client != nil && SpeechCapabilities.shared.flag("hub_transcribe") != false
    }

    static var streamingAvailable: Bool {
        AccountStore.shared.client != nil && DictationRecognition.current != .device && SpeechCapabilities.shared.flag("hub_transcribe_stream") == true
    }

    static func prepare() async throws -> Bool {
        guard await DictationPermissions.microphone() else {
            throw DictationError.microphoneDenied
        }
        await SpeechCapabilities.shared.refresh(AccountStore.shared.client)
        switch DictationRecognition.current {
        case .device:
            return await DictationPermissions.speech()
        case .automatic, .server:
            if streamingAvailable || (DictationRecognition.current == .server && serverAvailable) {
                return SFSpeechRecognizer.authorizationStatus() == .authorized
            }
            return await DictationPermissions.speech()
        }
    }

    static func make(speechAuthorized: Bool, allowStreaming: Bool = true) throws -> DictationEngine {
        let locale = Locale(identifier: DictationLanguage.current.localeIdentifier)
        let client = AccountStore.shared.client
        let streaming = allowStreaming && streamingAvailable
        let batch = serverAvailable
        let stream: ChainDictation.Maker = {
            guard streaming, let client else { return nil }
            return ServerStreamingDictation(client: client)
        }
        let apple: ChainDictation.Maker = {
            guard speechAuthorized else { return nil }
            return AppleSpeechDictation(locale: locale)
        }
        let server: ChainDictation.Maker = {
            guard batch, let client else { return nil }
            return ServerBatchDictation(client: client)
        }
        let makers: [ChainDictation.Maker]
        switch DictationRecognition.current {
        case .automatic:
            makers = [stream, apple, server]
        case .device:
            makers = [apple, server]
        case .server:
            makers = [stream, server, apple]
        }
        guard let chain = ChainDictation(makers) else {
            throw DictationError.unavailable
        }
        return chain
    }

    static func makeStream(pause: Int) -> ServerStreamingDictation? {
        guard streamingAvailable, let client = AccountStore.shared.client else { return nil }
        return ServerStreamingDictation(client: client, pause: pause)
    }
}
