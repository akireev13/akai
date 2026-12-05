//
//  Chat.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(macOS) || os(visionOS)
import SwiftUI

struct ChatView: View {
    @State private var columnVisibility = NavigationSplitViewVisibility.doubleColumn
    var accountStore: AccountStore
    var conversationStore: ConversationStore
    var appStore: AppStore
    var onNewConversationTap: () -> ()
    var onConversationTap: (_ conversation: Conversation) -> ()

    @State private var message = ""
    @State private var editMessage: ChatMessage?

    private var composer: some View {
        InputFieldsView(
            message: $message,
            conversationStore: conversationStore,
            accountStore: accountStore,
            editMessage: $editMessage
        )
        .frame(maxWidth: Metrics.column)
    }

    private var hasConversation: Bool {
        conversationStore.selectedConversation != nil || !conversationStore.messages.isEmpty
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                conversationStore: conversationStore,
                accountStore: accountStore,
                onConversationTap: onConversationTap,
                onNewConversationTap: onNewConversationTap
            )
            .navigationSplitViewColumnWidth(min: 230, ideal: 270)
        } detail: {
            VStack(spacing: 0) {
                if hasConversation {
                    ZStack {
                        MessageListView(
                            messages: conversationStore.messages,
                            conversationState: conversationStore.conversationState,
                            editMessage: $editMessage,
                            onAnswer: conversationStore.answer,
                            onRegenerate: conversationStore.regenerate
                        )
                        if conversationStore.isLoadingMessages && conversationStore.messages.isEmpty {
                            ProgressView()
                        }
                    }
                } else {
                    EmptyConversaitonView(name: accountStore.displayName, accessory: AnyView(composer.padding(.horizontal, 24)), sendPrompt: { selectedMessage in
                        _ = conversationStore.send(text: selectedMessage)
                    })
                }

                ConversationStatusView(state: conversationStore.conversationState)
                    .padding(.horizontal)
                    .frame(maxWidth: Metrics.column)
                    .layoutPriority(1)

                if !appStore.isReachable {
                    UnreachableAPIView()
                        .frame(maxWidth: Metrics.column)
                        .layoutPriority(1)
                } else if let banner = accountStore.banner {
                    ClaudeBannerView(banner: banner)
                        .frame(maxWidth: Metrics.column)
                        .layoutPriority(1)
                }

                if hasConversation {
                    composer
                        .padding(.horizontal, 24)
                        .padding(.top, 4)
                        .padding(.bottom, 22)
                        .layoutPriority(1)
                }
            }
            .frame(minWidth: 400, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
            .background(Palette.background)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Text(hasConversation ? (conversationStore.selectedConversation?.name ?? String(localized: "New chat")) : "")
                        .appFont(size: 14, weight: .medium)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                }

                ToolbarItemGroup(placement: .automatic) {
                    ToolbarView(
                        accountStore: accountStore,
                        onNewConversationTap: onNewConversationTap,
                        copyChat: conversationStore.copyChat
                    )
                }
            }
            .toolbarBackground(Palette.background, for: .windowToolbar)
        }
        .navigationTitle("")
        .onChange(of: editMessage, initial: false) { _, newMessage in
            if let newMessage = newMessage {
                message = newMessage.content
            }
        }
    }
}
#endif
