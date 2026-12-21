import SwiftUI

struct ProjectChatBlock: Identifiable {
    var group: HubProjectGroup?
    var chats: [Conversation]

    var id: String {
        group?.id ?? ProjectChatLayout.none
    }
}

enum ProjectChatLayout {
    static let none = "none"

    static func ordered(_ groups: [HubProjectGroup], chats: [Conversation]) -> [HubProjectGroup] {
        blocks(groups, chats: chats).grouped.compactMap(\.group)
    }

    static func blocks(_ groups: [HubProjectGroup], chats: [Conversation]) -> (loose: [Conversation], grouped: [ProjectChatBlock]) {
        let sorted = chats.sorted { $0.updatedAt > $1.updatedAt }
        let known = Set(groups.map(\.id))
        let loose = sorted.filter { $0.groupID.map { !known.contains($0) } ?? true }
        let grouped = groups.compactMap { group -> ProjectChatBlock? in
            let members = sorted.filter { $0.groupID == group.id }
            return members.isEmpty ? nil : ProjectChatBlock(group: group, chats: members)
        }
        let order = Dictionary(groups.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return (loose, grouped.sorted { first, second in
            let a = first.chats[0].updatedAt
            let b = second.chats[0].updatedAt
            if a != b {
                return a > b
            }
            return (order[first.id] ?? 0) < (order[second.id] ?? 0)
        })
    }
}

enum ProjectGroupBadge: Equatable {
    case waiting
    case busy(ConversationStore.Activity)
    case unread

    @MainActor
    static func of(_ chats: [Conversation], in store: ConversationStore) -> ProjectGroupBadge? {
        let states = chats.map { store.activity(for: $0) }
        if states.contains(.waiting) {
            return .waiting
        }
        for state in [ConversationStore.Activity.working, .background, .queued] where states.contains(state) {
            return .busy(state)
        }
        return chats.contains(where: \.unread) ? .unread : nil
    }

    var label: Text {
        switch self {
        case .waiting:
            return activityLabel(.waiting)
        case .busy(let state):
            return activityLabel(state)
        case .unread:
            return Text("Unread")
        }
    }
}

struct ProjectChatsSection: View {
    var project: HubProject
    var conversationStore: ConversationStore
    var projectStore = ProjectStore.shared

    @AppStorage private var collapsedList: String
    @State private var chatAction: ChatMenuAction?
    @State private var renaming: HubProjectGroup?
    @State private var deleting: HubProjectGroup?
    @State private var groupName = ""
    @State private var dropTarget: String?

    init(project: HubProject, conversationStore: ConversationStore) {
        self.project = project
        self.conversationStore = conversationStore
        _collapsedList = AppStorage(wrappedValue: "", Self.collapseKey(project.id))
    }

    static func collapseKey(_ projectID: String) -> String {
        "project.collapsed.\(projectID)"
    }

    private var chats: [Conversation] {
        conversationStore.conversations.filter { $0.projectID == project.id }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var collapsed: Set<String> {
        Set(collapsedList.split(separator: ",").map(String.init))
    }

    var body: some View {
        let all = chats
        let layout = ProjectChatLayout.blocks(projectStore.groups(of: project), chats: all)
        Group {
            if projectStore.groupsEnabled && !layout.grouped.isEmpty {
                grouped(loose: layout.loose, blocks: layout.grouped)
            } else {
                flat(all)
            }
        }
        .chatMenuDialogs(conversationStore, action: $chatAction)
        .alert(String(localized: "Rename group"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Group name"), text: $groupName)
                .accessibilityIdentifier("group.name")
            Button("Cancel", role: .cancel) {
                renaming = nil
            }
            Button("Save") {
                if let renaming {
                    projectStore.renameGroup(renaming, in: project, to: groupName)
                }
                renaming = nil
            }
            .disabled(!HubProjectGroup.fits(groupName))
        } message: {
            Text("Up to 40 characters.")
        }
        .confirmationDialog(
            deleting.map { String(localized: "Delete the group \($0.displayName)?") } ?? "",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { group in
            Button("Delete Group", role: .destructive) {
                projectStore.deleteGroup(group, in: project)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its chats stay in the project, under No Group.")
        }
    }

    private func flat(_ all: [Conversation]) -> some View {
        ConnectionsSection(title: Text("Chats"), card: ProjectLook.card) {
            if all.isEmpty {
                ConnectionsRowFrame {
                    ConnectionsGlyph(systemImage: "bubble.left.and.bubble.right")
                    ConnectionsTexts(title: Text("No chats yet"), subtitle: Text("Write below to start the first one. Every chat here works with the project's instructions, skills, files and folders."))
                }
            } else {
                rows(all)
            }
        }
    }

    private func grouped(loose: [Conversation], blocks: [ProjectChatBlock]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Chats")
                .appFont(size: ConnectionsLook.smallSize)
                .foregroundStyle(Palette.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, ConnectionsLook.headerInset)
                .padding(.bottom, 2)

            if !loose.isEmpty {
                block(ProjectChatBlock(group: nil, chats: loose))
            }
            ForEach(blocks) { item in
                block(item)
            }
        }
        .animation(.easeOut(duration: 0.25), value: blocks.map { "\($0.id):\($0.chats.map(\.id))" })
        .animation(.easeOut(duration: 0.25), value: loose.map(\.id))
    }

    private func block(_ item: ProjectChatBlock) -> some View {
        let expanded = !collapsed.contains(item.id)
        return VStack(alignment: .leading, spacing: 0) {
            header(item, expanded: expanded)

            if expanded {
                ConnectionsSection(card: ProjectLook.card) {
                    rows(item.chats)
                }
                .padding(.top, 2)
                .padding(.bottom, 14)
                .transition(.opacity)
            } else {
                ProjectGroupRule()
                    .padding(.bottom, 2)
            }
        }
        .modifier(ProjectGroupDropZone(id: item.id, target: $dropTarget, onDrop: { drop($0, into: item.group) }))
    }

    @ViewBuilder
    private func header(_ item: ProjectChatBlock, expanded: Bool) -> some View {
        let header = ProjectGroupHeader(
            name: item.group.map { Text(verbatim: $0.displayName) } ?? Text("No Group"),
            count: item.chats.count,
            expanded: expanded,
            badge: expanded ? nil : ProjectGroupBadge.of(item.chats, in: conversationStore),
            identifier: item.group == nil ? "project.group.none" : "project.group",
            action: { toggle(item.id) }
        )
        if let group = item.group, !projectStore.isPending(group) {
            header.contextMenu {
                Button(action: {
                    groupName = group.name
                    renaming = group
                }) {
                    Label("Rename", systemImage: "pencil")
                }
                .accessibilityIdentifier("group.rename")
                Button(role: .destructive, action: { deleting = group }) {
                    Label("Delete Group", systemImage: "trash")
                }
                .accessibilityIdentifier("group.delete")
            }
        } else {
            header
        }
    }

    @ViewBuilder
    private func rows(_ list: [Conversation]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, chat in
            if index > 0 {
                ConnectionsSeparator()
            }
            ProjectChatRow(chat: chat, conversationStore: conversationStore, action: $chatAction)
        }
    }

    private func toggle(_ id: String) {
        Haptics.shared.selection()
        var ids = collapsed
        if ids.contains(id) {
            ids.remove(id)
        } else {
            ids.insert(id)
        }
        let valid = Set(projectStore.groups(of: project).map(\.id)).union([ProjectChatLayout.none])
        withAnimation(.easeOut(duration: 0.2)) {
            collapsedList = ids.intersection(valid).sorted().joined(separator: ",")
        }
    }

    private func drop(_ items: [String], into group: HubProjectGroup?) -> Bool {
        let ids = items.compactMap(ProjectChatDrag.chatID)
        let moved = ids.compactMap { id in chats.first { $0.id == id } }.filter { $0.groupID != group?.id }
        guard !moved.isEmpty else { return false }
        for chat in moved {
            projectStore.setGroup(chat, to: group?.id)
        }
        return true
    }
}

struct ProjectChatRow: View {
    var chat: Conversation
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?

    var body: some View {
        let state = conversationStore.activity(for: chat)
        let status: ChatStatus = state == .working ? .working : (state == .background ? .background : (state == .idle && chat.unread ? .ready : .idle))
        return Button(action: {
            Task {
                await conversationStore.selectConversation(chat)
            }
        }) {
            ConnectionsRowFrame {
                if status != .idle {
                    ChatStatusMark(status: status)
                        .scaledFrame(width: Metrics.type(16))
                        .padding(.trailing, 10)
                        .transition(.opacity)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: chat.name)
                        .appFont(size: ConnectionsLook.titleSize, weight: chat.unread ? .semibold : .regular)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    let preview = ChatPreview.plain(chat.preview)
                    if !preview.isEmpty {
                        Text(verbatim: preview)
                            .appFont(size: ConnectionsLook.smallSize)
                            .foregroundStyle(Palette.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Group {
                    switch state {
                    case .waiting:
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(Palette.warning)
                            .help(Text("Waiting for your answer"))
                    case .queued:
                        Image(systemName: "clock")
                            .foregroundStyle(Palette.secondaryText)
                            .help(Text("Queued"))
                    case .idle, .working, .background:
                        Text(verbatim: RecencyStamp.text(chat.updatedAt))
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondaryText)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .appFont(size: ConnectionsLook.smallSize)
                .padding(.leading, ConnectionsLook.trailingGap)
            }
            .animation(.easeOut(duration: 0.2), value: status)
            .background(ProjectLook.card)
        }
        .buttonStyle(.plain)
        .modifier(ProjectChatPreviewShape())
        .contextMenu {
            ChatMenuItems(conversationStore: conversationStore, action: $action, conversation: chat)
        }
        .modifier(ProjectChatDragSource(chatID: chat.id))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: chat.name))
        .accessibilityValue(state == .idle ? (chat.unread ? Text("Unread") : Text(verbatim: "")) : activityLabel(state))
        .accessibilityIdentifier("project.chat")
    }
}

struct ProjectGroupHeader: View {
    var name: Text
    var count: Int
    var expanded: Bool
    var badge: ProjectGroupBadge?
    var identifier: String
    var action: () -> Void

    private var value: Text {
        var text = (expanded ? Text("Expanded") : Text("Collapsed")) + Text(verbatim: ", ") + Text("\(count) chats")
        if let badge {
            text = text + Text(verbatim: ", ") + badge.label
        }
        return text
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.down")
                    .appFont(size: Metrics.type(13), weight: .semibold)
                    .foregroundStyle(Palette.secondaryText)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .scaledFrame(width: Metrics.type(16))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    name
                        .appFont(size: Metrics.type(17), weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(verbatim: "\(count)")
                        .appFont(size: Metrics.type(17))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize()
                }
                if let badge {
                    ProjectGroupBadgeMark(badge: badge)
                        .padding(.leading, 2)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ConnectionsLook.headerInset)
            .padding(.vertical, 8)
            .scaledFrame(minHeight: Metrics.type(40))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.2), value: badge)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityHint(expanded ? Text("Hide chats") : Text("Show chats"))
        .accessibilityIdentifier(identifier)
    }
}

struct ProjectGroupBadgeMark: View {
    var badge: ProjectGroupBadge

    var body: some View {
        switch badge {
        case .waiting:
            Image(systemName: "hand.raised.fill")
                .appFont(size: Metrics.type(14))
                .foregroundStyle(Palette.warning)
                .help(Text("Waiting for your answer"))
                .accessibilityHidden(true)
        case .busy(.queued):
            Image(systemName: "clock")
                .appFont(size: Metrics.type(14))
                .foregroundStyle(Palette.secondaryText)
                .help(Text("Queued"))
                .accessibilityHidden(true)
        case .busy(let state):
            ChatStatusMark(status: state == .background ? .background : .working)
        case .unread:
            ChatStatusMark(status: .ready)
        }
    }
}

struct ProjectGroupRule: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(ConnectionsLook.separator)
            .frame(height: 1 / max(displayScale, 1))
            .padding(.leading, ConnectionsLook.headerInset)
            .accessibilityHidden(true)
    }
}

enum ProjectChatDrag {
    static let prefix = "akai-chat:"

    static func payload(_ chatID: String) -> String {
        prefix + chatID
    }

    static func chatID(_ payload: String) -> String? {
        guard payload.hasPrefix(prefix) else { return nil }
        let id = String(payload.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }
}

struct ProjectChatPreviewShape: ViewModifier {
    func body(content: Content) -> some View {
#if os(iOS)
        content.contentShape(.contextMenuPreview, ConnectionsLook.shape)
#else
        content
#endif
    }
}

struct ProjectChatDragSource: ViewModifier {
    var chatID: String

    func body(content: Content) -> some View {
#if os(macOS)
        content.draggable(ProjectChatDrag.payload(chatID))
#else
        content
#endif
    }
}

struct ProjectGroupDropZone: ViewModifier {
    var id: String
    @Binding var target: String?
    var onDrop: ([String]) -> Bool

    func body(content: Content) -> some View {
#if os(macOS)
        content
            .background {
                RoundedRectangle(cornerRadius: ConnectionsLook.radius + 4, style: .continuous)
                    .fill(Palette.selection)
                    .padding(-4)
                    .opacity(target == id ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: target == id)
            }
            .dropDestination(for: String.self) { items, _ in
                target = nil
                return onDrop(items)
            } isTargeted: { inside in
                if inside {
                    target = id
                } else if target == id {
                    target = nil
                }
            }
#else
        content
#endif
    }
}
