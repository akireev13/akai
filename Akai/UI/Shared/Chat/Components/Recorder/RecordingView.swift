//
//  SwiftUIView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 18/12/2023.
//

import SwiftUI
import AVFoundation

struct RecordingView: View {
    @StateObject var speechRecognizer: SpeechRecognizer = SpeechRecognizer()
    @Binding var isRecording: Bool
    var onComplete: (_ transcription: String) -> () = {_ in}
    
    private func toggleRecord() {
        Task {
            await speechRecognizer.userInit()
            await toggleTranscribing()
        }
        Haptics.shared.mediumTap()
    }
    
    private func toggleTranscribing() async {
        if isRecording {
            speechRecognizer.stopTranscribing()
            onComplete(speechRecognizer.transcript)
            isRecording = false
        } else {
            speechRecognizer.resetTranscript()
            speechRecognizer.startTranscribing(onUpdate: onComplete)
            isRecording = true
        }
    }
    
    var body: some View {
        Button(action: toggleRecord) {
            if isRecording {
                Image(systemName: "stop.fill")
                    .appFont(size: 12, weight: .bold)
                    .foregroundStyle(Palette.accentText)
                    .scaledFrame(width: 34, height: 34)
                    .background(Circle().fill(Palette.accent))
                    .contentShape(Circle())
            } else {
                ComposerIcon(systemImage: "mic")
            }
        }
        .help(Text("Dictate"))
        .accessibilityLabel(Text("Dictate"))
        .buttonStyle(PlainButtonStyle())
        .onChange(of: isRecording) { oldValue, newValue in
            if newValue == false {
                speechRecognizer.stopTranscribing()
            }
        }
    }
}


struct MeetingView_Previews: PreviewProvider {
    static var previews: some View {
        RecordingView(speechRecognizer: SpeechRecognizer(), isRecording: .constant(true))
    }
}
