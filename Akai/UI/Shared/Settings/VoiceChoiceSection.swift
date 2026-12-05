import SwiftUI
import AVFoundation

struct VoiceChoiceSection: View {
    @Binding var voiceIdentifier: String
    var voices: [AVSpeechSynthesisVoice]

    private var store: SpeechVoices {
        SpeechVoices.shared
    }

    private var serverSpeech: Bool {
        store.available ?? (SpeechCapabilities.shared.flag("hub_speech") == true)
    }

    var body: some View {
        Section {
            if serverSpeech {
                Picker(selection: voiceBinding) {
                    ForEach(SpeechVoice.allCases) { voice in
                        Self.title(voice).tag(voice)
                    }
                } label: {
                    Label("Voice", systemImage: "waveform")
                        .foregroundStyle(Color(.label))
                }
                .background(SettingsDemo.anchor)
            } else {
                deviceVoice
            }
        } header: {
            Text("Speech").appFont(.headline)
        } footer: {
            if serverSpeech {
                Text("AK.AI reads answers aloud and talks in voice mode with this voice, in Russian and English.")
                    .appFont(.footnote)
            }
        }
        .task {
            await store.refresh(AccountStore.shared.client)
        }
    }

    private var deviceVoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(selection: $voiceIdentifier) {
                ForEach(voices, id: \.self.identifier) { voice in
                    Text(voice.prettyName).tag(voice.identifier)
                }
            } label: {
                Label("Voice", systemImage: "waveform")
                    .foregroundStyle(Color(.label))
            }

            Group {
#if os(macOS)
                Text("Download voices by going to Settings > Accessibility > Spoken Content > System Voice > Manage Voices.")
#else
                Text("Download voices by going to Settings > Accessibility > Spoken Content > Voices.")
#endif
            }
            .appFont(size: 13)
            .foregroundStyle(Color(.systemGray))
            .fixedSize(horizontal: false, vertical: true)

            Button(action: openVoiceSettings) {
                Text("Open Settings")
                    .appFont(size: 13)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private var voiceBinding: Binding<SpeechVoice> {
        Binding(
            get: { store.voice },
            set: { store.select($0, client: AccountStore.shared.client) }
        )
    }

    private static func title(_ voice: SpeechVoice) -> Text {
        switch voice {
        case .kore:
            return Text("Female") + Text(verbatim: " · \(voice.rawValue)")
        case .charon:
            return Text("Male") + Text(verbatim: " · \(voice.rawValue)")
        }
    }

    private func openVoiceSettings() {
#if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpeakableItems") {
            NSWorkspace.shared.open(url)
        }
#else
        let url = URL(string: "App-Prefs:root=General&path=ACCESSIBILITY")
        if let url = url, UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
#endif
    }
}
