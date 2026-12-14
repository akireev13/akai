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
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    @State var isRecording = false
    @StateObject private var speechRecognizer = SpeechRecognizer()

    @State private var fileDropActive: Bool = false
    @State private var fileSelectingActive: Bool = false
    @FocusState private var isFocusedInput: Bool

    private var canSend: Bool {
        conversationStore.canSendDraft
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

    @MainActor private func caretToEnd() {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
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
        guard canSend, conversationStore.sendDraft() else { return }
        if speechRecognizer.isActive {
            speechRecognizer.cancel()
        }
        withAnimation {
            isRecording = false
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
        let message = conversationStore.composerBinding()
        ComposerView(
            conversationStore: conversationStore,
            accountStore: accountStore,
            canSend: canSend,
            onSend: { sendMessage() },
            onVoice: VoiceMode.enabled ? { withAnimation { AppStore.shared.appState = .voice } } : nil,
            showsMic: !isRecording,
            recording: isRecording,
            field: {
                TextField("", text: message, prompt: conversationStore.showsProject ? ComposerPrompt.project : ComposerPrompt.text, axis: .vertical)
                    .focused($isFocusedInput)
                    .accessibilityIdentifier(conversationStore.showsProject ? "project.newchat.field" : "")
                    .lineLimit(1...12)
                    .appFont(size: Metrics.composerSize)
                    .foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))
                    .textFieldStyle(.plain)
                    .clipped()
#if os(macOS)
                    .onSubmit {
                        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                            message.wrappedValue += "\n"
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
                RecordingView(speechRecognizer: speechRecognizer, text: message)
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
        .onChange(of: conversationStore.editing?.id) { _, editing in
            if editing != nil {
                isFocusedInput = true
            }
        }
        .onChange(of: conversationStore.composerKey) { _, _ in
            if speechRecognizer.isActive {
                speechRecognizer.stop()
            }
#if os(macOS)
            isFocusedInput = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                caretToEnd()
            }
#endif
        }
    }
}
#endif
