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

struct MessageListView: View, Equatable {
    var messages: [ChatMessage]
    var conversationState: ConversationState
    var queued: Set<String> = []
    var joining: Set<String> = []
    @Binding var editMessage: ChatMessage?
    var onAnswer: (ChatPrompt, String) -> Void
    var onRegenerate: (ChatMessage) -> Void
    @State private var messageSelected: ChatMessage?
    @State private var following = true
    @Environment(\.windowWidth) private var windowWidth
    @StateObject private var speechSynthesizer = SpeechSynthesizer.shared

    static func == (lhs: MessageListView, rhs: MessageListView) -> Bool {
        lhs.messages == rhs.messages && lhs.conversationState == rhs.conversationState && lhs.queued == rhs.queued && lhs.joining == rhs.joining
            && lhs.editMessage == rhs.editMessage
    }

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

    private var streamingProgress: [Int] {
        messages.filter { !$0.done }.map { $0.content.count + $0.tools.count + $0.prompts.count }
    }

    private func text(of message: ChatMessage) -> String {
        message.isUser ? message.content : message.visibleContent
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { scrollViewProxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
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

                                if !message.isUser && !message.isWake && message.id == lastAssistantID && conversationState != .loading {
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

                            MessageRow(
                                message: message,
                                showLoader: !message.isUser && !message.done,
                                queued: queued.contains(message.id),
                                joining: joining.contains(message.id),
                                canRegenerate: !message.isWake && message.id == lastAssistantID && conversationState != .loading,
                                bubbleWidth: windowWidth > 0 ? min(windowWidth * 0.78, 640) : 640,
                                editing: editMessage?.id == message.id,
                                editMessage: $editMessage,
                                onAnswer: onAnswer,
                                onRegenerate: onRegenerate
                            )
                            .equatable()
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
                .modifier(FollowTracker(following: $following))
                .onAppear {
                    scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                }
                .onChange(of: messages.count) { _, _ in
                    following = true
                    withAnimation {
                        scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                    }
                }
                .onChange(of: streamingProgress) {
                    guard following else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        scrollViewProxy.scrollTo(messages.last?.id, anchor: .bottom)
                    }
                }
                .onChange(of: messages.last?.prompts.count) {
                    following = true
                    settleAtEnd(scrollViewProxy)
                }
                .onChange(of: messages.last?.prompts.map(\.state)) {
                    guard following else { return }
                    settleAtEnd(scrollViewProxy)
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

extension MessageListView {
    private func settleAtEnd(_ proxy: ScrollViewProxy) {
        let target = messages.last?.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            withAnimation(.easeOut(duration: 0.3)) {
                proxy.scrollTo(target, anchor: .bottom)
            }
        }
    }
}

private struct MessageRow: View, Equatable {
    let message: ChatMessage
    let showLoader: Bool
    let queued: Bool
    let joining: Bool
    let canRegenerate: Bool
    let bubbleWidth: CGFloat
    let editing: Bool
    @Binding var editMessage: ChatMessage?
    let onAnswer: (ChatPrompt, String) -> Void
    let onRegenerate: (ChatMessage) -> Void

    static func == (lhs: MessageRow, rhs: MessageRow) -> Bool {
        lhs.message == rhs.message && lhs.showLoader == rhs.showLoader && lhs.queued == rhs.queued && lhs.joining == rhs.joining && lhs.canRegenerate == rhs.canRegenerate
            && lhs.bubbleWidth == rhs.bubbleWidth && lhs.editing == rhs.editing
    }

    var body: some View {
        ChatMessageView(
            message: message,
            showLoader: showLoader,
            queued: queued,
            joining: joining,
            canRegenerate: canRegenerate,
            bubbleWidth: bubbleWidth,
            editMessage: $editMessage,
            onAnswer: onAnswer,
            onRegenerate: onRegenerate
        )
    }
}

private struct FollowTracker: ViewModifier {
    @Binding var following: Bool
    @State private var nearBottom = true
    @State private var userScrolled = false

    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
                    return geometry.contentSize.height - visibleBottom < 120
                } action: { _, near in
                    nearBottom = near
                    if near {
                        following = true
                    }
                }
                .onScrollPhaseChange { _, phase in
                    switch phase {
                    case .interacting:
                        userScrolled = true
                        following = false
                    case .idle where userScrolled:
                        userScrolled = false
                        following = nearBottom
                    default:
                        break
                    }
                }
        } else {
            content
        }
    }
}
