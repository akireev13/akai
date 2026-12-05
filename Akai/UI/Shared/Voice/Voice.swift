//
//  Voice.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 26/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

enum VoiceMode {
    static let enabled = true
}

@MainActor
protocol VoiceScreenModel: AnyObject {
    var phase: VoiceSession.Phase { get }
    var isMuted: Bool { get }
    var inputLevel: Float { get }
    var outputLevel: Float { get }
    var transcript: String { get }
    var caption: String { get }
    var errorMessage: String? { get }
    var isActive: Bool { get }
    func toggleMute()
    func interrupt(preroll: Bool)
    func retry()
}

extension VoiceSession: VoiceScreenModel {}

struct Voice: View {
    var conversationStore: ConversationStore
    var appStore: AppStore
    @State private var session: VoiceSession
#if DEBUG
    @State private var demo: DemoVoiceSession?
#endif

    init(conversationStore: ConversationStore, appStore: AppStore) {
        self.conversationStore = conversationStore
        self.appStore = appStore
        _session = State(initialValue: VoiceSession(conversations: conversationStore))
#if DEBUG
        _demo = State(initialValue: DemoVoiceSession.fromLaunch())
#endif
    }

    var body: some View {
#if DEBUG
        if let demo {
            VoiceScreen(session: demo, onEnd: {})
        } else {
            live
        }
#else
        live
#endif
    }

    private var live: some View {
        VoiceScreen(session: session, onEnd: { end() })
            .task {
                await session.start()
            }
            .onDisappear {
                session.end()
            }
            .onChange(of: session.needsChat) { _, needsChat in
                if needsChat {
                    end()
                }
            }
    }

    private func end() {
        Haptics.shared.mediumTap()
        session.end()
        withAnimation {
            appStore.appState = .chat
        }
    }
}

struct VoiceScreen: View {
    var session: any VoiceScreenModel
    var onEnd: () -> Void

    @AppStorage("voiceCaptions") private var captions = false
    @Environment(\.textScale) private var textScale
    @State private var spokenHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            topBar

            if let error = session.errorMessage {
                Text(error)
                    .appFont(size: Metrics.type(16))
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.dangerContainer))
                    .padding(.horizontal, 16)
                    .frame(maxWidth: Metrics.column)
                    .transition(.opacity)
            }

            GeometryReader { proxy in
                stage(proxy.size)
            }

            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .animation(.easeOut(duration: 0.2), value: session.errorMessage)
        .animation(.easeInOut(duration: 0.35), value: captions)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button {
                captions.toggle()
            } label: {
                ToolbarGlyph(systemImage: captions ? "captions.bubble.fill" : "captions.bubble")
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Captions"))
            .accessibilityAddTraits(captions ? .isSelected : [])
            .help(Text("Captions"))
        }
        .padding(.horizontal, 8)
        .scaledFrame(height: Metrics.control)
    }

    private func stage(_ size: CGSize) -> some View {
        let diameter = Self.orbDiameter(size, captions: captions)
        let top = captions ? max((size.height - diameter) * 0.16, 8) : max(size.height * 0.46 - diameter / 2, 0)
        let room = max(size.height - top - diameter - 40, 0)
        return VStack(spacing: 32) {
            VoiceOrb(phase: session.phase, muted: session.isMuted, inputLevel: session.inputLevel, outputLevel: session.outputLevel)
                .frame(width: diameter, height: diameter)
                .accessibilityElement()
                .accessibilityLabel(Text(phaseLabel))

            if captions {
                spokenView(maxHeight: room)
                    .frame(maxWidth: min(size.width - 48, 560))
                    .opacity(spokenText.isEmpty ? 0 : 1)
                    .transition(.opacity)
            }
        }
        .padding(.top, top)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    static func orbDiameter(_ size: CGSize, captions: Bool) -> CGFloat {
        let byHeight = size.height * (captions ? 0.42 : 0.62)
        return max(min(size.width * 0.44, byHeight, 240), 64)
    }

    private func spokenView(maxHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(spokenText)
                    .appFont(size: Metrics.type(17))
                    .lineSpacing(Metrics.type(17) * textScale * 0.257)
                    .foregroundStyle(Palette.ink(0.82, 0.82))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .id(Self.spokenEnd)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.height
                    } action: { height in
                        spokenHeight = height
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.bottom)
            .frame(height: min(spokenHeight, maxHeight))
            .onChange(of: spokenText) {
                proxy.scrollTo(Self.spokenEnd, anchor: .bottom)
            }
        }
    }

    private static let spokenEnd = "spokenEnd"

    private var controls: some View {
        HStack(spacing: 12) {
            VoiceCircleButton(
                systemImage: session.isMuted ? "mic.slash.fill" : "mic.fill",
                label: session.isMuted ? String(localized: "Unmute") : String(localized: "Mute"),
                active: session.isMuted,
                action: { session.toggleMute() }
            )
            .disabled(session.phase == .starting)
            .opacity(session.phase == .starting ? 0.4 : 1)

            Text(hint)
                .appFont(size: Metrics.type(13))
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.2), value: hint)

            VoiceCircleButton(systemImage: "xmark", label: String(localized: "End"), active: false, action: onEnd)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 480)
        .padding(.top, 12)
        .padding(.bottom, Self.bottomInset)
    }

    private static var bottomInset: CGFloat {
#if os(iOS)
        return 16
#else
        return 24
#endif
    }

    private func tap() {
        if session.phase == .failed {
            session.retry()
        } else if session.isActive {
            Haptics.shared.mediumTap()
            session.interrupt(preroll: false)
        }
    }

    private var hint: String {
        switch session.phase {
        case .starting:
            return String(localized: "Connecting…")
        case .listening:
            return session.isMuted ? String(localized: "Muted") : ""
        case .transcribing:
            return ""
        case .thinking, .speaking:
            return String(localized: "Tap to interrupt")
        case .failed:
            return String(localized: "Tap to try again")
        }
    }

    private var phaseLabel: String {
        switch session.phase {
        case .starting:
            return String(localized: "Connecting…")
        case .listening:
            return session.isMuted ? String(localized: "Muted") : String(localized: "Listening…")
        case .transcribing:
            return String(localized: "Transcribing…")
        case .thinking:
            return String(localized: "Thinking…")
        case .speaking:
            return String(localized: "Speaking…")
        case .failed:
            return String(localized: "Tap to try again")
        }
    }

    private var spokenText: String {
        switch session.phase {
        case .speaking:
            return session.caption
        case .listening, .transcribing, .thinking:
            return session.transcript
        default:
            return ""
        }
    }
}

struct VoiceCircleButton: View {
    var systemImage: String
    var label: String
    var active: Bool
    var action: () -> Void

    static let fill = Palette.dynamic(0xF3F3F3, 0x262626)

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .appFont(size: Metrics.type(20), weight: .semibold)
                .foregroundStyle(active ? Palette.onPrimary : Palette.text)
                .scaledFrame(width: Metrics.type(56), height: Metrics.type(56))
                .background(Circle().fill(active ? Palette.primary : Self.fill))
                .contentShape(Circle())
                .animation(.easeOut(duration: 0.15), value: active)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }
}
