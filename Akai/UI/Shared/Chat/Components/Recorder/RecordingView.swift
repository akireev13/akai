//
//  SwiftUIView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 18/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import AVFoundation

struct RecordingView: View {
    @ObservedObject var speechRecognizer: SpeechRecognizer
    @Binding var text: String

    private func toggleRecord() {
        Haptics.shared.mediumTap()
        switch speechRecognizer.state {
        case .idle:
            start()
        case .starting, .recording:
            speechRecognizer.stop()
        case .transcribing:
            speechRecognizer.cancel()
        }
    }

    private func start() {
        let binding = $text
        let original = text
        let recognizer = speechRecognizer
        Task {
            var merger = DictationTextMerger(original: original)
            _ = await recognizer.start(onUpdate: { dictation in
                let current = binding.wrappedValue
                let merged = merger.merge(dictation, into: current)
                if merged != current {
                    binding.wrappedValue = merged
                }
            })
        }
    }

    var body: some View {
        Button(action: toggleRecord) {
            switch speechRecognizer.state {
            case .recording:
                PrimaryDisc(systemImage: "stop.fill", enabled: true)
            case .starting, .transcribing:
                ProgressView()
                    .controlSize(.small)
                    .scaledFrame(width: Metrics.control, height: Metrics.control)
                    .contentShape(Rectangle())
            case .idle:
                ComposerIcon(systemImage: "mic", trailingInset: 6)
            }
        }
        .help(Text(label))
        .accessibilityLabel(Text(label))
        .buttonStyle(PlainButtonStyle())
    }

    private var label: LocalizedStringKey {
        switch speechRecognizer.state {
        case .transcribing:
            return "Transcribing…"
        case .starting, .recording:
            return "Stop dictation"
        case .idle:
            return "Dictate"
        }
    }
}

struct DictationLeading<Content: View>: View {
    @ObservedObject var speechRecognizer: SpeechRecognizer
    @Binding var isRecording: Bool
    private let content: Content

    init(speechRecognizer: SpeechRecognizer, isRecording: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.speechRecognizer = speechRecognizer
        _isRecording = isRecording
        self.content = content()
    }

    var body: some View {
        ZStack {
            if speechRecognizer.state == .recording {
                DictationStopButton {
                    Haptics.shared.mediumTap()
                    speechRecognizer.stop()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                content
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: speechRecognizer.state)
        .overlay(alignment: .topLeading) {
            if let text = noticeText {
                DictationNotice(text: text, isError: speechRecognizer.notice != nil)
                    .fixedSize()
                    .alignmentGuide(.top) { dimension in dimension[.bottom] + 8 }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: noticeText)
        .onChange(of: speechRecognizer.state) { _, state in
            let recording = state == .recording
            if isRecording != recording {
                isRecording = recording
            }
        }
        .onChange(of: isRecording) { _, newValue in
            if !newValue, speechRecognizer.state == .recording || speechRecognizer.state == .starting {
                speechRecognizer.cancel()
            }
        }
        .onDisappear {
            speechRecognizer.cancel()
        }
    }

    private var noticeText: String? {
        if let notice = speechRecognizer.notice {
            return notice
        }
        if speechRecognizer.state == .transcribing, speechRecognizer.usesServer {
            return String(localized: "Transcribing…")
        }
        return nil
    }
}

struct DictationStopButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "stop.fill")
                .appFont(size: Metrics.type(20))
                .foregroundStyle(Palette.text.opacity(0.7))
                .scaledFrame(width: Metrics.control, height: Metrics.control)
                .background(Circle().fill(Palette.containerHighest.opacity(0.96)))
                .overlay(Circle().strokeBorder(Palette.border.opacity(0.75), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text("Stop dictation"))
        .accessibilityLabel(Text("Stop dictation"))
    }
}

struct DictationNotice: View {
    var text: String
    var isError: Bool

    var body: some View {
        Text(text)
            .appFont(size: Metrics.type(13), weight: .medium)
            .foregroundStyle(isError ? Palette.danger : Palette.text)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 260)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .chromeSurface(Capsule())
    }
}

struct MeetingView_Previews: PreviewProvider {
    static var previews: some View {
        RecordingView(speechRecognizer: SpeechRecognizer(), text: .constant(""))
    }
}
