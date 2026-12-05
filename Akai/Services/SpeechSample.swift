import Foundation
import Observation

@MainActor
@Observable
final class SpeechSample {
    static let shared = SpeechSample()

    private(set) var playing: SpeechVoice?
    private let reader = ServerSpeechReader()

    static var phrase: String {
        String(localized: "Hi! This is how I'll sound when I read answers aloud.")
    }

    static func request(_ voice: SpeechVoice, client: HubClient) -> URLRequest {
        client.speechSayRequest(text: phrase, voice: voice, format: ServerSpeechReader.audioFormat)
    }

    func toggle(_ voice: SpeechVoice, client: HubClient?) {
        if playing != nil {
            stop()
        } else {
            play(voice, client: client)
        }
    }

    func play(_ voice: SpeechVoice, client: HubClient?) {
        guard let client else { return }
        if SpeechSynthesizer.shared.isSpeaking {
            Task {
                await SpeechSynthesizer.shared.stopSpeaking()
            }
        }
        playing = voice
        reader.read(Self.phrase, client: client, voice: voice) { [weak self] _ in
            self?.playing = nil
        }
    }

    func stop() {
        reader.stop()
        playing = nil
    }
}
