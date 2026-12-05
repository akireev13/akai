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

struct Voice: View {
    var conversationStore: ConversationStore
    var appStore: AppStore
    @State private var session: VoiceSession

    init(conversationStore: ConversationStore, appStore: AppStore) {
        self.conversationStore = conversationStore
        self.appStore = appStore
        _session = State(initialValue: VoiceSession(conversations: conversationStore))
    }

    var body: some View {
        VoiceScreen(session: session, model: AccountStore.shared.levelTitle, onEnd: { end() })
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
    var session: VoiceSession
    var model: String
    var onEnd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Voice mode")
                .appFont(size: Metrics.type(17), weight: .semibold)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity)
                .frame(height: 44)

            if let error = session.errorMessage {
                Text(error)
                    .appFont(size: Metrics.type(16))
                    .foregroundStyle(Palette.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.danger.opacity(0.12)))
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .transition(.opacity)
            }

            Spacer(minLength: 16)

            VStack(spacing: 0) {
                if !model.isEmpty {
                    Text(model)
                        .appFont(size: Metrics.type(17))
                        .foregroundStyle(Palette.ink(0.7, 0.7))
                }

                TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
                    Text(Self.elapsed(context.date.timeIntervalSince(session.startedAt)))
                        .appFont(size: Metrics.type(13))
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink(0.6, 0.6))
                }
                .padding(.top, 8)

                VoiceOrb(phase: session.phase, muted: session.isMuted, inputLevel: session.inputLevel, outputLevel: session.outputLevel)
                    .padding(.top, 40)

                Text(phaseLabel)
                    .appFont(size: Metrics.type(20), weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .padding(.top, 40)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: phaseLabel)

                Text(spokenText)
                    .appFont(size: Metrics.type(17))
                    .lineSpacing(Metrics.type(17) * 0.16)
                    .foregroundStyle(Palette.ink(0.82, 0.82))
                    .multilineTextAlignment(.center)
                    .lineLimit(7)
                    .truncationMode(.head)
                    .frame(maxHeight: 220)
                    .padding(.top, 24)
                    .opacity(spokenText.isEmpty ? 0 : 1)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: Metrics.column)

            Spacer(minLength: 16)

            controls
                .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .animation(.easeOut(duration: 0.2), value: session.errorMessage)
        .animation(.easeOut(duration: 0.2), value: session.isActive)
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 20) {
            VoiceControl(
                systemImage: session.isMuted ? "mic.slash.fill" : "mic.fill",
                label: session.isMuted ? String(localized: "Unmute") : String(localized: "Mute"),
                tint: session.isMuted ? Palette.warning : Palette.text,
                action: { session.toggleMute() }
            )

            if session.isActive {
                VoiceControl(systemImage: "stop.fill", label: String(localized: "Stop"), tint: Palette.text) {
                    Haptics.shared.mediumTap()
                    session.interrupt()
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            VoiceControl(systemImage: "phone.down.fill", label: String(localized: "End"), tint: .white, fill: Palette.danger, action: { onEnd() })
                .keyboardShortcut(.cancelAction)
        }
    }

    private func tap() {
        if session.phase == .failed {
            session.retry()
        } else if session.isActive {
            Haptics.shared.mediumTap()
            session.interrupt()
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

    private static func elapsed(_ interval: TimeInterval) -> String {
        let seconds = max(Int(interval), 0)
        let hours = seconds / 3600
        let minutes = (seconds / 60) % 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%02d:%02d", minutes, rest)
    }
}

struct VoiceControl: View {
    var systemImage: String
    var label: String
    var tint: Color
    var fill: Color?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .appFont(size: Metrics.type(30))
                    .foregroundStyle(tint)
                    .scaledFrame(width: Metrics.type(62), height: Metrics.type(62))
                    .background {
                        if let fill {
                            Circle().fill(fill)
                        }
                    }
                    .modifier(VoiceControlSurface(glass: fill == nil))
                    .contentShape(Circle())

                Text(label)
                    .appFont(size: Metrics.type(13), weight: .semibold)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }
}

private struct VoiceControlSurface: ViewModifier {
    var glass: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if glass {
            content.chromeSurface(Circle())
        } else {
            content
        }
    }
}
