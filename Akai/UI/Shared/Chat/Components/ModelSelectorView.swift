//
//  ModelSelector.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct ModelSelectorView: View {
    var accountStore: AccountStore
    var showChevron = true

    private func blockedText(_ level: HubLevel) -> String? {
        guard accountStore.isBlocked(level), let until = accountStore.fableBlockedUntil else { return nil }
        return String(localized: "Unavailable until \(until.formatted(date: .omitted, time: .shortened))")
    }

    var body: some View {
        Menu {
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
        } label: {
            HStack(alignment: .center) {
                HStack(alignment: .bottom, spacing: 5) {
#if os(macOS) || os(visionOS)
                    Text(accountStore.levelTitle)
                        .appFont(.body)
#elseif os(iOS)
                    Text("Claude")
                        .appFont(.body)
                        .foregroundColor(Color.labelCustom)

                    Text(accountStore.levelTitle)
                        .appFont(.subheadline)
                        .foregroundColor(Color.gray3Custom)
#endif
                }

                Image(systemName: "chevron.down")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 10)
                    .foregroundColor(Color(.label))
                    .showIf(showChevron)
            }
        }
    }
}
