import Foundation
import AVFoundation
import Speech

enum DictationEngineKind {
    case appleSpeech
    case serverBatch
}

enum DictationError: LocalizedError {
    case microphoneDenied
    case noMicrophone
    case unavailable
    case nothingRecognised

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return String(localized: "Allow AK.AI to use the microphone in Settings.")
        case .noMicrophone:
            return String(localized: "No microphone is available.")
        case .unavailable:
            return String(localized: "Speech recognition is unavailable. Allow it in Settings or choose Server recognition.")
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

final class FallbackDictation: DictationEngine, @unchecked Sendable {
    let primary: DictationEngine
    let fallback: DictationEngine
    var onPartial: ((String) -> Void)?
    var onEnded: ((Result<String, Error>) -> Void)?

    private let lock = SpeechLock()
    private var heardSpeech = false
    private var primaryFailed = false

    init(primary: DictationEngine, fallback: DictationEngine) {
        self.primary = primary
        self.fallback = fallback
    }

    var kind: DictationEngineKind {
        primary.kind
    }

    func start() throws {
        primary.onPartial = { [weak self] text in
            self?.onPartial?(text)
        }
        primary.onEnded = { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.onEnded?(result)
            case .failure:
                self.lock.run {
                    self.primaryFailed = true
                }
            }
        }
        try fallback.start()
        try primary.start()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        primary.append(buffer)
        fallback.append(buffer)
    }

    func noteSpeech() {
        lock.run {
            heardSpeech = true
        }
    }

    func finish() async throws -> String {
        let (failed, heard) = lock.run { (primaryFailed, heardSpeech) }
        if !failed {
            do {
                let text = try await primary.finish()
                if !text.isEmpty || !heard {
                    fallback.cancel()
                    return text
                }
            } catch is CancellationError {
                fallback.cancel()
                throw CancellationError()
            } catch {
                if !heard {
                    fallback.cancel()
                    throw error
                }
            }
        } else {
            primary.cancel()
        }
        return try await fallback.finish()
    }

    func cancel() {
        primary.cancel()
        fallback.cancel()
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

    static func prepare() async throws -> Bool {
        guard await DictationPermissions.microphone() else {
            throw DictationError.microphoneDenied
        }
        let client = AccountStore.shared.client
        await SpeechCapabilities.shared.refresh(client)
        if DictationRecognition.current == .server, serverAvailable {
            return false
        }
        return await DictationPermissions.speech()
    }

    static func make(speechAuthorized: Bool) throws -> DictationEngine {
        let locale = Locale(identifier: DictationLanguage.current.localeIdentifier)
        let client = serverAvailable ? AccountStore.shared.client : nil
        if DictationRecognition.current == .server, let client {
            return ServerBatchDictation(client: client)
        }
        if speechAuthorized, let apple = AppleSpeechDictation(locale: locale) {
            if let client {
                return FallbackDictation(primary: apple, fallback: ServerBatchDictation(client: client))
            }
            return apple
        }
        if let client {
            return ServerBatchDictation(client: client)
        }
        throw DictationError.unavailable
    }
}
