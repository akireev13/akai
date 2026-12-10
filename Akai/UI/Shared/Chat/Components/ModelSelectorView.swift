//
//  ModelSelector.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

enum Effort {
    static func title(_ id: String) -> String {
        switch id {
        case "low": return String(localized: "Low")
        case "medium": return String(localized: "Medium")
        case "high": return String(localized: "High")
        case "xhigh": return String(localized: "Extra high")
        case "max": return String(localized: "Max")
        default: return id.capitalized
        }
    }
}

struct EffortMenuContent: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore

    var body: some View {
        let choice = conversationStore.modelChoice
        ForEach(accountStore.effortOptions(choice), id: \.self) { effort in
            Button(action: {
                withAnimation(.easeOut) {
                    conversationStore.selectEffort(effort)
                }
                Haptics.shared.mediumTap()
            }) {
                if accountStore.effort(choice) == effort {
                    Label(Effort.title(effort), systemImage: "checkmark")
                } else {
                    Text(Effort.title(effort))
                }
                if effort == accountStore.defaultEffort(choice) {
                    Text("Default effort")
                }
            }
        }
    }
}

struct ModelMenuContent: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore

    private func blockedText(_ level: HubLevel) -> String? {
        guard accountStore.isBlocked(level), let until = accountStore.fableBlockedUntil else { return nil }
        return String(localized: "Unavailable until \(until.formatted(date: .omitted, time: .shortened))")
    }

    var body: some View {
        let choice = conversationStore.modelChoice
        ForEach(accountStore.levels) { level in
            Button(action: {
                withAnimation(.easeOut) {
                    conversationStore.selectLevel(level.id)
                }
                Haptics.shared.mediumTap()
            }) {
                if let note = blockedText(level) {
                    Label(level.title, systemImage: choice.level == level.id ? "checkmark" : "clock")
                    Text(note)
                } else if choice.level == level.id {
                    Label(level.title, systemImage: "checkmark")
                } else {
                    Text(level.title)
                }
            }
        }
        if let effort = accountStore.effort(choice) {
            Divider()
            Menu {
                EffortMenuContent(conversationStore: conversationStore, accountStore: accountStore)
            } label: {
                Text("Effort")
#if !os(macOS)
                Text(Effort.title(effort))
#endif
            }
        }
    }
}

struct ModelMenu: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    @State private var hovering = false

    var body: some View {
        Menu {
            ModelMenuContent(conversationStore: conversationStore, accountStore: accountStore)
        } label: {
            HStack(spacing: 4) {
                Text(accountStore.menuTitle(conversationStore.modelChoice))
                    .appFont(size: Metrics.type(15))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .appFont(size: Metrics.type(11), weight: .semibold)
            }
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 10)
            .scaledFrame(height: Metrics.type(30))
            .background(Capsule().fill(hovering ? Palette.selection : .clear))
            .scaledFrame(height: Metrics.control)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuOrder(.fixed)
        .buttonStyle(.plain)
#if os(macOS)
        .menuIndicator(.hidden)
        .onHover { hovering = $0 }
        .fixedSize()
#else
        .layoutPriority(1)
#endif
        .help(Text("Model"))
        .accessibilityLabel(Text("Model"))
        .accessibilityValue(Text(accountStore.menuTitle(conversationStore.modelChoice)))
    }
}
