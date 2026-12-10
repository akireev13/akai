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
    var projectStore = ProjectStore.shared

    @State private var editMessage: ChatMessage?

    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showFileImporter = false
    @State private var fileDropActive = false
    @State private var bottomInset: CGFloat = 0
    @State private var chatAction: ChatMenuAction?

    private var conversationState: ConversationState {
        conversationStore.conversationState
    }

    var header: some View {
        HStack(spacing: 8) {
            Button(action: onMenuTap) {
                ToolbarGlyph(systemImage: "sidebar.left")
            }
            .buttonStyle(.plain)
            .chromeSurface(Circle())
            .accessibilityLabel(Text("Chats"))

            if !conversationStore.showsProject, let project = projectStore.project(conversationStore.currentProjectID), projectStore.enabled {
                ProjectBreadcrumb(project: project) {
                    conversationStore.openProject(project.id)
                }
                .transition(.opacity)
            }

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                Button(action: onNewConversationTap) {
                    ToolbarGlyph(systemImage: "square.and.pencil")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("New chat"))

                if !conversationStore.showsProject {
                    Menu {
                        ChatMenuItems(conversationStore: conversationStore, action: $chatAction)
                    } label: {
                        ToolbarGlyph(systemImage: "ellipsis")
                    }
                    .accessibilityLabel(Text("More"))
                }
            }
            .padding(.horizontal, 4)
            .chromeSurface(Capsule())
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
            ComposerIcon(systemImage: "plus", color: Palette.text.opacity(0.7))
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
        ChatComposer(
            conversationStore: conversationStore,
            accountStore: accountStore,
            editMessage: $editMessage,
            onVoice: voiceAction,
            attachMenu: attachMenu
        )
    }

    var body: some View {
        ZStack {
            if conversationStore.showsProject {
                ProjectScreen(conversationStore: conversationStore, accountStore: accountStore)
            } else if conversationStore.selectedConversation != nil || !conversationStore.messages.isEmpty {
                MessageListView(
                    chatKey: conversationStore.currentKey,
                    savedMark: conversationStore.scrollMark(for: conversationStore.currentKey),
                    onLeave: conversationStore.remember,
                    messages: conversationStore.messages,
                    conversationState: conversationState,
                    queued: conversationStore.queuedMessageIDs,
                    joining: conversationStore.joiningMessageIDs,
                    editMessage: $editMessage,
                    onAnswer: conversationStore.answer,
                    onRegenerate: conversationStore.regenerate
                )
                .equatable()
                .id(conversationStore.listKey)
                if conversationStore.isLoadingMessages && conversationStore.messages.isEmpty {
                    ProgressView()
                }
            } else {
                StartScreen(name: accountStore.displayName, conversationStore: conversationStore)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .fitsWidth()
                .background {
                    ChromeFade(edge: .top)
                        .padding(.bottom, -30)
                        .ignoresSafeArea(edges: .top)
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                ConversationStatusView(state: conversationState)
                    .padding(.horizontal)

                if !conversationStore.background.isEmpty {
                    BackgroundWorkLine(tasks: conversationStore.background, onStop: conversationStore.stopBackground)
                        .padding(.horizontal, 16)
                        .transition(.opacity)
                }

                if !appStore.isReachable {
                    UnreachableAPIView()
                        .padding(.bottom, -4)
                } else if let banner = accountStore.banner {
                    ClaudeBannerView(banner: banner)
                        .padding(.bottom, -4)
                }

                composer
                    .padding(.horizontal, 16)
            }
            .animation(.easeOut(duration: 0.2), value: conversationStore.background)
            .fitsWidth()
            .padding(.bottom, max(0, 8 - bottomInset))
            .background {
                ChromeFade(edge: .bottom)
                    .padding(.top, -16)
                    .ignoresSafeArea(edges: .bottom)
            }
            .padding(.top, 32)
        }
        .background(Palette.background.ignoresSafeArea())
        .thinkingGlow(conversationState == .loading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom
        } action: { inset in
            bottomInset = inset
        }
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
        .fileViewerHost(resetOn: conversationStore.selectedConversation?.id)
        .chatMenuDialogs(conversationStore, action: $chatAction)
    }
}

private struct ChatComposer<AttachMenu: View>: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    @Binding var editMessage: ChatMessage?
    var onVoice: (() -> Void)?
    var attachMenu: AttachMenu

    @State private var message = ""
    @State private var isRecording = false
    @FocusState private var isFocusedInput: Bool
    @StateObject private var speechRecognizer = SpeechRecognizer()

    private var canSend: Bool {
        !conversationStore.draftIsUploading &&
        (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || conversationStore.draft.contains(where: { $0.file != nil }))
    }

    private func onMessageSubmit() {
        Haptics.shared.mediumTap()
        guard conversationStore.send(text: message, editing: editMessage) else { return }
        if speechRecognizer.isActive {
            speechRecognizer.cancel()
        }
        withAnimation {
            isFocusedInput = false
            editMessage = nil
            message = ""
        }
    }

    var body: some View {
        ComposerView(
            conversationStore: conversationStore,
            accountStore: accountStore,
            canSend: canSend,
            onSend: onMessageSubmit,
            onVoice: onVoice,
            showsMic: !isRecording,
            recording: isRecording,
            field: {
                TextField("", text: $message, prompt: conversationStore.showsProject ? ComposerPrompt.project : ComposerPrompt.text, axis: .vertical)
                    .focused($isFocusedInput)
                    .accessibilityIdentifier(conversationStore.showsProject ? "project.newchat.field" : "")
                    .lineLimit(message.isEmpty ? 1...1 : 1...8)
                    .appFont(size: Metrics.composerSize)
                    .foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))
                    .tint(Palette.accent)
            },
            attach: {
                DictationLeading(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) {
                    attachMenu
                }
            },
            mic: {
                RecordingView(speechRecognizer: speechRecognizer, text: $message)
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            isFocusedInput = true
        }
        .onChange(of: editMessage, initial: false) { _, newMessage in
            if let newMessage = newMessage {
                message = newMessage.content
                isFocusedInput = true
            }
        }
    }
}
#endif
