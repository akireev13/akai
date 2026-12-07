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
    @State private var message = ""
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
        (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversationStore.draft.contains(where: { $0.file != nil }) || !conversationStore.draftFolders.isEmpty)
    }

#if os(macOS)
    private var grantsFolders: Bool {
#if DEBUG
        if DemoMode.isOn {
            return true
        }
#endif
        return SpeechCapabilities.shared.flag("hub_mac") == true
    }

    @MainActor private func pickFolders() {
        for folder in MacAccess.shared.pickFolders() {
            conversationStore.addFolder(folder)
        }
        isFocusedInput = true
    }

    @MainActor private func drop(_ providers: [NSItemProvider]) async {
        var rest: [NSItemProvider] = []
        var folders: [URL] = []
        for provider in providers {
            if grantsFolders, let url = await AttachmentLoader.folderURL(from: provider) {
                folders.append(url)
            } else {
                rest.append(provider)
            }
        }
        for folder in MacAccess.shared.grant(folders) {
            conversationStore.addFolder(folder)
        }
        conversationStore.addAttachments(await AttachmentLoader.load(providers: rest))
    }
#endif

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
            showsMic: !isRecording,
            recording: isRecording,
            field: {
                TextField("", text: $message.animation(.easeOut(duration: 0.2)), prompt: conversationStore.showsProject ? ComposerPrompt.project : ComposerPrompt.text, axis: .vertical)
                    .focused($isFocusedInput)
                    .accessibilityIdentifier(conversationStore.showsProject ? "project.newchat.field" : "")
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
                    HStack(spacing: 0) {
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
#if os(macOS)
                        if grantsFolders {
                            Button(action: { pickFolders() }) {
                                ComposerIcon(systemImage: "folder.badge.plus", color: Palette.text.opacity(0.7))
                            }
                            .buttonStyle(.plain)
                            .help(Text("Give Claude Access to a Folder…"))
                            .accessibilityLabel(Text("Give Claude Access to a Folder…"))
                        }
#endif
                    }
                }
            },
            mic: {
                RecordingView(speechRecognizer: speechRecognizer, text: $message)
            }
        )
        .overlay {
            if fileDropActive {
                DragAndDrop(cornerRadius: 24)
            }
        }
        .animation(.default, value: fileDropActive)
        .onDrop(of: [.fileURL, .image], isTargeted: $fileDropActive.animation(), perform: { providers in
            Task {
#if os(macOS)
                await drop(providers)
#else
                let items = await AttachmentLoader.load(providers: providers)
                conversationStore.addAttachments(items)
#endif
            }
            return true
        })
        .contentShape(Rectangle())
        .onTapGesture {
            isFocusedInput = true
        }
        .onChange(of: editMessage) { _, newMessage in
            if let newMessage {
                message = newMessage.content
                isFocusedInput = true
            }
        }
    }
}
#endif
