import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class Speaker {
    static let shared = Speaker()

    private(set) var speakingID: String?

    private let synthesizer = AVSpeechSynthesizer()
    private let relay = SpeechRelay()
    @ObservationIgnored private var current: ObjectIdentifier?

    init() {
        synthesizer.delegate = relay
        relay.onEnd = { @Sendable identifier in
            Task { @MainActor in
                Speaker.shared.ended(identifier)
            }
        }
    }

    func toggle(_ text: String, id: String) {
        if speakingID == id {
            stop()
        } else {
            speak(text, id: id)
        }
    }

    func speak(_ text: String, id: String) {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        if synthesizer.isSpeaking {
            current = nil
            synthesizer.stopSpeaking(at: .immediate)
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: content)
        utterance.voice = AVSpeechSynthesisVoice(language: Self.language(for: content))
        current = ObjectIdentifier(utterance)
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        guard speakingID != nil || synthesizer.isSpeaking else { return }
        current = nil
        speakingID = nil
        synthesizer.stopSpeaking(at: .immediate)
        deactivate()
    }

    private func ended(_ identifier: ObjectIdentifier) {
        guard identifier == current else { return }
        current = nil
        speakingID = nil
        deactivate()
    }

    private func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static func language(for text: String) -> String {
        var cyrillic = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0400...0x04FF:
                cyrillic += 1
            case 0x41...0x5A, 0x61...0x7A:
                latin += 1
            default:
                break
            }
        }
        if cyrillic > 0 && cyrillic >= latin {
            return "ru-RU"
        }
        return AVSpeechSynthesisVoice.currentLanguageCode()
    }
}

final class SpeechRelay: NSObject, AVSpeechSynthesizerDelegate {
    var onEnd: (@Sendable (ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onEnd?(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onEnd?(ObjectIdentifier(utterance))
    }
}
