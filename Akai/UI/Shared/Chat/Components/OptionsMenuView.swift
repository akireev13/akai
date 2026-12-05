//
//  OptionsMenuView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct MoreOptionsMenuView: View {
    var conversationStore: ConversationStore
    @Binding var action: ChatMenuAction?

    var body: some View {
        Menu {
            ChatMenuItems(conversationStore: conversationStore, action: $action)
        } label: {
            Label("More", systemImage: "ellipsis")
        }
#if os(macOS)
        .menuIndicator(.hidden)
#endif
        .help(Text("More"))
    }
}
