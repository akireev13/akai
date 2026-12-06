//
//  ConversationHistoryList.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

enum RecencyStamp {
    static func text(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday")
        }
        if days(from: date, to: now) < 7 {
            return date.formatted(.dateTime.weekday(.wide).locale(AppLanguage.locale)).capitalizedFirst
        }
        return date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
    }

    static func days(from date: Date, to now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

struct ConversationHistoryList: View {
    var selectedConversation: Conversation?
    var conversations: [Conversation]
    var isSearching: Bool = false
    var onTap: (_ conversation: Conversation) -> ()
    var onDelete: (_ conversation: Conversation) -> ()
    var onRename: (_ conversation: Conversation, _ title: String) -> ()
    var onTogglePin: (_ conversation: Conversation) -> ()
    var activity: (_ conversation: Conversation) -> ConversationStore.Activity = { _ in .idle }

    @State private var renaming: Conversation?
    @State private var newTitle = ""
    @State private var deleting: Conversation?

    @AppStorage("sidebar.showPinned") private var showPinned = true
    @AppStorage("sidebar.showRecent") private var showRecent = true

    private var pinned: [Conversation] {
        conversations.filter(\.pinned).sorted { $0.updatedAt > $1.updatedAt }
    }

    private var recent: [Conversation] {
        conversations.filter { !$0.pinned }.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if conversations.isEmpty {
                Text(isSearching ? String(localized: "Nothing found") : String(localized: "No chats yet"))
                    .appFont(size: Metrics.type(15))
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
            }

            if !pinned.isEmpty {
                SidebarSectionHeader(title: String(localized: "Pinned"), first: true, expanded: $showPinned)
                if showPinned || isSearching {
                    ForEach(pinned, id: \.id) { conversation in
                        row(conversation)
                    }
                }
            }

            if !recent.isEmpty {
                SidebarSectionHeader(title: String(localized: "Recent"), first: pinned.isEmpty, expanded: $showRecent)
                if showRecent || isSearching {
                    ForEach(recent, id: \.id) { conversation in
                        row(conversation)
                    }
                }
            }
        }
        .alert(String(localized: "Rename chat"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Title"), text: $newTitle)
            Button("Cancel", role: .cancel) {
                renaming = nil
            }
            Button("Save") {
                if let renaming {
                    onRename(renaming, newTitle)
                }
                renaming = nil
            }
        }
        .confirmationDialog(String(localized: "Delete this chat?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting {
                    onDelete(deleting)
                }
                deleting = nil
            }
            Button("Cancel", role: .cancel) {
                deleting = nil
            }
        } message: {
            Text("It will be deleted on all your devices.")
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        let selected = selectedConversation?.id == conversation.id
        let unread = conversation.unread && !selected
        let state = activity(conversation)
        return Button(action: { onTap(conversation) }) {
            HStack(spacing: 8) {
                if unread {
                    Circle()
                        .fill(Palette.text)
                        .frame(width: 8, height: 8)
                }
                Text(conversation.name)
                    .lineLimit(1)
                    .appFont(size: Metrics.type(17), weight: unread ? .semibold : .regular)
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                switch state {
                case .waiting:
                    Image(systemName: "hand.raised.fill")
                        .appFont(size: Metrics.type(16))
                        .foregroundStyle(Palette.warning)
                        .scaledFrame(width: Metrics.type(16), height: Metrics.type(16))
                        .help(Text("Waiting for your answer"))
                        .transition(.opacity)
                case .working:
                    ProgressView()
                        .controlSize(.small)
                        .scaledFrame(width: Metrics.type(16), height: Metrics.type(16))
                        .help(Text("Claude is working"))
                        .transition(.opacity)
                case .background:
                    Image(systemName: "terminal")
                        .appFont(size: Metrics.type(15))
                        .foregroundStyle(Palette.secondaryText)
                        .scaledFrame(width: Metrics.type(16), height: Metrics.type(16))
                        .help(Text("Running in the background"))
                        .transition(.opacity)
                case .queued:
                    Image(systemName: "clock")
                        .appFont(size: Metrics.type(15))
                        .foregroundStyle(Palette.secondaryText)
                        .scaledFrame(width: Metrics.type(16), height: Metrics.type(16))
                        .help(Text("Queued"))
                        .transition(.opacity)
                case .idle:
                    Text(verbatim: RecencyStamp.text(conversation.updatedAt))
                        .appFont(size: Metrics.type(15))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .animation(.easeOut(duration: 0.2), value: state)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .scaledFrame(minHeight: Metrics.control)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.selection)
                }
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: selectedConversation?.id)
        }
        .buttonStyle(SidebarRowStyle())
        .accessibilityIdentifier("chat-row-\(conversation.id)")
        .accessibilityValue(state == .idle && unread ? Text("Unread") : activityLabel(state))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .contextMenu(menuItems: {
            Button(action: {
                newTitle = conversation.name
                renaming = conversation
            }) {
                Label("Rename", systemImage: "pencil")
            }
            Button(action: { onTogglePin(conversation) }) {
                if conversation.pinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            Button(role: .destructive, action: { deleting = conversation }) {
                Label("Delete", systemImage: "trash")
            }
        })
        .id("\(conversation.id)|\(conversation.pinned)|\(conversation.name)")
    }
}

private func activityLabel(_ state: ConversationStore.Activity) -> Text {
    switch state {
    case .working:
        return Text("Claude is working")
    case .queued:
        return Text("Queued")
    case .waiting:
        return Text("Waiting for your answer")
    case .background:
        return Text("Running in the background")
    case .idle:
        return Text(verbatim: "")
    }
}

struct SidebarSectionHeader: View {
    var title: String
    var first: Bool
    @Binding var expanded: Bool

    var body: some View {
        Button(action: {
            Haptics.shared.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                expanded.toggle()
            }
        }) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.down")
                    .appFont(size: Metrics.type(15), weight: .semibold)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .scaledFrame(width: Metrics.type(20))
                Text(verbatim: title)
                    .appFont(size: Metrics.type(15), weight: .semibold)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Palette.sectionHeader)
            .padding(.horizontal, 16)
            .padding(.top, first ? 16 : 20)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
    }
}

private struct SidebarRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.pressed)
                }
            }
    }
}
