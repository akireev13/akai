//
//  ChatView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(iOS)
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ChatView: View {
    var accountStore: AccountStore
    var conversationStore: ConversationStore
    var appStore: AppStore
    var onMenuTap: () -> ()
    var onNewConversationTap: () -> ()

    @State private var message = ""
    @State private var isRecording = false
    @State private var editMessage: ChatMessage?
    @FocusState private var isFocusedInput: Bool
    @StateObject var speechRecognizer = SpeechRecognizer()

    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showFileImporter = false
    @State private var fileDropActive = false

    private var conversationState: ConversationState {
        conversationStore.conversationState
    }

    private var canSend: Bool {
        !conversationStore.draftIsUploading &&
        (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversationStore.draft.contains(where: { $0.file != nil }))
    }

    private func onMessageSubmit() {
        Haptics.shared.mediumTap()
        guard conversationStore.send(text: message, editing: editMessage) else { return }
        withAnimation {
            isFocusedInput = false
            editMessage = nil
            message = ""
        }
    }

    var header: some View {
        HStack(alignment: .center) {
            Button(action: onMenuTap) {
                Image(systemName: "line.3.horizontal")
                    .appFont(size: 17, weight: .medium)
                    .scaledFrame(width: 44, height: 44)
            }
            .buttonStyle(CircleIconButtonStyle(fill: Palette.surface))
            .floatingBar(Circle())
            .accessibilityLabel(Text("Chats"))

            Spacer()

            HStack(spacing: 0) {
                Button(action: onNewConversationTap) {
                    Image(systemName: "plus.bubble.fill")
                        .appFont(size: 17)
                        .foregroundStyle(Palette.text)
                        .scaledFrame(width: 46, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("New chat"))

                Menu {
                    Button(action: { conversationStore.copyChat(false) }) {
                        Label("Copy Chat", systemImage: "doc.on.doc")
                    }
                    Button(action: { conversationStore.copyChat(true) }) {
                        Label("Copy Chat as JSON", systemImage: "curlybraces")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .appFont(size: 17, weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .scaledFrame(width: 46, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("More"))
            }
            .padding(.horizontal, 2)
            .floatingBar(Capsule())
        }
    }

    var attachMenu: some View {
        Menu {
            Button(action: { showPhotoPicker = true }) {
                Label("Photo Library", systemImage: "photo.on.rectangle")
            }
            Button(action: { showCamera = true }) {
                Label("Take Photo", systemImage: "camera")
            }
            .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            Button(action: { showFileImporter = true }) {
                Label("Files", systemImage: "folder")
            }
            if AttachmentLoader.pasteboardHasAttachments {
                Button(action: { conversationStore.addAttachments(AttachmentLoader.pasteboardItems()) }) {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
            }
        } label: {
            ComposerIcon(systemImage: "plus")
        }
        .accessibilityLabel(Text("Attach"))
    }

    private var voiceAction: (() -> Void)? {
        guard VoiceMode.enabled else { return nil }
        return {
            withAnimation {
                appStore.appState = .voice
            }
        }
    }

    var composer: some View {
        ComposerView(
            conversationStore: conversationStore,
            accountStore: accountStore,
            canSend: canSend,
            onSend: onMessageSubmit,
            onVoice: voiceAction,
            field: {
                TextField(conversationStore.messages.isEmpty ? String(localized: "Chat with AK.AI") : String(localized: "Reply to AK.AI…"), text: $message, axis: .vertical)
                    .focused($isFocusedInput)
                    .lineLimit(1...8)
                    .appFont(size: Metrics.composerSize)
                    .foregroundStyle(Palette.text)
                    .tint(Palette.accent)
            },
            attach: { attachMenu },
            mic: {
                RecordingView(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) { transcription in
                    self.message = transcription
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            isFocusedInput = true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 4)

            if conversationStore.selectedConversation != nil || !conversationStore.messages.isEmpty {
                ZStack {
                    MessageListView(
                        messages: conversationStore.messages,
                        conversationState: conversationState,
                        editMessage: $editMessage,
                        onAnswer: conversationStore.answer,
                        onRegenerate: conversationStore.regenerate
                    )
                    if conversationStore.isLoadingMessages && conversationStore.messages.isEmpty {
                        ProgressView()
                    }
                }
            } else {
                EmptyConversaitonView(name: accountStore.displayName, sendPrompt: { selectedMessage in
                    _ = conversationStore.send(text: selectedMessage)
                })
            }

            ConversationStatusView(state: conversationState)
                .padding(.horizontal)

            if !appStore.isReachable {
                UnreachableAPIView()
            } else if let banner = accountStore.banner {
                ClaudeBannerView(banner: banner)
            }

            composer
                .padding(.horizontal, 12)
                .padding(.top, 6)
        }
        .padding(.bottom, Self.bottomPadding)
        .background(Palette.background.ignoresSafeArea())
        .overlay {
            if fileDropActive {
                DragAndDrop(cornerRadius: 10)
            }
        }
        .onDrop(of: [.fileURL, .image, .item], isTargeted: $fileDropActive.animation()) { providers in
            Task {
                let items = await AttachmentLoader.load(providers: providers)
                conversationStore.addAttachments(items)
            }
            return true
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            Task {
                for item in items {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                    let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) })
                    let mime = type?.preferredMIMEType ?? "image/jpeg"
                    conversationStore.addAttachment(data: data, name: FileTypes.photoName(mime: mime), mime: mime)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let data = image.jpegData(compressionQuality: 0.85) {
                    conversationStore.addAttachment(data: data, name: FileTypes.photoName(), mime: "image/jpeg")
                }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for url in urls {
                    conversationStore.addAttachment(fileURL: url)
                }
            }
        }
        .onChange(of: editMessage, initial: false) { _, newMessage in
            if let newMessage = newMessage {
                message = newMessage.content
                isFocusedInput = true
            }
        }
    }

    private static var bottomPadding: CGFloat {
        ProcessInfo.processInfo.isiOSAppOnMac || UIDevice.current.userInterfaceIdiom == .pad ? 16 : 4
    }
}
#endif
