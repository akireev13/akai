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
    @State private var sidebarFrame: CGRect?
    @State private var contentFrame: CGRect = .zero
    var accountStore: AccountStore
    var conversationStore: ConversationStore
    var appStore: AppStore
    var onNewConversationTap: () -> ()
    var onConversationTap: (_ conversation: Conversation) -> ()
    var onProjectTap: (_ project: HubProject) -> () = { _ in }
    var projectStore = ProjectStore.shared

    @State private var editMessage: ChatMessage?
    @State private var detailWidth: CGFloat = 0
    @State private var chatAction: ChatMenuAction?

    private var composer: some View {
        InputFieldsView(
            conversationStore: conversationStore,
            accountStore: accountStore,
            editMessage: $editMessage
        )
        .frame(maxWidth: Metrics.column)
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation {
                columnVisibility = columnVisibility == .detailOnly ? .doubleColumn : .detailOnly
            }
        } label: {
            Label("Chats", systemImage: "sidebar.left")
        }
        .controlSize(.large)
        .help(Text("Chats"))
    }

    private var glow: GlowField {
        let window = CGRect(x: 0, y: 0, width: contentFrame.maxX, height: contentFrame.maxY)
        let panel = columnVisibility == .detailOnly ? nil : sidebarFrame.map { Glow.panel($0, in: window) }
        return GlowField(on: conversationStore.conversationState == .loading, window: window, panel: panel)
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
                onNewConversationTap: onNewConversationTap,
                onProjectTap: onProjectTap
            )
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                sidebarFrame = frame
            }
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                ToolbarItem {
                    sidebarToggle
                }
            }
            .navigationSplitViewColumnWidth(min: 320, ideal: 320, max: 480)
        } detail: {
            ZStack {
                if conversationStore.showsProject {
                    ProjectScreen(conversationStore: conversationStore, accountStore: accountStore)
                } else if hasConversation {
                    MessageListView(
                        chatKey: conversationStore.currentKey,
                        savedMark: conversationStore.scrollMark(for: conversationStore.currentKey),
                        onLeave: conversationStore.remember,
                        messages: conversationStore.messages,
                        conversationState: conversationStore.conversationState,
                        queued: conversationStore.queuedMessageIDs,
                        joining: conversationStore.joiningMessageIDs,
                        editMessage: $editMessage,
                        onAnswer: conversationStore.answer,
                        onRegenerate: conversationStore.regenerate
                    )
                    .equatable()
                    .id(conversationStore.listKey)
                    if conversationStore.isLoadingMessages && conversationStore.messages.isEmpty {
                        ProgressView()
                    }
                } else {
                    StartScreen(conversationStore: conversationStore)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !conversationStore.showsProject, let project = projectStore.project(conversationStore.currentProjectID), projectStore.enabled {
                    ProjectBreadcrumb(project: project) {
                        conversationStore.openProject(project.id)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        VStack(spacing: 0) {
                            Palette.background
                            ChromeFade(edge: .top)
                                .frame(height: 24)
                        }
                        .padding(.bottom, -24)
                        .allowsHitTesting(false)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    ConversationStatusView(state: conversationStore.conversationState)
                        .padding(.horizontal)
                        .frame(maxWidth: Metrics.column)

                    if !conversationStore.background.isEmpty {
                        BackgroundWorkLine(tasks: conversationStore.background, onStop: conversationStore.stopBackground)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: Metrics.column + 32)
                            .transition(.opacity)
                    }

                    if !appStore.isReachable {
                        UnreachableAPIView()
                            .frame(maxWidth: Metrics.column + 32)
                            .padding(.bottom, -4)
                    } else if let banner = accountStore.banner {
                        ClaudeBannerView(banner: banner)
                            .frame(maxWidth: Metrics.column + 32)
                            .padding(.bottom, -4)
                    }

                    composer
                        .padding(.horizontal, 16)
                }
                .animation(.easeOut(duration: 0.2), value: conversationStore.background)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background {
                    ChromeFade(edge: .bottom)
                        .padding(.top, -16)
                }
                .padding(.top, 32)
            }
            .frame(minWidth: 320, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
            .environment(\.windowWidth, detailWidth)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                detailWidth = width
            }
            .background {
                Button("New Chat", action: onNewConversationTap)
                    .keyboardShortcut(KeyEquivalent("n"), modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .toolbar {
                if hasConversation {
                    ToolbarItem(placement: .primaryAction) {
                        MoreOptionsMenuView(conversationStore: conversationStore, action: $chatAction)
                            .controlSize(.large)
                    }
                }
            }
            .toolbarBackground(.hidden, for: .windowToolbar)
            .fileViewerHost(resetOn: conversationStore.selectedConversation?.id)
            .thinkingGlow(glow.on, window: glow.window)
            .chatMenuDialogs(conversationStore, action: $chatAction)
        }
        .background {
            GlowMargins(field: glow)
        }
        .background {
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    contentFrame = frame
                }
        }
        .navigationTitle("")
    }
}
#endif
