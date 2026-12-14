import SwiftUI

enum ChatMenuAction: Equatable {
    case rename(Conversation)
    case move(Conversation)
    case delete(Conversation)
    case newGroup(Conversation)

    var conversation: Conversation {
        switch self {
        case .rename(let conversation), .move(let conversation), .delete(let conversation), .newGroup(let conversation):
            return conversation
        }
    }
}

struct ChatMenuItems: View {
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?
    var conversation: Conversation?

    init(conversationStore: ConversationStore, action: Binding<ChatMenuAction?>, conversation: Conversation? = nil) {
        self.conversationStore = conversationStore
        self._action = action
        self.conversation = conversation
    }

    private var target: Conversation? {
        guard let conversation else { return conversationStore.selectedConversation }
        return conversationStore.conversation(conversation.id) ?? conversation
    }

    var body: some View {
        if let target {
            Button(action: { conversationStore.togglePin(target) }) {
                if target.pinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button(action: { action = .rename(target) }) {
                Label("Rename", systemImage: "pencil")
            }
            if ProjectStore.shared.enabled {
                Button(action: { action = .move(target) }) {
                    Label("Move to Project", systemImage: "folder")
                }
                .accessibilityIdentifier("chat.move")
            }
            ChatGroupMenu(conversationStore: conversationStore, conversation: target, action: $action)
            Divider()
        }
        if conversation == nil {
            Button(action: { conversationStore.copyChat(false) }) {
                Label("Copy Chat", systemImage: "doc.on.doc")
            }
            Button(action: { conversationStore.copyChat(true) }) {
                Label("Copy Chat as JSON", systemImage: "curlybraces")
            }
            if target != nil {
                Divider()
            }
        }
        if let target {
            Button(role: .destructive, action: { action = .delete(target) }) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

struct ChatGroupMenu: View {
    var conversationStore: ConversationStore
    var conversation: Conversation
    @Binding var action: ChatMenuAction?
    var projectStore = ProjectStore.shared

    var body: some View {
        if projectStore.groupsEnabled, let projectID = conversation.projectID, let project = projectStore.project(projectID) {
            let chats = conversationStore.conversations.filter { $0.projectID == projectID }
            let groups = ProjectChatLayout.ordered(projectStore.groups(of: project), chats: chats).filter { !projectStore.isPending($0) }
            let current = groups.contains(where: { $0.id == conversation.groupID }) ? conversation.groupID : nil
            Menu {
                ForEach(groups) { group in
                    Toggle(isOn: Binding(get: { current == group.id }, set: { if $0 { projectStore.setGroup(conversation, to: group.id) } })) {
                        Text(verbatim: group.displayName)
                    }
                    .accessibilityIdentifier("chat.group.item")
                }
                if !groups.isEmpty {
                    Divider()
                }
                Toggle(isOn: Binding(get: { current == nil }, set: { if $0 { projectStore.setGroup(conversation, to: nil) } })) {
                    Text("No Group")
                }
                .accessibilityIdentifier("chat.group.none")
                Button(action: { action = .newGroup(conversation) }) {
                    Text("New Group…")
                }
                .accessibilityIdentifier("chat.group.new")
            } label: {
                Label("Group", systemImage: "rectangle.stack")
            }
            .accessibilityIdentifier("chat.group")
        }
    }
}

struct ChatMenuDialogs: ViewModifier {
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?
    var projectStore = ProjectStore.shared
    @State private var title = ""
    @State private var groupName = ""
    @State private var target: Conversation?
    @State private var moving: Conversation?
    @State private var renaming = false
    @State private var deleting = false
    @State private var naming = false

    private var showsFailure: Bool {
        projectStore.groupFailure != nil && !conversationStore.showsProject
    }

    func body(content: Content) -> some View {
        content
            .alert(String(localized: "Rename chat"), isPresented: $renaming) {
                TextField(String(localized: "Title"), text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if let target {
                        conversationStore.rename(target, to: title)
                    }
                }
            }
            .alert(String(localized: "New group"), isPresented: $naming) {
                TextField(String(localized: "Group name"), text: $groupName)
                    .accessibilityIdentifier("group.name")
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    if let target {
                        projectStore.createGroup(named: groupName, for: target)
                    }
                }
                .disabled(!HubProjectGroup.fits(groupName))
            } message: {
                Text("The chat goes into this group. Up to 40 characters.")
            }
            .sheet(item: $moving) { conversation in
                MoveToProjectView(conversation: conversation)
            }
            .confirmationDialog(String(localized: "Delete this chat?"), isPresented: $deleting, titleVisibility: .visible) {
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
            .alert(String(localized: "Couldn't change the group"), isPresented: Binding(get: { showsFailure }, set: { if !$0 { projectStore.clearGroupFailure() } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: projectStore.groupFailure?.failure.message ?? "")
            }
            .onChange(of: action) { _, action in
                guard let action else { return }
                let conversation = conversationStore.conversation(action.conversation.id) ?? action.conversation
                target = conversation
                self.action = nil
                switch action {
                case .rename:
                    title = conversation.name
                    renaming = true
                case .move:
                    moving = conversation
                case .delete:
                    deleting = true
                case .newGroup:
                    groupName = ""
                    naming = true
                }
            }
    }
}

extension View {
    func chatMenuDialogs(_ conversationStore: ConversationStore, action: Binding<ChatMenuAction?>) -> some View {
        modifier(ChatMenuDialogs(conversationStore: conversationStore, action: action))
    }
}
