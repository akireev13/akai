import SwiftUI

struct ComposerView<Field: View, Attach: View, Mic: View>: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    var canSend: Bool
    var onSend: () -> Void
    var onVoice: (() -> Void)?
    private let field: Field
    private let attach: Attach
    private let mic: Mic

    init(
        conversationStore: ConversationStore,
        accountStore: AccountStore,
        canSend: Bool,
        onSend: @escaping () -> Void,
        onVoice: (() -> Void)? = nil,
        @ViewBuilder field: () -> Field,
        @ViewBuilder attach: () -> Attach,
        @ViewBuilder mic: () -> Mic
    ) {
        self.conversationStore = conversationStore
        self.accountStore = accountStore
        self.canSend = canSend
        self.onSend = onSend
        self.onVoice = onVoice
        self.field = field()
        self.attach = attach()
        self.mic = mic()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !conversationStore.draft.isEmpty {
                AttachmentTrayView(items: conversationStore.draft, onRemove: conversationStore.removeAttachment)
            }

            field
                .padding(.horizontal, 4)

            HStack(spacing: 8) {
                attach
                ModelPill(accountStore: accountStore)
                Spacer(minLength: 8)
                mic
                sendButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .floatingBar(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder
    private var sendButton: some View {
        if conversationStore.conversationState == .loading {
            Button(action: conversationStore.stopGenerate) {
                Image(systemName: "stop.fill")
                    .appFont(size: 12, weight: .bold)
                    .scaledFrame(width: 34, height: 34)
            }
            .buttonStyle(CircleIconButtonStyle(fill: Palette.text, foreground: Palette.background))
            .help(Text("Stop"))
            .accessibilityLabel(Text("Stop"))
        } else if conversationStore.draftIsUploading {
            ProgressView()
                .controlSize(.small)
                .scaledFrame(width: 34, height: 34)
        } else if let onVoice, !canSend {
            Button(action: onVoice) {
                Image(systemName: "waveform")
                    .appFont(size: 15, weight: .semibold)
                    .scaledFrame(width: 34, height: 34)
            }
            .buttonStyle(CircleIconButtonStyle(fill: Palette.text, foreground: Palette.background))
            .accessibilityLabel(Text("Voice"))
        } else {
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .appFont(size: 16, weight: .semibold)
                    .scaledFrame(width: 34, height: 34)
            }
            .buttonStyle(CircleIconButtonStyle(fill: canSend ? Palette.accent : Palette.control, foreground: canSend ? Palette.accentText : Palette.tertiaryText))
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .help(Text("Send"))
            .accessibilityLabel(Text("Send"))
        }
    }
}

struct ComposerIcon: View {
    var systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: 16, weight: .medium)
            .foregroundStyle(Palette.text)
            .scaledFrame(width: 34, height: 34)
            .background(Circle().fill(Palette.control))
            .contentShape(Circle())
    }
}
