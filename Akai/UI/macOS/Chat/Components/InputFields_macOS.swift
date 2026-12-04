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
    @Binding var editMessage: ChatMessage?
    @State var isRecording = false

    @State private var fileDropActive: Bool = false
    @State private var fileSelectingActive: Bool = false
    @FocusState private var isFocusedInput: Bool

    private var canSend: Bool {
        !conversationStore.draftIsUploading &&
        (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversationStore.draft.contains(where: { $0.file != nil }))
    }

    @MainActor private func sendMessage() {
        guard canSend, conversationStore.send(text: message, editing: editMessage) else { return }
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
        VStack(alignment: .leading, spacing: 8) {
            if !conversationStore.draft.isEmpty {
                AttachmentTrayView(items: conversationStore.draft, onRemove: conversationStore.removeAttachment)
                    .padding(.top, 8)
            }

            ZStack(alignment: .trailing) {
                TextField("Message", text: $message.animation(.easeOut(duration: 0.3)), axis: .vertical)
                    .focused($isFocusedInput)
                    .appFont(size: 14)
                    .frame(maxWidth: .infinity)
                    .scaledFrame(minHeight: 40)
                    .clipped()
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
                    .padding(.trailing, 100)

                HStack {
                    RecordingView(isRecording: $isRecording.animation()) { transcription in
                        withAnimation(.easeIn(duration: 0.3)) {
                            self.message = transcription
                        }
                    }

                    SimpleFloatingButton(systemImage: "paperclip", onClick: { fileSelectingActive.toggle() })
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

                    Group {
                        switch conversationStore.conversationState {
                        case .loading:
                            SimpleFloatingButton(systemImage: "square.fill", onClick: conversationStore.stopGenerate)
                                .help(Text("Stop"))
                        default:
                            if conversationStore.draftIsUploading {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                SimpleFloatingButton(systemImage: "paperplane.fill", onClick: { Task { sendMessage() } })
                                    .showIf(canSend)
                            }
                        }
                    }
                }
            }
        }
        .transition(.slide)
        .padding(.horizontal)
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(
                    Color.gray2Custom,
                    style: StrokeStyle(lineWidth: 1)
                )
        )
        .overlay {
            if fileDropActive {
                DragAndDrop(cornerRadius: 10)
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
