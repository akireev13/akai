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
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .scaledFrame(width: 22)
                    .foregroundColor(Color(.label))
            }

            Spacer()

            ModelSelectorView(accountStore: accountStore)

            Spacer()

            Button(action: onNewConversationTap) {
                Image(systemName: "square.and.pencil")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .scaledFrame(width: 22)
                    .foregroundColor(Color(.label))
            }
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
            Image(systemName: "plus")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.foreground)
                .scaledFrame(height: 19)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
    }

    var inputFields: some View {
        HStack(spacing: 10) {
            attachMenu

            HStack {
                TextField("Message", text: $message, axis: .vertical)
                    .focused($isFocusedInput)
                    .scaledFrame(minHeight: 40)
                    .appFont(size: 14)

                RecordingView(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) { transcription in
                    self.message = transcription
                }
            }
            .onChange(of: isFocusedInput, { oldValue, newValue in
                withAnimation {
                    isFocusedInput = newValue
                }
            })
            .padding(.horizontal)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(
                        isRecording ? Color(.systemBlue) : Color(.systemGray2),
                        style: StrokeStyle(lineWidth: isRecording ? 2 : 0.5)
                    )
            )

            switch conversationState {
            case .loading:
                SimpleFloatingButton(systemImage: "square.fill", onClick: conversationStore.stopGenerate)
                    .scaledFrame(width: 12)
            default:
                if VoiceMode.enabled && message.isEmpty && conversationStore.draft.isEmpty {
                    SimpleFloatingButton(systemImage: "waveform.circle.fill", onClick: {
                        withAnimation {
                            appStore.appState = .voice
                        }
                    })
                    .scaledFrame(width: 22)
                } else if conversationStore.draftIsUploading {
                    ProgressView()
                        .controlSize(.small)
                        .scaledFrame(width: 18)
                } else {
                    SimpleFloatingButton(systemImage: "paperplane.fill", onClick: onMessageSubmit)
                        .scaledFrame(width: 18)
                        .opacity(canSend ? 1 : 0.4)
                        .disabled(!canSend)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            isFocusedInput = true
        }
    }

    var body: some View {
        VStack {
            header
                .padding(.horizontal)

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
                EmptyConversaitonView(sendPrompt: { selectedMessage in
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

            if !conversationStore.draft.isEmpty {
                AttachmentTrayView(items: conversationStore.draft, onRemove: conversationStore.removeAttachment)
                    .padding(.horizontal)
            }

            inputFields
                .padding(.horizontal)
        }
        .padding(.bottom, Self.bottomPadding)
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
        ProcessInfo.processInfo.isiOSAppOnMac || UIDevice.current.userInterfaceIdiom == .pad ? 16 : 5
    }
}
#endif
