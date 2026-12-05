//
//  MessageListVIew.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

#if os(macOS)
import AppKit
#endif

struct MessageListView: View {
    var messages: [ChatMessage]
    var conversationState: ConversationState
    @Binding var editMessage: ChatMessage?
    var onAnswer: (ChatPrompt, String) -> Void
    var onRegenerate: (ChatMessage) -> Void
    var onHeaderTitle: ((Bool) -> Void)? = nil
    @State private var messageSelected: ChatMessage?
    @State private var headerShowsTitle = false
    @Environment(\.windowWidth) private var windowWidth
    @StateObject private var speechSynthesizer = SpeechSynthesizer.shared

    func onReadAloud(_ message: String) {
        Task {
            await speechSynthesizer.speak(text: SpeechText.plain(message))
        }
    }

    func stopReadingAloud() {
        Task {
            await speechSynthesizer.stopSpeaking()
        }
    }

    private var lastAssistantID: String? {
        messages.last(where: { !$0.isUser })?.id
    }

    private func text(of message: ChatMessage) -> String {
        message.isUser ? message.content : message.visibleContent
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { scrollViewProxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(messages) { message in
                            let contextMenu = ContextMenu(menuItems: {
                                Button(action: { Clipboard.shared.setString(text(of: message)) }) {
                                    Label("Copy", systemImage: "doc.on.doc")
                                }

#if os(iOS) || os(visionOS)
                                Button(action: { messageSelected = message }) {
                                    Label("Select Text", systemImage: "selection.pin.in.out")
                                }

                                Button(action: {
                                    onReadAloud(text(of: message))
                                }) {
                                    Label("Read Aloud", systemImage: "speaker.wave.3.fill")
                                }
#endif

                                if message.isUser && conversationState != .loading {
                                    Button(action: {
                                        withAnimation { editMessage = message }
                                    }) {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                }

                                if !message.isUser && message.id == lastAssistantID && conversationState != .loading {
                                    Button(action: { onRegenerate(message) }) {
                                        Label("Regenerate", systemImage: "arrow.clockwise")
                                    }
                                }

                                if editMessage?.id == message.id {
                                    Button(action: {
                                        withAnimation { editMessage = nil }
                                    }) {
                                        Label("Unselect", systemImage: "pencil.slash")
                                    }
                                }
                            })

                            ChatMessageView(
                                message: message,
                                showLoader: conversationState == .loading && messages.last?.id == message.id,
                                canRegenerate: message.id == lastAssistantID && conversationState != .loading,
                                bubbleWidth: windowWidth > 0 ? min(windowWidth * 0.78, 640) : 640,
                                editMessage: $editMessage,
                                onAnswer: onAnswer,
                                onRegenerate: onRegenerate
                            )
                            .frame(maxWidth: Metrics.column)
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .contextMenu(contextMenu)
                            .runningBorder(animated: message.id == editMessage?.id)
                            .id(message.id)
                            .padding(.bottom, message.isUser ? 24 : 16)
                        }
                    }
                    .padding(.top, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .modifier(HeaderTitleTracker(showsTitle: $headerShowsTitle, enabled: onHeaderTitle != nil))
                .onChange(of: headerShowsTitle) { _, shows in
                    onHeaderTitle?(shows)
                }
                .onDisappear {
                    onHeaderTitle?(false)
                }
                .onAppear {
                    scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                }
                .onChange(of: messages.count) { _, _ in
                    withAnimation {
                        scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                    }
                }
                .onChange(of: messages.last?.content) {
                    scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                }
                .onChange(of: messages.last?.prompts.count) {
                    withAnimation {
                        scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                    }
                }
#if os(iOS) || os(visionOS)
                .sheet(item: $messageSelected) { message in
                    SelectTextSheet(text: text(of: message))
                }
#endif
            }

            ReadingAloudView(onStopTap: stopReadingAloud)
                .frame(maxWidth: 400)
                .showIf(speechSynthesizer.isSpeaking)
                .transition(.asymmetric(
                    insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.7, anchor: .top)),
                    removal: AnyTransition.opacity.combined(with: .scale(scale: 0.7, anchor: .top)))
                )
        }
    }
}

private struct HeaderTitleTracker: ViewModifier {
    @Binding var showsTitle: Bool
    var enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *), enabled {
            let showing = showsTitle
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
                let overflows = geometry.contentSize.height > geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
                return showing ? scrolled > 8 : overflows && scrolled > 20
            } action: { _, shows in
                showsTitle = shows
            }
        } else {
            content
        }
    }
}
