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

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                conversationStore: conversationStore,
                onConversationTap: onConversationTap
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            VStack(alignment: .center) {
                if conversationStore.selectedConversation != nil || !conversationStore.messages.isEmpty {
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
                    EmptyConversaitonView(sendPrompt: { selectedMessage in
                        _ = conversationStore.send(text: selectedMessage)
                    })
                }

                ConversationStatusView(state: conversationStore.conversationState)
                    .padding(.horizontal)
                    .frame(maxWidth: 800)
                    .layoutPriority(1)

                if !appStore.isReachable {
                    UnreachableAPIView()
                        .frame(maxWidth: 800)
                        .layoutPriority(1)
                } else if let banner = accountStore.banner {
                    ClaudeBannerView(banner: banner)
                        .frame(maxWidth: 800)
                        .layoutPriority(1)
                }

                InputFieldsView(
                    message: $message,
                    conversationStore: conversationStore,
                    editMessage: $editMessage
                )
                .padding()
                .frame(maxWidth: 800)
                .layoutPriority(1)
            }
            .frame(minWidth: 400, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Text(conversationStore.selectedConversation?.name ?? "AK.AI")
                        .appFont(.headline)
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
