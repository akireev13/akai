//
//  ModelSelector.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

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
    }
}

struct ModelPill: View {
    var accountStore: AccountStore

    var body: some View {
        Menu {
            ModelMenuContent(accountStore: accountStore)
        } label: {
            HStack(spacing: 5) {
                Text(accountStore.levelTitle)
                    .appFont(size: 14, weight: .medium)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .appFont(size: 10, weight: .semibold)
            }
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 12)
            .scaledFrame(height: 34)
            .background(Capsule().fill(Palette.control))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
#if os(macOS)
        .menuIndicator(.hidden)
#endif
        .fixedSize()
        .accessibilityLabel(Text("Model"))
    }
}
