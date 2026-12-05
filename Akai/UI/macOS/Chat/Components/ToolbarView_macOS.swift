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
        MoreOptionsMenuView(copyChat: copyChat)

        Button(action: onNewConversationTap) {
            Image(systemName: "square.and.pencil")
                .appFont(size: Metrics.type(17))
                .foregroundStyle(Palette.text)
                .scaledFrame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .keyboardShortcut(KeyEquivalent("n"), modifiers: .command)
        .help(Text("New Chat"))
    }
}
#endif
