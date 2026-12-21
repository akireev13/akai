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
    private var speechSynthesizer: SpeechSynthesizer { .shared }
    var message: ChatMessage
    var showLoader: Bool = false
    var queued: Bool = false
    var joining: Bool = false
    var canRegenerate: Bool = false
    var bubbleWidth: CGFloat = 640
    @Binding var editMessage: ChatMessage?
    var onAnswer: (ChatPrompt, String) -> Void = { _, _ in }
    var onRegenerate: (ChatMessage) -> Void = { _ in }
    @State private var isSpeaking = false
    @State private var copied = false

    private var showThink: Bool {
        get { MessageDisclosures.shared.isOpen("\(message.id).think") }
        nonmutating set { MessageDisclosures.shared.set("\(message.id).think", open: newValue) }
    }

    private var codeHighlightColorScheme: Splash.Theme {
        switch colorScheme {
        case .dark:
            return .wwdc17(withFont: .init(size: 16))
        default:
            return .sunset(withFont: .init(size: 16))
        }
    }

    private var content: String {
        guard !message.isUser else { return message.content }
        let text = message.visibleContent
        return message.done ? text : StreamingText.settled(text)
    }

    private var blocks: [MessageBlock] {
        MessageBlock.split(message)
    }

    private var waitingForText: Bool {
        guard let last = blocks.last, case .text = last.kind else { return true }
        return false
    }

    private var attachments: [ChatAttachment] {
        message.isUser ? message.attachments : message.allAttachments
    }

    var body: some View {
        if message.isUser {
            userBody
        } else {
            assistantBody
        }
    }

    private var userBody: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if !attachments.isEmpty {
                MessageAttachmentsView(attachments: attachments, trailing: true)
            }

            if !content.isEmpty {
                HStack(spacing: 0) {
                    Spacer(minLength: 48)
                    userText
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Palette.userBubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .frame(maxWidth: bubbleWidth, alignment: .trailing)
                }
            }

            if queued {
                QueuedCaption(text: "Queued", identifier: "message-queued")
                    .transition(.opacity)
            } else if joining {
                QueuedCaption(text: "Claude will read it after the current step", identifier: "message-joining")
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: queued)
        .animation(.easeOut(duration: 0.2), value: joining)
        .padding(.top, attachments.isEmpty ? 4 : 0)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var assistantBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if message.isWake {
                QueuedCaption(text: "Background work finished", identifier: "message-wake", systemImage: "terminal")
            }

            if !message.reasoning.isEmpty {
                reasoning
            }

            if !message.tools.isEmpty {
                ToolActivityView(messageID: message.id, tools: message.tools)
            }

            let textBlocks = blocks
            ForEach(textBlocks) { block in
                Group {
                    switch block.kind {
                    case .text(let text, let streaming):
                        AssistantText(id: block.id, text: text, streaming: streaming, done: message.done, theme: codeHighlightColorScheme, scale: textScale)
                    case .prompts(let prompts):
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(prompts) { prompt in
                                PromptCardView(prompt: prompt, onAnswer: onAnswer)
                                    .transition(.opacity)
                            }
                        }
                    }
                }
                .padding(.top, block.id == textBlocks.first?.id ? 0 : MarkdownColours.blockSpacing(textScale) - 12)
            }

            if !attachments.isEmpty {
                MessageAttachmentsView(attachments: attachments)
            }

            if let limit = message.limit {
                LimitNoticeCard(notice: limit)
                    .padding(.top, textBlocks.isEmpty ? 0 : MarkdownColours.blockSpacing(textScale) - 12)
                    .transition(.opacity)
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

            if showLoader, !message.prompts.contains(where: \.isOpen), waitingForText || message.tools.contains(where: { !$0.done }) {
                ThinkingRow(label: content.isEmpty && message.reasoning.isEmpty && message.tools.isEmpty && message.prompts.isEmpty && attachments.isEmpty)
                    .transition(.opacity)
            } else if !content.isEmpty {
                actions
                    .opacity(showLoader ? 0 : 1)
                    .allowsHitTesting(!showLoader)
                    .accessibilityHidden(showLoader)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reasoning: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                withAnimation(.easeOut(duration: 0.18)) {
                    showThink.toggle()
                }
            }) {
                HStack(spacing: 4) {
                    Text(reasoningTitle)
                        .appFont(size: Metrics.type(17))
                    Image(systemName: "chevron.right")
                        .appFont(size: Metrics.type(16), weight: .semibold)
                        .rotationEffect(.degrees(showThink ? 90 : 0))
                }
                .foregroundStyle(Palette.text.opacity(0.6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showThink {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(Palette.divider.opacity(0.28))
                        .frame(width: 1)
                    reasoningText
                }
                .padding(.top, 4)
                .padding(.leading, 8)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var userText: some View {
#if os(macOS)
        if MessageText.handles(content) {
            MessageText(markdown: content, role: .user)
        } else {
            Markdown(content)
                .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
                .markdownTheme(MarkdownColours.user(textScale))
                .textSelection(.enabled)
        }
#else
        Markdown(content)
            .markdownCodeSyntaxHighlighter(.splash(theme: codeHighlightColorScheme))
            .markdownTheme(MarkdownColours.user(textScale))
#endif
    }

    @ViewBuilder
    private var reasoningText: some View {
#if os(macOS)
        if message.done, MessageText.handles(message.reasoning) {
            MessageText(markdown: message.reasoning, role: .reasoning)
        } else {
            Markdown(message.reasoning)
                .textSelection(.enabled)
                .markdownTheme(MarkdownColours.reasoning(textScale))
        }
#else
        Markdown(message.reasoning)
            .markdownTheme(MarkdownColours.reasoning(textScale))
#endif
    }

    private var reasoningTitle: String {
        guard message.done || !content.isEmpty else {
            return String(localized: "Thinking…")
        }
        guard let seconds = message.reasoningSeconds, seconds >= 1 else {
            return String(localized: "Thoughts")
        }
        let duration = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 1).locale(AppLanguage.locale))
        return String(localized: "Thought for \(duration)")
    }

    private var actions: some View {
        HStack(spacing: 0) {
            copyButton

            if isSpeaking {
                actionButton("stop.fill", size: 16.5, help: "Stop") {
                    Task {
                        isSpeaking = false
                        await speechSynthesizer.stopSpeaking()
                    }
                }
            } else {
                actionButton("speaker.wave.2", size: 16.5, help: "Read Aloud") {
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
                actionButton("arrow.clockwise", size: 17, help: "Regenerate") {
                    onRegenerate(message)
                }
            }
        }
        .padding(.leading, -14)
    }

    private var copyButton: some View {
        actionButton(copied ? "checkmark" : "square.on.square", size: 15.5, help: "Copy") {
            Clipboard.shared.setAnswer(content)
            Haptics.shared.mediumTap()
            withAnimation {
                copied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation {
                    copied = false
                }
            }
        }
    }

    private func actionButton(_ systemImage: String, size: CGFloat, help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .appFont(size: Metrics.type(size))
                .foregroundStyle(Palette.text.opacity(0.72))
                .scaledFrame(width: Metrics.control, height: Metrics.control)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(Text(help))
        .accessibilityLabel(Text(help))
    }
}

private struct AssistantText: View {
    let id: String
    let text: String
    let streaming: Bool
    let done: Bool
    let theme: Splash.Theme
    let scale: CGFloat
    @State private var settled = false

    var body: some View {
#if os(macOS)
        if done, MessageText.handles(text), settled || StreamingRevealCenter.shared.pendingSettle(id: id) == nil {
            MessageText(markdown: text, role: .assistant)
                .transition(.identity)
        } else {
            markdown
                .transition(.identity)
                .task(id: done) {
                    guard done, let settle = StreamingRevealCenter.shared.pendingSettle(id: id) else { return }
                    let delay = settle - Date.now.timeIntervalSinceReferenceDate + 0.05
                    if delay > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    }
                    guard !Task.isCancelled else { return }
                    settled = true
                }
        }
#else
        markdown
#endif
    }

    private var markdown: some View {
        Markdown(text)
            .modifier(SelectableText(enabled: done))
            .markdownCodeSyntaxHighlighter(.splash(theme: theme))
            .markdownTheme(MarkdownColours.assistant(scale))
            .streamingReveal(id: id, text: text, streaming: streaming)
    }
}

struct MessageBlock: Identifiable {
    enum Kind {
        case text(String, streaming: Bool)
        case prompts([ChatPrompt])
    }

    let id: String
    let kind: Kind

    static func split(_ message: ChatMessage) -> [MessageBlock] {
        let raw = message.content
        let total = raw.count
        let anchored = message.prompts.enumerated()
            .map { (at: min(max($0.element.anchor ?? total, 0), total), order: $0.offset, prompt: $0.element) }
            .sorted { ($0.at, $0.order) < ($1.at, $1.order) }
        var groups: [(at: Int, prompts: [ChatPrompt])] = []
        for item in anchored {
            if let last = groups.last, last.at == item.at {
                groups[groups.count - 1].prompts.append(item.prompt)
            } else {
                groups.append((item.at, [item.prompt]))
            }
        }
        var blocks: [MessageBlock] = []
        var start = raw.startIndex
        var position = 0
        for group in groups {
            let end = raw.index(start, offsetBy: group.at - position)
            let piece = ChatMessage.split(String(raw[start..<end])).text
            if !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(MessageBlock(id: "\(message.id)-text-\(position)", kind: .text(piece, streaming: false)))
            }
            blocks.append(MessageBlock(id: "\(message.id)-prompts-\(group.at)", kind: .prompts(group.prompts)))
            start = end
            position = group.at
        }
        let tail = ChatMessage.split(String(raw[start...])).text
        let shown = message.done ? tail : StreamingText.settled(tail)
        if !shown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks.append(MessageBlock(id: "\(message.id)-text-\(position)", kind: .text(shown, streaming: !message.done)))
        }
        return blocks
    }
}

struct QueuedCaption: View {
    var text: LocalizedStringKey
    var identifier: String
    var systemImage = "clock"

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .appFont(size: Metrics.type(12))
            Text(text)
                .appFont(size: Metrics.type(13))
        }
        .foregroundStyle(Palette.secondaryText)
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text))
        .accessibilityIdentifier(identifier)
    }
}

struct ThinkingRow: View {
    var label = true

    var body: some View {
        HStack(spacing: 4) {
            ActivityIndicatorView(isVisible: .constant(true), type: .rotatingDots(count: 5))
                .foregroundStyle(Palette.text)
                .scaledFrame(width: Metrics.type(24), height: Metrics.type(24))
                .rotationEffect(.degrees(90))
            if label {
                Text("Thinking…")
                    .appFont(size: Metrics.type(17))
                    .foregroundStyle(Palette.secondaryText)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: label)
        .scaledFrame(height: Metrics.control)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Thinking…"))
    }
}

private struct SelectableText: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
#if os(macOS)
        if enabled {
            content.textSelection(.enabled)
        } else {
            content
        }
#else
        content
#endif
    }
}

enum StreamingText {
    static func settled(_ text: String) -> String {
        let lineStart = text.lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        let line = text[lineStart...]
        guard isBareMarker(line) else { return text }
        var kept = text[..<lineStart]
        while kept.last == "\n" {
            kept.removeLast()
        }
        return String(kept)
    }

    private static func isBareMarker(_ line: Substring) -> Bool {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        guard !trimmed.isEmpty else { return false }
        if trimmed.allSatisfy({ $0 == "#" || $0 == " " }) || trimmed.allSatisfy({ $0 == ">" || $0 == " " }) {
            return true
        }
        let body = trimmed.trimmingCharacters(in: .whitespaces)
        if ["-", "*", "+"].contains(body) {
            return true
        }
        if body.count <= 4, let last = body.last, last == "." || last == ")", body.dropLast().allSatisfy(\.isNumber), body.count > 1 {
            return true
        }
        return false
    }
}
