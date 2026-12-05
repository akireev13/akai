//
//  ChatMessageView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import MarkdownUI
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
    @State private var copied = false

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
        Group {
            if message.isUser {
                userBody
            } else {
                assistantBody
            }
        }
#if os(macOS)
        .onHover { over in
            withAnimation(.easeInOut(duration: 0.2)) {
                mouseHover = over
            }
        }
#endif
    }

    private var userBody: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if !attachments.isEmpty {
                MessageAttachmentsView(attachments: attachments, trailing: true)
            }

            if !content.isEmpty {
                HStack(spacing: 0) {
                    Spacer(minLength: 56)
                    Markdown(content)
#if os(macOS)
                        .textSelection(.enabled)
#endif
                        .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
                        .markdownTheme(MarkdownColours.user(textScale))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(Palette.userBubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }

#if os(macOS)
            HStack(spacing: 2) {
                actionButton("pencil", help: "Edit") {
                    editMessage = message
                }
                copyButton
            }
            .opacity(mouseHover ? 1 : 0.0001)
#endif
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var assistantBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !message.reasoning.isEmpty {
                reasoning
            }

            if !message.tools.isEmpty {
                ToolActivityView(tools: message.tools)
            }

            if !content.isEmpty {
                Markdown(content)
#if os(macOS)
                    .textSelection(.enabled)
#endif
                    .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
                    .markdownTheme(MarkdownColours.assistant(textScale))
            }

            if !attachments.isEmpty {
                MessageAttachmentsView(attachments: attachments)
            }

            ForEach(message.prompts) { prompt in
                PromptCardView(prompt: prompt, onAnswer: onAnswer)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }

            if message.error {
                Label("The answer failed. Try again.", systemImage: "exclamationmark.triangle.fill")
                    .appFont(size: 14)
                    .foregroundStyle(Palette.danger)
            } else if message.stopped {
                Label("Stopped", systemImage: "stop.circle")
                    .appFont(size: 14)
                    .foregroundStyle(Palette.secondaryText)
            }

            if showLoader {
                ThinkingMark()
            } else if !content.isEmpty {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reasoning: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: {
                withAnimation(.easeOut(duration: 0.2)) {
                    showThink.toggle()
                }
            }) {
                HStack(spacing: 6) {
                    Text(message.done || !content.isEmpty ? String(localized: "Thought for a few seconds.") : String(localized: "Thinking..."))
                        .appFont(size: 14)
                    Image(systemName: "chevron.right")
                        .appFont(size: 10, weight: .semibold)
                        .rotationEffect(.degrees(showThink ? 90 : 0))
                }
                .foregroundStyle(Palette.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showThink {
                HStack(spacing: 12) {
                    Rectangle()
                        .fill(Palette.border)
                        .frame(width: 2)
                    Markdown(message.reasoning)
#if os(macOS)
                        .textSelection(.enabled)
#endif
                        .markdownTheme(MarkdownColours.reasoning(textScale))
                }
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            copyButton

            if isSpeaking {
                actionButton("speaker.slash", help: "Stop") {
                    Task {
                        isSpeaking = false
                        await speechSynthesizer.stopSpeaking()
                    }
                }
            } else {
                actionButton("speaker.wave.2", help: "Read Aloud") {
                    Task {
                        await speechSynthesizer.stopSpeaking()
                        await speechSynthesizer.speak(text: SpeechText.plain(content), onFinished: { isSpeaking = false })
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            isSpeaking = true
                        }
                    }
                }
            }

            if canRegenerate {
                actionButton("arrow.clockwise", help: "Regenerate") {
                    onRegenerate(message)
                }
            }
        }
        .padding(.leading, -8)
    }

    private var copyButton: some View {
        actionButton(copied ? "checkmark" : "doc.on.doc", help: "Copy") {
            Clipboard.shared.setString(content)
            Haptics.shared.mediumTap()
            withAnimation {
                copied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation {
                    copied = false
                }
            }
        }
    }

    private func actionButton(_ systemImage: String, help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .appFont(size: 14)
                .foregroundStyle(Palette.secondaryText)
                .scaledFrame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }
}

struct ThinkingMark: View {
    @State private var pulse = false

    var body: some View {
        Image("akai-mark")
            .resizable()
            .scaledToFit()
            .scaledFrame(width: 22, height: 22)
            .opacity(pulse ? 1 : 0.35)
            .scaleEffect(pulse ? 1 : 0.88)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
            .accessibilityLabel(Text("Thinking..."))
    }
}
