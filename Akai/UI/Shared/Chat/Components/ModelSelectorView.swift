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
    var accountStore: AccountStore

    var body: some View {
        ForEach(accountStore.effortOptions, id: \.self) { effort in
            Button(action: {
                withAnimation(.easeOut) {
                    accountStore.selectEffort(effort)
                }
                Haptics.shared.mediumTap()
            }) {
                if effort == accountStore.defaultEffort {
                    Label {
                        Text(Effort.title(effort))
                        Text("Default effort")
                    } icon: {
                        if accountStore.effort == effort {
                            Image(systemName: "checkmark")
                        }
                    }
                } else if accountStore.effort == effort {
                    Label(Effort.title(effort), systemImage: "checkmark")
                } else {
                    Text(Effort.title(effort))
                }
            }
        }
    }
}

struct ModelMenuContent: View {
    var accountStore: AccountStore

    private func blockedText(_ level: HubLevel) -> String? {
        guard accountStore.isBlocked(level), let until = accountStore.fableBlockedUntil else { return nil }
        return String(localized: "Unavailable until \(until.formatted(date: .omitted, time: .shortened))")
    }

    var body: some View {
        ForEach(accountStore.levels) { level in
            Button(action: {
                withAnimation(.easeOut) {
                    accountStore.selectLevel(level.id)
                }
                Haptics.shared.mediumTap()
            }) {
                if let note = blockedText(level) {
                    Label {
                        Text(level.title)
                        Text(note)
                    } icon: {
                        Image(systemName: accountStore.level == level.id ? "checkmark" : "clock")
                    }
                } else if accountStore.level == level.id {
                    Label(level.title, systemImage: "checkmark")
                } else {
                    Text(level.title)
                }
            }
        }
        if let effort = accountStore.effort {
            Divider()
            Menu {
                EffortMenuContent(accountStore: accountStore)
            } label: {
                Text("Effort")
                Text(Effort.title(effort))
            }
        }
    }
}

struct ModelMenu: View {
    var accountStore: AccountStore
    @State private var hovering = false

    var body: some View {
        Menu {
            ModelMenuContent(accountStore: accountStore)
        } label: {
            HStack(spacing: 4) {
                Text(accountStore.menuTitle)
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
        .accessibilityValue(Text(accountStore.menuTitle))
    }
}
