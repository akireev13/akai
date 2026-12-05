import Foundation
import Observation

enum SpeechVoice: String, CaseIterable, Identifiable {
    case kore = "Kore"
    case charon = "Charon"

    static let storageKey = "speechVoice"
    static let unsyncedKey = "speechVoiceUnsynced"
    static let standard = SpeechVoice.kore

    var id: String {
        rawValue
    }

    static var current: SpeechVoice {
        UserDefaults.standard.string(forKey: storageKey).flatMap(SpeechVoice.init(rawValue:)) ?? standard
    }
}

enum SpeechVoiceSync: Equatable {
    case keep
    case adopt(SpeechVoice)
    case push

    static func decide(server: String?, local: SpeechVoice, unsynced: Bool) -> SpeechVoiceSync {
        let stored = server.flatMap(SpeechVoice.init(rawValue:))
        if stored == local {
            return .keep
        }
        if let stored, !unsynced {
            return .adopt(stored)
        }
        return .push
    }
}

@MainActor
@Observable
final class SpeechVoices {
    static let shared = SpeechVoices()

    private(set) var available: Bool?
    private(set) var voice = SpeechVoice.current
    private(set) var revision = 0

    init() {
#if DEBUG
        if DemoMode.isOn {
            available = true
        }
#endif
    }

    func refresh(_ client: HubClient?) async {
#if DEBUG
        if DemoMode.isOn {
            available = true
            return
        }
#endif
        guard let client else { return }
        _ = try? await client.speechSettings()
    }

    func received(_ settings: HubSpeechSettings, revision seen: Int, from client: HubClient) {
        available = settings.available
        guard settings.available, seen == revision else { return }
        let unsynced = UserDefaults.standard.bool(forKey: SpeechVoice.unsyncedKey)
        switch SpeechVoiceSync.decide(server: settings.voice, local: voice, unsynced: unsynced) {
        case .keep:
            if unsynced {
                UserDefaults.standard.set(false, forKey: SpeechVoice.unsyncedKey)
            }
        case .adopt(let stored):
            store(stored)
        case .push:
            push(voice, to: client)
        }
    }

    func select(_ choice: SpeechVoice, client: HubClient?) {
        revision += 1
        store(choice)
        UserDefaults.standard.set(true, forKey: SpeechVoice.unsyncedKey)
#if DEBUG
        if DemoMode.isOn {
            return
        }
#endif
        guard let client else { return }
        push(choice, to: client)
    }

    private func store(_ choice: SpeechVoice) {
        voice = choice
        UserDefaults.standard.set(choice.rawValue, forKey: SpeechVoice.storageKey)
    }

    private func push(_ choice: SpeechVoice, to client: HubClient) {
        let current = revision
        Task {
            guard (try? await client.saveSpeechVoice(choice)) != nil, current == revision, choice == voice else { return }
            UserDefaults.standard.set(false, forKey: SpeechVoice.unsyncedKey)
        }
    }
}
