import SwiftUI

struct ComposerView<Field: View, Attach: View, Mic: View>: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    var canSend: Bool
    var onSend: () -> Void
    var onVoice: (() -> Void)?
    var showsMic: Bool
    var recording: Bool
    private let field: Field
    private let attach: Attach
    private let mic: Mic

    init(
        conversationStore: ConversationStore,
        accountStore: AccountStore,
        canSend: Bool,
        onSend: @escaping () -> Void,
        onVoice: (() -> Void)? = nil,
        showsMic: Bool = true,
        recording: Bool = false,
        @ViewBuilder field: () -> Field,
        @ViewBuilder attach: () -> Attach,
        @ViewBuilder mic: () -> Mic
    ) {
        self.conversationStore = conversationStore
        self.accountStore = accountStore
        self.canSend = canSend
        self.onSend = onSend
        self.onVoice = onVoice
        self.showsMic = showsMic
        self.recording = recording
        self.field = field()
        self.attach = attach()
        self.mic = mic()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !conversationStore.draft.isEmpty || !conversationStore.draftFolders.isEmpty {
                AttachmentTrayView(folders: conversationStore.draftFolders, items: conversationStore.draft, onRemoveFolder: conversationStore.removeFolder, onRemove: conversationStore.removeAttachment)
            }

            VStack(alignment: .leading, spacing: 6) {
                field
                    .padding(EdgeInsets(top: 14, leading: 8, bottom: 0, trailing: 8))

                HStack(spacing: 0) {
                    attach
                    Spacer(minLength: 4)
#if os(macOS)
                    LimitsGauge(accountStore: accountStore)
#endif
                    ModelMenu(conversationStore: conversationStore, accountStore: accountStore)
                    if showsMic && conversationStore.conversationState != .loading {
                        mic
                    }
                    sendButton
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            .chromeSurface(ComposerShape(), shadow: true)
        }
    }

    @ViewBuilder
    private var sendButton: some View {
        if conversationStore.conversationState == .loading {
            HStack(spacing: 4) {
                if canSend && !recording {
                    Button(action: onSend) {
                        SendPill()
                    }
                    .buttonStyle(PrimaryDiscStyle())
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(Text("Send"))
                    .accessibilityLabel(Text("Send"))
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
                }
                Button(action: conversationStore.stopGenerate) {
                    PrimaryDisc(systemImage: "stop.fill", enabled: true)
                }
                .buttonStyle(PrimaryDiscStyle())
                .help(Text("Stop"))
                .accessibilityLabel(Text("Stop"))
            }
            .animation(.easeOut(duration: 0.2), value: canSend)
        } else if recording {
            Color.clear
                .scaledFrame(width: Metrics.control, height: Metrics.control)
        } else if conversationStore.draftIsUploading {
            ProgressView()
                .controlSize(.small)
                .scaledFrame(width: Metrics.control, height: Metrics.control)
        } else if let onVoice, !canSend {
            Button(action: onVoice) {
                PrimaryDisc(systemImage: "waveform", enabled: true)
            }
            .buttonStyle(PrimaryDiscStyle())
            .accessibilityLabel(Text("Voice"))
        } else {
            Button(action: onSend) {
                PrimaryDisc(systemImage: "arrow.up", enabled: canSend)
            }
            .buttonStyle(PrimaryDiscStyle())
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .help(Text("Send"))
            .accessibilityLabel(Text("Send"))
            .accessibilityIdentifier(conversationStore.showsProject ? "project.newchat.send" : "")
        }
    }
}

private struct DiscPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var discPressed: Bool {
        get { self[DiscPressedKey.self] }
        set { self[DiscPressedKey.self] = newValue }
    }
}

struct PrimaryDisc: View {
    @Environment(\.discPressed) private var pressed
    var systemImage: String
    var enabled: Bool

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: Metrics.type(16))
            .foregroundStyle(enabled ? Palette.onPrimary : Palette.text.opacity(0.38))
            .scaledFrame(width: Metrics.type(32), height: Metrics.type(32))
            .background { disc }
            .scaleEffect(pressed ? 0.9 : 1)
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: pressed)
            .scaledFrame(width: Metrics.control, height: Metrics.control)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var disc: some View {
        if enabled {
            Circle()
                .fill(Palette.primary)
                .overlay(Circle().fill(Palette.background.opacity(pressed ? 0.2 : 0)))
        } else if #available(iOS 26, macOS 26, *) {
            Color.clear.glassEffect(.regular, in: Circle())
        }
    }
}

struct SendPill: View {
    @Environment(\.discPressed) private var pressed

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up")
                .appFont(size: Metrics.type(15), weight: .semibold)
                .foregroundStyle(Palette.primary)
            Text("Send")
                .appFont(size: Metrics.type(13), weight: .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .scaledFrame(height: Metrics.type(30))
        .background(Palette.primary.opacity(pressed ? 0.18 : 0.1), in: Capsule())
        .overlay(Capsule().stroke(Palette.primary.opacity(0.4), lineWidth: 1))
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: pressed)
        .scaledFrame(height: Metrics.control)
        .contentShape(Rectangle())
    }
}

struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
    }
}

struct PrimaryDiscStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.discPressed, configuration.isPressed)
    }
}

struct ComposerIcon: View {
    var systemImage: String
    var color: Color = Palette.secondaryText
    var trailingInset: CGFloat? = nil

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: Metrics.type(24))
            .foregroundStyle(color)
            .padding(.trailing, trailingInset ?? 0)
            .frame(maxWidth: .infinity, alignment: trailingInset == nil ? .center : .trailing)
            .scaledFrame(width: Metrics.control, height: Metrics.control)
            .contentShape(Rectangle())
    }
}

enum ComposerPrompt {
    static var text: Text {
        Text("Ask AK.AI").foregroundStyle(Palette.secondaryText.opacity(0.5))
    }

    static var project: Text {
        Text("New chat in this project").foregroundStyle(Palette.secondaryText.opacity(0.5))
    }
}

struct ToolbarGlyph: View {
    var systemImage: String

    static var size: CGFloat {
        if #available(iOS 26, macOS 26, *) {
            return 17
        }
        return 24
    }

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: Metrics.type(Self.size))
            .foregroundStyle(Palette.text)
            .scaledFrame(width: Metrics.control, height: Metrics.control)
            .contentShape(Rectangle())
    }
}
