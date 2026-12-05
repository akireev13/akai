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
    @Environment(\.textScale) private var scale
    @StateObject var speechRecognizer: SpeechRecognizer = SpeechRecognizer()
    @Binding var isRecording: Bool
    var onComplete: (_ transcription: String) -> () = {_ in}

    private func toggleRecord() {
        Haptics.shared.mediumTap()
        switch speechRecognizer.state {
        case .idle:
            Task {
                isRecording = await speechRecognizer.start(onUpdate: onComplete)
            }
        case .starting, .recording:
            speechRecognizer.stop()
            isRecording = false
        case .transcribing:
            speechRecognizer.cancel()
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
                ComposerIcon(systemImage: "mic")
            }
        }
        .help(Text(speechRecognizer.state == .transcribing ? "Transcribing…" : "Dictate"))
        .accessibilityLabel(Text(speechRecognizer.state == .transcribing ? "Transcribing…" : "Dictate"))
        .buttonStyle(PlainButtonStyle())
        .overlay(alignment: .topTrailing) {
            if let text = noticeText {
                DictationNotice(text: text, isError: speechRecognizer.notice != nil)
                    .fixedSize()
                    .alignmentGuide(.top) { dimension in dimension[.bottom] + 8 }
                    .alignmentGuide(.trailing) { dimension in dimension[.trailing] - trailingReach }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: noticeText)
        .onChange(of: speechRecognizer.state) { _, state in
            if state != .recording, state != .starting, isRecording {
                isRecording = false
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

    private var trailingReach: CGFloat {
        (Metrics.control * scale).rounded() + 12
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
        RecordingView(speechRecognizer: SpeechRecognizer(), isRecording: .constant(true))
    }
}
