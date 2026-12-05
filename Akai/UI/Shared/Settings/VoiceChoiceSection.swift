import SwiftUI
import AVFoundation

struct VoiceChoiceSection: View {
    @Binding var voiceIdentifier: String
    var voices: [AVSpeechSynthesisVoice]

    private var store: SpeechVoices {
        SpeechVoices.shared
    }

    private var sample: SpeechSample {
        SpeechSample.shared
    }

    private var serverSpeech: Bool {
        store.available ?? (SpeechCapabilities.shared.flag("hub_speech") == true)
    }

    var body: some View {
        Section {
            if serverSpeech {
                HStack(spacing: 6) {
                    Label("Voice", systemImage: "waveform")
                        .foregroundStyle(Color(.label))

                    Spacer(minLength: 8)

                    Picker(selection: voiceBinding) {
                        ForEach(SpeechVoice.allCases) { voice in
                            Self.title(voice).tag(voice)
                        }
                    } label: {
                        Text("Voice")
                    }
                    .labelsHidden()
                    .tint(Color.secondary)
                    .fixedSize()

                    sampleButton
                }
                .background(SettingsDemo.anchor)
                .onDisappear {
                    sample.stop()
                }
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
                Text("Download voices by going to System Settings > Accessibility > Spoken Content > System Voice > Manage Voices.")
#else
                Text("Download voices by going to Settings > Accessibility > Spoken Content > Voices.")
#endif
            }
            .appFont(size: 13)
            .foregroundStyle(Color(.systemGray))
            .fixedSize(horizontal: false, vertical: true)

            Button(action: openVoiceSettings) {
                Text(Self.openSettings)
                    .appFont(size: 13)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

#if os(macOS)
    private static let openSettings: LocalizedStringKey = "Open System Settings"
    private static let sampleIcon: CGFloat = 18
    private static let sampleTarget: CGFloat = 22
#else
    private static let openSettings: LocalizedStringKey = "Open Settings"
    private static let sampleIcon: CGFloat = 24
    private static let sampleTarget: CGFloat = 32
#endif

    private var sampleButton: some View {
        let playing = sample.playing != nil
        return Button {
            sample.toggle(store.voice, client: AccountStore.shared.client)
        } label: {
            Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
                .appFont(size: Self.sampleIcon)
                .foregroundStyle(Color.accentColor)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: Self.sampleTarget, minHeight: Self.sampleTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(playing ? Text("Stop sample") : Text("Play sample"))
        .help(playing ? Text("Stop sample") : Text("Play sample"))
    }

    private var voiceBinding: Binding<SpeechVoice> {
        Binding(
            get: { store.voice },
            set: { choice in
                store.select(choice, client: AccountStore.shared.client)
                if sample.playing != nil {
                    sample.play(choice, client: AccountStore.shared.client)
                }
            }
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
