//
//  ChatMessageView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import MarkdownUI
import ActivityIndicatorView
import Splash

struct ChatMessageView: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.textScale) private var textScale
    @StateObject private var speechSynthesizer = SpeechSynthesizer.shared
    var message: ChatMessage
    var showLoader: Bool = false
    var canRegenerate: Bool = false
    @Binding var editMessage: ChatMessage?
    var onAnswer: (ChatPrompt, String) -> Void = { _, _ in }
    var onRegenerate: (ChatMessage) -> Void = { _ in }
    @State private var mouseHover = false
    @State private var isSpeaking = false
    @State private var showThink = false

    private var codeHighlightColorScheme: Splash.Theme {
        switch colorScheme {
        case .dark:
            return .wwdc17(withFont: .init(size: 16))
        default:
            return .sunset(withFont: .init(size: 16))
        }
    }

    private var content: String {
        message.isUser ? message.content : message.visibleContent
    }

    private var attachments: [ChatAttachment] {
        message.isUser ? message.attachments : message.allAttachments
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Group {
                    if message.isUser {
                        Spacer()
                    } else {
                        if showLoader {
                            ActivityIndicatorView(isVisible: .constant(true), type: .rotatingDots(count: 5))
                                .scaledFrame(width: 24, height: 24)
                                .rotationEffect(.degrees(90))
                        } else {
                            Image("akai-mark")
                                .resizable()
                                .scaledToFit()
                                .scaledFrame(width: 24, height: 24)
                        }
                    }
                }
                .offset(CGSize(width: 0, height: 6))

                VStack(alignment: message.isUser ? .trailing : .leading, spacing: 10) {
                    if !message.reasoning.isEmpty {
                        HStack(spacing: 10.0, content: {
                            Rectangle()
                                .fill(Color.gray3Custom)
                                .scaledFrame(width: 3)
                            if showThink {
                                Markdown(message.reasoning)
#if os(macOS)
                                    .textSelection(.enabled)
#endif
                                    .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
                                    .markdownTheme(MarkdownColours.akaiTheme.text { FontSize((14 * textScale).rounded()) })
                                    .opacity(0.8)
                            } else {
                                if message.done || !content.isEmpty {
                                    Text("Thought for a few seconds.")
                                        .foregroundStyle(Color(.systemGray))
                                } else {
                                    Text("Thinking...")
                                        .foregroundStyle(Color(.systemGray))
                                }
                            }
                        })
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.2)) {
                                showThink.toggle()
                            }
                        }
                    }

                    if !message.isUser && !message.tools.isEmpty {
                        ToolActivityView(tools: message.tools)
                    }

                    if message.isUser && !attachments.isEmpty {
                        MessageAttachmentsView(attachments: attachments, trailing: true)
                    }

                    if !content.isEmpty {
                        Markdown(content)
#if os(macOS)
                            .textSelection(.enabled)
#endif
                            .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
                            .markdownTheme(MarkdownColours.akaiTheme.text { FontSize((14 * textScale).rounded()) })
                            .if(message.isUser, transform: { v in
                                v.padding()
                                    .background(RoundedRectangle(cornerRadius: 25).fill(.regularMaterial))
                            })
                    }

                    if !message.isUser && !attachments.isEmpty {
                        MessageAttachmentsView(attachments: attachments)
                    }

                    ForEach(message.prompts) { prompt in
                        PromptCardView(prompt: prompt, onAnswer: onAnswer)
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                    }

                    if message.error {
                        Label("The answer failed. Try again.", systemImage: "exclamationmark.triangle.fill")
                            .appFont(size: 14)
                            .foregroundStyle(Color(.systemRed))
                    } else if message.stopped {
                        Label("Stopped", systemImage: "stop.circle")
                            .appFont(size: 14)
                            .foregroundStyle(Color(.systemGray))
                    }
                }

                if !message.isUser {
                    Spacer()
                }
            }
#if os(macOS)
            HStack(spacing: 0) {
                Button(action: { Clipboard.shared.setString(content) }) {
                    Image(systemName: "doc.on.doc")
                        .padding(8)
                }
                .buttonStyle(GrowingButton())
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .help(Text("Copy"))

                Button(action: {
                    Task {
                        await speechSynthesizer.stopSpeaking()
                        await speechSynthesizer.speak(text: SpeechText.plain(content), onFinished: { isSpeaking = false })
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            isSpeaking = true
                        }
                    }
                }) {
                    Image(systemName: "speaker.wave.2.fill")
                        .scaledFrame(width: 10)
                        .padding(8)
                }
                .buttonStyle(GrowingButton())
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .help(Text("Read Aloud"))
                .showIf(!isSpeaking)

                Button(action: {
                    Task {
                        isSpeaking = false
                        await speechSynthesizer.stopSpeaking()
                    }
                }) {
                    Image(systemName: "speaker.slash.fill")
                        .scaledFrame(width: 10)
                        .padding(8)
                }
                .buttonStyle(GrowingButton())
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .showIf(isSpeaking)

                Button(action: { editMessage = message }) {
                    Image(systemName: "pencil")
                        .padding(8)
                }
                .buttonStyle(GrowingButton())
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .help(Text("Edit"))
                .showIf(message.isUser)

                Button(action: { onRegenerate(message) }) {
                    Image(systemName: "arrow.clockwise")
                        .padding(8)
                }
                .buttonStyle(GrowingButton())
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .help(Text("Regenerate"))
                .showIf(!message.isUser && canRegenerate)
            }
            .opacity(mouseHover ? 1 : 0.0001)
#endif
        }
#if os(macOS)
        .onHover { over in
            withAnimation(.easeInOut(duration: 0.3)) {
                mouseHover = over
            }
        }
#endif
    }
}
