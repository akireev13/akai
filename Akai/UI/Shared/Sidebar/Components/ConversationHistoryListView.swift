//
//  ConversationHistoryList.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct ConversationGroup: Hashable {
    let date: Date
    let pinned: Bool
    var conversations: [Conversation]

    static func == (lhs: ConversationGroup, rhs: ConversationGroup) -> Bool {
        lhs.date == rhs.date && lhs.pinned == rhs.pinned
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(date)
        hasher.combine(pinned)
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

    @State private var renaming: Conversation?
    @State private var newTitle = ""
    @State private var deleting: Conversation?

    func groupConversationsByDay(conversations: [Conversation]) -> [ConversationGroup] {
        let pinned = conversations.filter(\.pinned)
        let rest = conversations.filter { !$0.pinned }
        let groupedDictionary = Dictionary(grouping: rest) { conversation -> Date in
            Calendar.current.startOfDay(for: conversation.updatedAt)
        }
        var groups = groupedDictionary.map { key, value in
            ConversationGroup(date: key, pinned: false, conversations: value.sorted { $0.updatedAt > $1.updatedAt })
        }.sorted(by: { $0.date > $1.date })
        if !pinned.isEmpty {
            groups.insert(ConversationGroup(date: .distantFuture, pinned: true, conversations: pinned.sorted { $0.updatedAt > $1.updatedAt }), at: 0)
        }
        return groups
    }

    var conversationGroups: [ConversationGroup] {
        groupConversationsByDay(conversations: conversations)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if conversations.isEmpty {
                Text(isSearching ? String(localized: "Nothing found") : String(localized: "No chats yet"))
                    .appFont(size: 14)
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
            }

            ForEach(conversationGroups, id: \.self) { conversationGroup in
                Group {
                    if conversationGroup.pinned {
                        Label("Pinned", systemImage: "pin.fill")
                    } else {
                        Text(conversationGroup.date.daysAgoString())
                    }
                }
                .appFont(size: 12, weight: .medium)
                .foregroundStyle(Palette.secondaryText)
                .padding(.horizontal, 8)
                .padding(.top, 14)
                .padding(.bottom, 4)

                ForEach(conversationGroup.conversations, id: \.id) { dailyConversation in
                    let selected = selectedConversation?.id == dailyConversation.id
                    Button(action: { onTap(dailyConversation) }) {
                        HStack(spacing: 8) {
                            Text(dailyConversation.name)
                                .lineLimit(1)
                                .appFont(size: 15)
                                .foregroundStyle(Palette.text)

                            Spacer(minLength: 4)

                            Circle()
                                .fill(Palette.accent)
                                .frame(width: 7, height: 7)
                                .showIf(dailyConversation.unread && !selected)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Palette.selection)
                            }
                        }
                        .contentShape(Rectangle())
                        .animation(.easeOut(duration: 0.15), value: selectedConversation?.id)
                    }
                    .buttonStyle(.plain)
                    .contextMenu(menuItems: {
                        Button(action: {
                            newTitle = dailyConversation.name
                            renaming = dailyConversation
                        }) {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(action: { onTogglePin(dailyConversation) }) {
                            if dailyConversation.pinned {
                                Label("Unpin", systemImage: "pin.slash")
                            } else {
                                Label("Pin", systemImage: "pin")
                            }
                        }
                        Button(role: .destructive, action: { deleting = dailyConversation }) {
                            Label("Delete", systemImage: "trash")
                        }
                    })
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
}
