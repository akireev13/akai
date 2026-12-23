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

#if DEBUG
enum ScrollLog {
    static let enabled = UserDefaults.standard.bool(forKey: "AkaiScrollLog")
    private static let start = Date()

    static func note(_ text: @autoclosure () -> String) {
        guard enabled else { return }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("probe-scroll.txt")
        let line = String(format: "%8.3f ", Date().timeIntervalSince(start)) + text() + "\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
#endif

struct ChatScrollMark: Equatable {
    var id: String
    var offset: CGFloat
}

final class ChatScrollTracker {
    static let space = "chat.messages"

    var rows: [String: CGRect] = [:]
    private var appearances: [String: Int] = [:]
    var top: CGFloat = 0
    var viewport: CGFloat = 0
    var measured = false
    var touched = false
    var near = true
    var end = true
    var settling = false
    var restoring = false
    var last: ChatScrollMark?
    var pinning = 0

    func capture() {
        guard !restoring else { return }
        last = mark()
    }

    func appeared(_ id: String) {
        appearances[id, default: 0] += 1
    }

    func disappeared(_ id: String) {
        guard let count = appearances[id], count > 1 else {
            appearances[id] = nil
            return
        }
        appearances[id] = count - 1
    }

    func shows(_ id: String) -> Bool {
        appearances[id] != nil
    }

    private func mark() -> ChatScrollMark? {
        guard measured, viewport > 0 else { return nil }
        var pick: (id: String, frame: CGRect)?
        for (id, frame) in rows where frame.maxY > top && shows(id) {
            if pick.map({ abs(frame.minY - top) < abs($0.frame.minY - top) }) ?? true {
                pick = (id, frame)
            }
        }
        guard let pick else { return nil }
        return ChatScrollMark(id: pick.id, offset: top - pick.frame.minY)
    }
}

struct MessageListView: View, Equatable {
    var chatKey: String
    var savedMark: ChatScrollMark?
    var onLeave: (ChatScrollMark?, String) -> Void
    var messages: [ChatMessage]
    var conversationState: ConversationState
    var queued: Set<String> = []
    var joining: Set<String> = []
    @Binding var editMessage: ChatMessage?
    var onAnswer: (ChatPrompt, String) -> Void
    var onRegenerate: (ChatMessage) -> Void
    @State private var messageSelected: ChatMessage?
    @State private var following = true
    @State private var positioned = false
    @State private var restoring = false
    @State private var tracker = ChatScrollTracker()
    @State private var held: String?
    @Environment(\.windowWidth) private var windowWidth
    @StateObject private var speechSynthesizer = SpeechSynthesizer.shared

    static func == (lhs: MessageListView, rhs: MessageListView) -> Bool {
        lhs.chatKey == rhs.chatKey && lhs.messages == rhs.messages && lhs.conversationState == rhs.conversationState && lhs.queued == rhs.queued && lhs.joining == rhs.joining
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

    private var live: String? {
        messages.suffix(4).first { !$0.done }?.id
    }

    private var settled: Int {
        let start = max(0, messages.count - 4)
        return messages[start...].firstIndex { !$0.done || $0.id == held } ?? messages.count
    }

    @ViewBuilder
    private var stack: some View {
        VStack(spacing: 0) {
            LazyVStack(spacing: 0) {
                ForEach(messages[..<settled]) { message in
                    row(message)
                }
            }
            ForEach(messages[settled...]) { message in
                row(message)
            }
        }
    }

#if os(macOS) || os(iOS)
    private var nativeRows: [NativeListRow] {
        let width = windowWidth > 0 ? min(windowWidth * 0.78, 640) : 640
        let lastAssistant = lastAssistantID
        return messages.map { message in
            NativeListRow(
                id: message.id,
                state: NativeRowState(
                    message: message,
                    queued: queued.contains(message.id),
                    joining: joining.contains(message.id),
                    canRegenerate: !message.isWake && message.id == lastAssistant && conversationState != .loading,
                    editing: editMessage?.id == message.id,
                    locked: message.isUser && conversationState == .loading,
                    width: width
                ),
                view: AnyView(nativeRow(message))
            )
        }
    }
#endif

    var body: some View {
        ZStack(alignment: .top) {
#if os(macOS) || os(iOS)
            if NativeMessageList.enabled {
                NativeMessageList(chatKey: chatKey, savedMark: savedMark, onLeave: onLeave, rows: nativeRows)
            } else {
                lazyList
            }
#else
            lazyList
#endif

            ReadingAloudView(onStopTap: stopReadingAloud)
                .frame(maxWidth: 400)
                .showIf(speechSynthesizer.isSpeaking)
                .transition(.asymmetric(
                    insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.7, anchor: .top)),
                    removal: AnyTransition.opacity.combined(with: .scale(scale: 0.7, anchor: .top)))
                )
        }
#if os(iOS) || os(visionOS)
        .sheet(item: $messageSelected) { message in
            SelectTextSheet(text: text(of: message), isUser: message.isUser)
        }
#endif
    }

    private var lazyList: some View {
        ScrollViewReader { scrollViewProxy in
            ScrollView {
                stack
                    .padding(.top, 16)
                    .coordinateSpace(.named(ChatScrollTracker.space))
            }
            .scrollDismissesKeyboard(.interactively)
            .opacity(restoring ? 0 : 1)
            .modifier(FollowTracker(following: $following, tracker: tracker, quiet: live == nil && held == nil, onResize: { stick(scrollViewProxy) }) {
                jumpToLatest(scrollViewProxy)
            })
            .onAppear {
                position(scrollViewProxy)
            }
            .onDisappear {
                let mark = following ? nil : tracker.last
#if DEBUG
                ScrollLog.note("leave \(chatKey) following \(following) top \(tracker.top) viewport \(tracker.viewport) mark \(mark.map { "\($0)" } ?? "none")")
#endif
                onLeave(mark, chatKey)
            }
            .onChange(of: messages.count) { old, new in
#if DEBUG
                ScrollLog.note("count \(old) -> \(new) positioned \(positioned) following \(following)")
#endif
                guard positioned else {
                    position(scrollViewProxy)
                    return
                }
                let sent = messages.suffix(max(0, new - old)).contains { $0.isUser && $0.id.hasPrefix("local-") }
                guard following || sent || new < old else { return }
                following = true
                tracker.pinning += 1
                let turn = tracker.pinning
                let target = messages.last?.id
                withAnimation(nil) {
                    scrollViewProxy.scrollTo(target, anchor: .bottom)
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard following, tracker.pinning == turn else { return }
                    pin(scrollViewProxy, target)
                }
            }
            .onChange(of: live, initial: true) { _, new in
                guard held != nil else {
                    held = new
                    return
                }
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        held = new
                    }
                }
            }
            .onChange(of: streamingProgress) {
                guard following else { return }
                guard !streamingProgress.isEmpty else {
                    pin(scrollViewProxy, messages.last?.id)
                    return
                }
                withAnimation(nil) {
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
        }
    }
}

extension MessageListView {
    private func row(_ message: ChatMessage) -> some View {
        bubble(message)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(ChatScrollTracker.space))
            } action: { frame in
                tracker.rows[message.id] = frame
#if DEBUG
                if ScrollLog.enabled, message.id == messages.last?.id {
                    ScrollLog.note(String(format: "last %@ min=%.1f max=%.1f", message.id, frame.minY, frame.maxY))
                }
#endif
            }
            .onAppear {
                tracker.appeared(message.id)
            }
            .onDisappear {
                tracker.disappeared(message.id)
            }
            .id(message.id)
            .padding(.bottom, message.isUser ? 24 : 16)
    }

#if os(macOS) || os(iOS)
    private func nativeRow(_ message: ChatMessage) -> some View {
        bubble(message)
            .id(message.id)
            .padding(.bottom, message.isUser ? 24 : 16)
    }
#endif

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        let contextMenu = ContextMenu(menuItems: {
            Button(action: { message.isUser ? Clipboard.shared.setString(text(of: message)) : Clipboard.shared.setAnswer(text(of: message)) }) {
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
    }

    private func position(_ proxy: ScrollViewProxy) {
#if DEBUG
        ScrollLog.note("position \(chatKey) messages \(messages.count) mark \(savedMark.map { "\($0)" } ?? "none")")
#endif
        guard !messages.isEmpty else { return }
        positioned = true
        guard let mark = savedMark, messages.contains(where: { $0.id == mark.id }) else {
            following = true
            pin(proxy, messages.last?.id)
            return
        }
        following = false
        restoring = true
        tracker.restoring = true
        proxy.scrollTo(mark.id, anchor: .top)
        Task { @MainActor in
            var anchor = UnitPoint(x: 0.5, y: 0)
            var previous: (y: CGFloat, shown: CGFloat)?
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !tracker.touched, tracker.viewport > 0 else { break }
                guard tracker.shows(mark.id), let frame = tracker.rows[mark.id] else {
                    anchor.y = 0
                    previous = nil
                    proxy.scrollTo(mark.id, anchor: .top)
                    continue
                }
                let shown = tracker.top - frame.minY
                let error = mark.offset - shown
                var slope = frame.height - tracker.viewport
                if let previous, abs(anchor.y - previous.y) > 0.0001, abs(error) < tracker.viewport {
                    let measured = (shown - previous.shown) / (anchor.y - previous.y)
                    if abs(measured) > 1 {
                        slope = measured
                    }
                }
#if DEBUG
                ScrollLog.note("restore error \(error) anchor \(anchor.y) slope \(slope)")
#endif
                guard abs(error) > 0.5, abs(slope) > 1 else { break }
                previous = (anchor.y, shown)
                anchor.y = abs(error) < tracker.viewport ? anchor.y + error / slope : mark.offset / slope
                anchor.y = min(max(anchor.y, -40), 40)
                proxy.scrollTo(mark.id, anchor: anchor)
            }
            tracker.restoring = false
            tracker.capture()
            following = tracker.end
            restoring = false
        }
    }

    private func jumpToLatest(_ proxy: ScrollViewProxy) {
#if DEBUG
        ScrollLog.note("jump \(chatKey)")
#endif
        Haptics.shared.selection()
        following = true
        tracker.pinning += 1
        let turn = tracker.pinning
        let target = messages.last?.id
        withAnimation(nil) {
            proxy.scrollTo(target, anchor: .bottom)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard following, tracker.pinning == turn else { return }
            pin(proxy, target)
        }
    }

    private func pin(_ proxy: ScrollViewProxy, _ target: String?) {
        guard let target else { return }
        tracker.pinning += 1
        let turn = tracker.pinning
        proxy.scrollTo(target, anchor: .bottom)
        Task { @MainActor in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                guard following, tracker.pinning == turn else { return }
                if tracker.shows(target), let frame = tracker.rows[target], tracker.viewport > 0, frame.maxY <= tracker.top + tracker.viewport + 0.5 {
                    continue
                }
#if DEBUG
                ScrollLog.note("pin \(target) frame \(tracker.rows[target].map { "\($0.minY)-\($0.maxY)" } ?? "none") top \(tracker.top) viewport \(tracker.viewport)")
#endif
                proxy.scrollTo(target, anchor: .bottom)
            }
        }
    }

    private func stick(_ proxy: ScrollViewProxy) {
#if DEBUG
        ScrollLog.note("stick top \(tracker.top) viewport \(tracker.viewport)")
#endif
        let target = messages.last?.id
        withAnimation(nil) {
            proxy.scrollTo(target, anchor: .bottom)
        }
    }

    private func settleAtEnd(_ proxy: ScrollViewProxy) {
        let target = messages.last?.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            withAnimation(nil) {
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
    let tracker: ChatScrollTracker
    let quiet: Bool
    let onResize: () -> Void
    let onJump: () -> Void
    @State private var nearBottom = true
    @State private var userScrolled = false
    @State private var resizing: Task<Void, Never>?
    @State private var sticks: [Date] = []

    private struct Position: Equatable {
        static func == (lhs: Position, rhs: Position) -> Bool {
            lhs.near == rhs.near && lhs.end == rhs.end
        }

        var offset: CGFloat
        var top: CGFloat
        var viewport: CGFloat
        var content: CGFloat
        var near: Bool
        var end: Bool
#if DEBUG
        var container: CGFloat = 0
        var insetTop: CGFloat = 0
        var insetBottom: CGFloat = 0
        var visibleMaxY: CGFloat = 0

        var text: String {
            String(format: "offset %.1f top %.1f viewport %.1f content %.1f container %.1f insets %.1f/%.1f visibleMaxY %.1f distance %.1f near %@",
                   offset, top, viewport, content, container, insetTop, insetBottom, visibleMaxY, content - top - viewport, near ? "yes" : "no")
        }
#endif
    }

    private struct Size: Equatable {
        var content: CGFloat
        var viewport: CGFloat
    }

#if DEBUG
    private struct Raw: Equatable {
        var offset: CGFloat = 0
        var content: CGFloat = 0
        var top: CGFloat = 0
        var viewport: CGFloat = 0
    }
#endif

    private var showsJump: Bool {
        !following && !nearBottom
    }

    private func resized() {
        guard following, quiet, !userScrolled, !tracker.restoring else { return }
        resizing?.cancel()
        resizing = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, following, quiet, !userScrolled, !tracker.restoring, !tracker.end else { return }
            let now = Date()
            sticks = sticks.filter { now.timeIntervalSince($0) < 5 }
            guard sticks.count < 3 else {
#if DEBUG
                ScrollLog.note("stick skipped: 3 in 5 s")
#endif
                return
            }
            sticks.append(now)
            onResize()
        }
    }

    private func settle() {
        tracker.capture()
        let near = tracker.near
        if nearBottom != near {
            nearBottom = near
#if DEBUG
            ScrollLog.note("near -> \(near) following \(following)")
#endif
        }
        if tracker.end, !userScrolled, !following, !tracker.restoring {
            following = true
#if DEBUG
            ScrollLog.note("follow: at the end")
#endif
        }
    }

    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            content
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .onScrollGeometryChange(for: Position.self) { geometry in
                    let top = geometry.visibleRect.minY + geometry.contentInsets.top
                    let bottom = geometry.visibleRect.maxY - geometry.contentInsets.bottom
                    var position = Position(
                        offset: geometry.contentOffset.y,
                        top: top,
                        viewport: bottom - top,
                        content: geometry.contentSize.height,
                        near: geometry.contentSize.height - bottom < 120,
                        end: geometry.contentSize.height - bottom < 4
                    )
#if DEBUG
                    if ScrollLog.enabled {
                        position.container = geometry.containerSize.height
                        position.insetTop = geometry.contentInsets.top
                        position.insetBottom = geometry.contentInsets.bottom
                        position.visibleMaxY = geometry.visibleRect.maxY
                    }
#endif
                    tracker.top = position.top
                    tracker.viewport = position.viewport
                    tracker.measured = true
                    tracker.near = position.near
                    tracker.end = position.end
                    return position
                } action: { _, new in
                    guard !tracker.settling, nearBottom != new.near || (new.end && !following && !userScrolled) else { return }
#if DEBUG
                    ScrollLog.note("geometry: \(new.text)")
#endif
                    tracker.settling = true
                    DispatchQueue.main.async {
                        tracker.settling = false
                        settle()
                    }
                }
#if DEBUG
                .onScrollGeometryChange(for: Raw.self) { geometry in
                    guard ScrollLog.enabled else { return Raw() }
                    let top = geometry.visibleRect.minY + geometry.contentInsets.top
                    return Raw(offset: geometry.contentOffset.y, content: geometry.contentSize.height, top: top,
                               viewport: geometry.visibleRect.maxY - geometry.contentInsets.bottom - top)
                } action: { _, new in
                    guard ScrollLog.enabled else { return }
                    ScrollLog.note(String(format: "geo o=%.1f c=%.1f t=%.1f v=%.1f", new.offset, new.content, new.top, new.viewport))
                }
#endif
                .onScrollGeometryChange(for: Size.self) { geometry in
                    Size(
                        content: geometry.contentSize.height.rounded(),
                        viewport: (geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom).rounded()
                    )
                } action: { _, _ in
                    resized()
                }
                .onScrollPhaseChange { _, phase in
#if DEBUG
                    ScrollLog.note("phase \(phase) following \(following) near \(nearBottom)")
#endif
                    switch phase {
                    case .interacting:
                        tracker.touched = true
                        userScrolled = true
                        following = false
                    case .idle:
                        tracker.capture()
                        if userScrolled {
                            userScrolled = false
                            following = tracker.end
                        }
                    default:
                        break
                    }
                }
                .overlay(alignment: .bottom) {
                    ZStack {
                        if showsJump {
                            ScrollToLatestButton(action: onJump)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        }
                    }
                    .offset(y: 20)
                    .animation(.interpolatingSpring(mass: 1, stiffness: 380, damping: 39), value: showsJump)
                }
        } else {
            content
        }
    }
}

struct ScrollToLatestButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down")
                .appFont(size: Metrics.type(16))
                .foregroundStyle(Palette.text)
                .scaledFrame(width: Metrics.type(40), height: Metrics.type(40))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .chromeSurface(Circle(), shadow: true)
        .help(Text("Scroll to bottom"))
        .accessibilityLabel(Text("Scroll to bottom"))
        .accessibilityIdentifier("chat.scrollToBottom")
    }
}
