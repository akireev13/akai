//
//  MainView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct Chat: View {
    var accountStore: AccountStore
    var conversationStore: ConversationStore
    var appStore: AppStore
    @State var showMenu = Chat.startsWithMenu

    private static var startsWithMenu: Bool {
#if DEBUG
        return DemoMode.screen == "sidebar"
#else
        return false
#endif
    }

    func toggleMenu() {
        withAnimation(.interpolatingSpring(stiffness: 600, damping: 44)) {
            showMenu.toggle()
        }
        Haptics.shared.mediumTap()
    }

    func onConversationTap(_ conversation: Conversation) {
        Task {
            await conversationStore.selectConversation(conversation)
            Haptics.shared.mediumTap()
        }
        withAnimation {
            showMenu = false
        }
    }

    func newConversation() {
        conversationStore.newConversation()
        Haptics.shared.mediumTap()
        withAnimation {
            showMenu = false
        }
#if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
#endif
    }

    var body: some View {
        Group {
#if os(macOS) || os(visionOS)
            ChatView(
                accountStore: accountStore,
                conversationStore: conversationStore,
                appStore: appStore,
                onNewConversationTap: newConversation,
                onConversationTap: onConversationTap
            )
#else
            SideBarStack(showSidebar: $showMenu, sidebar: {
                SidebarView(
                    conversationStore: conversationStore,
                    accountStore: accountStore,
                    onConversationTap: onConversationTap,
                    onNewConversationTap: newConversation
                )
            }) {
                ChatView(
                    accountStore: accountStore,
                    conversationStore: conversationStore,
                    appStore: appStore,
                    onMenuTap: toggleMenu,
                    onNewConversationTap: newConversation
                )
            }
#endif
        }
    }
}
