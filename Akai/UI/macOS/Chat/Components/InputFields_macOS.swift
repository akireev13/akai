//
//  InputFields_macOS.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(macOS) || os(visionOS)
import SwiftUI
import UniformTypeIdentifiers

struct InputFieldsView: View {
    @Binding var message: String
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    @Binding var editMessage: ChatMessage?
    @State var isRecording = false
    @StateObject private var speechRecognizer = SpeechRecognizer()

    @State private var fileDropActive: Bool = false
    @State private var fileSelectingActive: Bool = false
    @FocusState private var isFocusedInput: Bool

    private var canSend: Bool {
        !conversationStore.draftIsUploading &&
        (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversationStore.draft.contains(where: { $0.file != nil }))
    }

    @MainActor private func sendMessage() {
        guard canSend, conversationStore.send(text: message, editing: editMessage) else { return }
        if speechRecognizer.isActive {
            speechRecognizer.cancel()
        }
        withAnimation {
            isRecording = false
            editMessage = nil
            message = ""
        }
        isFocusedInput = true
    }

#if os(macOS)
    var hotkeys: [HotkeyCombination] {
        [
            HotkeyCombination(keyBase: [.command], key: .kVK_ANSI_V) {
                let items = AttachmentLoader.pasteboardItems()
                if !items.isEmpty {
                    conversationStore.addAttachments(items)
                }
            }
        ]
    }
#endif

    var body: some View {
        ComposerView(
            conversationStore: conversationStore,
            accountStore: accountStore,
            canSend: canSend,
            onSend: { sendMessage() },
            onVoice: VoiceMode.enabled ? { withAnimation { AppStore.shared.appState = .voice } } : nil,
            expandable: !message.isEmpty,
            showsMic: message.isEmpty && !isRecording,
            recording: isRecording,
            field: {
                TextField("", text: $message.animation(.easeOut(duration: 0.2)), prompt: ComposerPrompt.text, axis: .vertical)
                    .focused($isFocusedInput)
                    .lineLimit(message.isEmpty ? 1...1 : 1...12)
                    .appFont(size: Metrics.composerSize)
                    .foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))
                    .textFieldStyle(.plain)
#if os(macOS)
                    .onSubmit {
                        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                            message += "\n"
                        } else {
                            sendMessage()
                        }
                    }
#endif
                    .allowsHitTesting(!fileDropActive)
#if os(macOS)
                    .addCustomHotkeys(hotkeys)
#endif
            },
            attach: {
                DictationLeading(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) {
                    Button(action: { fileSelectingActive.toggle() }) {
                        ComposerIcon(systemImage: "plus", color: Palette.text.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .help(Text("Attach Files"))
                    .fileImporter(isPresented: $fileSelectingActive,
                                  allowedContentTypes: [.item],
                                  allowsMultipleSelection: true,
                                  onCompletion: { result in
                        if case .success(let urls) = result {
                            for url in urls {
                                conversationStore.addAttachment(fileURL: url)
                            }
                        }
                    })
                }
            },
            mic: {
                RecordingView(speechRecognizer: speechRecognizer, text: $message)
            }
        )
        .overlay {
            if fileDropActive {
                DragAndDrop(cornerRadius: 22)
            }
        }
        .animation(.default, value: fileDropActive)
        .onDrop(of: [.fileURL, .image], isTargeted: $fileDropActive.animation(), perform: { providers in
            Task {
                let items = await AttachmentLoader.load(providers: providers)
                conversationStore.addAttachments(items)
            }
            return true
        })
        .contentShape(Rectangle())
        .onTapGesture {
            isFocusedInput = true
        }
        .onChange(of: editMessage) { _, newMessage in
            if newMessage != nil {
                isFocusedInput = true
            }
        }
    }
}
#endif
