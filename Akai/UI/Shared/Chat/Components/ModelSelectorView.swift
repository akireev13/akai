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
    var chrome: Bool = true
    var title: String? = nil

    var body: some View {
        Menu {
            ModelMenuContent(accountStore: accountStore)
        } label: {
            ZStack {
                if let title {
                    VStack(spacing: 0) {
                        Text(title)
                            .appFont(size: Metrics.type(15), weight: .semibold)
                            .tracking(-0.23)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .minimumScaleFactor(13.0 / 15.0)
                        HStack(spacing: 3) {
                            Text(accountStore.levelTitle)
                                .appFont(size: Metrics.type(12))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .appFont(size: Metrics.type(9), weight: .semibold)
                        }
                        .foregroundStyle(Palette.secondaryText)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    HStack(spacing: 6) {
                        Text(accountStore.levelTitle)
                            .appFont(size: Metrics.type(17))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .appFont(size: Metrics.type(13), weight: .semibold)
                            .foregroundStyle(Palette.text)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .animation(.interpolatingSpring(stiffness: 600, damping: 49), value: title)
            .padding(.horizontal, 14)
            .scaledFrame(height: Metrics.control)
            .frame(minWidth: 96, maxWidth: 320)
            .modifier(PillChrome(enabled: chrome))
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

private struct PillChrome: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.chromeSurface(Capsule())
        } else {
            content
        }
    }
}
