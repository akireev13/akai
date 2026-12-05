//
//  ConversationHistoryList.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct ConversationSection: Identifiable {
    let id: String
    let title: String
    let pinned: Bool
    var conversations: [Conversation]
}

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
            return date.formatted(.dateTime.weekday(.wide)).capitalizedFirst
        }
        return date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
    }

    static func days(from date: Date, to now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }

    static func section(_ date: Date, now: Date = .now) -> (id: String, title: String) {
        let calendar = Calendar.current
        let days = days(from: date, to: now)
        switch days {
        case ..<1:
            return ("today", String(localized: "Today"))
        case 1:
            return ("yesterday", String(localized: "Yesterday"))
        case 2..<7:
            return ("7", String(localized: "Previous 7 Days"))
        case 7..<30:
            return ("30", String(localized: "Previous 30 Days"))
        default:
            let parts = calendar.dateComponents([.year, .month], from: date)
            let sameYear = parts.year == calendar.component(.year, from: now)
            let title = sameYear ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.month(.wide).year())
            return ("m\(parts.year ?? 0)-\(parts.month ?? 0)", title.capitalizedFirst)
        }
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

    @State private var renaming: Conversation?
    @State private var newTitle = ""
    @State private var deleting: Conversation?

    private var sections: [ConversationSection] {
        var result: [ConversationSection] = []
        let pinned = conversations.filter(\.pinned).sorted { $0.updatedAt > $1.updatedAt }
        if !pinned.isEmpty {
            result.append(ConversationSection(id: "pinned", title: String(localized: "Pinned"), pinned: true, conversations: pinned))
        }
        for conversation in conversations.filter({ !$0.pinned }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let section = RecencyStamp.section(conversation.updatedAt)
            if let index = result.firstIndex(where: { $0.id == section.id }) {
                result[index].conversations.append(conversation)
            } else {
                result.append(ConversationSection(id: section.id, title: section.title, pinned: false, conversations: [conversation]))
            }
        }
        return result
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

            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                Text(verbatim: section.title)
                    .appFont(size: Metrics.type(15), weight: .semibold)
                    .foregroundStyle(Palette.sectionHeader)
                    .padding(.horizontal, 24)
                    .padding(.top, index == 0 ? 16 : 20)
                    .padding(.bottom, 4)

                ForEach(section.conversations, id: \.id) { conversation in
                    row(conversation)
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

                Spacer(minLength: 4)

                if conversation.pinned {
                    Image(systemName: "pin.fill")
                        .appFont(size: Metrics.type(14))
                        .foregroundStyle(Palette.secondaryText)
                }
                Text(verbatim: RecencyStamp.text(conversation.updatedAt))
                    .appFont(size: Metrics.type(15))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
                    .fixedSize()
            }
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
