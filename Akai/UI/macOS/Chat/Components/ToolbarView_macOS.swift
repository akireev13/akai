//
//  ToolbarView_macOS.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(macOS) || os(visionOS)
import SwiftUI

struct ToolbarView: View {
    var accountStore: AccountStore
    var onNewConversationTap: () -> ()
    var copyChat: (_ json: Bool) -> ()

    var body: some View {
        ModelSelectorView(accountStore: accountStore, showChevron: false)
            .frame(height: 20)

        MoreOptionsMenuView(copyChat: copyChat)

        Button(action: onNewConversationTap) {
            Image(systemName: "square.and.pencil")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 20)
                .padding(5)
        }
        .buttonStyle(PlainButtonStyle())
        .keyboardShortcut(KeyEquivalent("n"), modifiers: .command)
        .help(Text("New Chat"))
    }
}
#endif
