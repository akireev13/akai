import SwiftUI

enum ChatMenuAction: Equatable {
    case rename
    case move
    case delete
}

struct ChatMenuItems: View {
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?

    var body: some View {
        if let conversation = conversationStore.selectedConversation {
            Button(action: { conversationStore.togglePin(conversation) }) {
                if conversation.pinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button(action: { action = .rename }) {
                Label("Rename", systemImage: "pencil")
            }
            if ProjectStore.shared.enabled {
                Button(action: { action = .move }) {
                    Label("Move to Project", systemImage: "folder")
                }
                .accessibilityIdentifier("chat.move")
            }
            Divider()
        }
        Button(action: { conversationStore.copyChat(false) }) {
            Label("Copy Chat", systemImage: "doc.on.doc")
        }
        Button(action: { conversationStore.copyChat(true) }) {
            Label("Copy Chat as JSON", systemImage: "curlybraces")
        }
        if conversationStore.selectedConversation != nil {
            Divider()
            Button(role: .destructive, action: { action = .delete }) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

struct ChatMenuDialogs: ViewModifier {
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?
    @State private var title = ""
    @State private var target: Conversation?
    @State private var moving: Conversation?

    private func binding(_ kind: ChatMenuAction) -> Binding<Bool> {
        Binding(get: { action == kind }, set: { if !$0 { action = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert(String(localized: "Rename chat"), isPresented: binding(.rename)) {
                TextField(String(localized: "Title"), text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if let target {
                        conversationStore.rename(target, to: title)
                    }
                }
            }
            .sheet(item: $moving) { conversation in
                MoveToProjectView(conversation: conversation)
            }
            .confirmationDialog(String(localized: "Delete this chat?"), isPresented: binding(.delete), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let target {
                        Task {
                            await conversationStore.delete(target)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It will be deleted on all your devices.")
            }
            .onChange(of: action) { _, action in
                guard action != nil else { return }
                target = conversationStore.selectedConversation
                title = target?.name ?? ""
                if action == .move {
                    moving = target
                    self.action = nil
                }
            }
    }
}

extension View {
    func chatMenuDialogs(_ conversationStore: ConversationStore, action: Binding<ChatMenuAction?>) -> some View {
        modifier(ChatMenuDialogs(conversationStore: conversationStore, action: action))
    }
}
