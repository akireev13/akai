#if DEBUG
import SwiftUI

@MainActor
@Observable
final class DemoVoiceSession: VoiceScreenModel {
    private(set) var phase: VoiceSession.Phase
    private(set) var isMuted: Bool
    private(set) var inputLevel: Float = 0
    private(set) var outputLevel: Float = 0
    private(set) var transcript: String
    private(set) var caption: String
    private(set) var errorMessage: String?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    var isActive: Bool {
        phase == .speaking || phase == .thinking
    }

    static func fromLaunch() -> DemoVoiceSession? {
        guard let screen = DemoMode.screen, screen.hasPrefix("voice") else { return nil }
        let question = "Что посмотреть в Хельсинки, если весь день идёт дождь?"
        switch screen {
        case "voice-connecting":
            return DemoVoiceSession(phase: .starting)
        case "voice-thinking":
            return DemoVoiceSession(phase: .thinking, transcript: question)
        case "voice-speaking":
            return DemoVoiceSession(phase: .speaking, caption: "Начните с Атенеума и Kiasma — они стоят рядом. Пообедайте на крытом рынке Хаканиеми, а вечером сходите в сауну Löyly: в дождь она даже лучше.")
        case "voice-muted":
            return DemoVoiceSession(phase: .listening, muted: true)
        default:
            return DemoVoiceSession(phase: .listening, transcript: question)
        }
    }

    init(phase: VoiceSession.Phase, muted: Bool = false, transcript: String = "", caption: String = "") {
        self.phase = phase
        self.isMuted = muted
        self.transcript = transcript
        self.caption = caption
        ticker = Task { [weak self] in
            let begin = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self else { return }
                self.step(Date().timeIntervalSince(begin))
            }
        }
    }

    private func step(_ elapsed: Double) {
        let syllables = max(0, sin(elapsed * 9)) * (0.55 + 0.45 * sin(elapsed * 1.7))
        let phrase = sin(elapsed * 0.8) > -0.6 ? 1.0 : 0.15
        let value = Float(min(max(syllables * phrase, 0), 1))
        switch phase {
        case .listening:
            inputLevel = isMuted ? 0 : value * 0.8
        case .speaking:
            outputLevel = value
        default:
            break
        }
    }

    func toggleMute() {
        isMuted.toggle()
    }

    func interrupt(preroll: Bool) {}

    func retry() {}
}
#endif
