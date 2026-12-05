import SwiftUI

struct ComposerView<Field: View, Attach: View, Mic: View>: View {
    @Environment(\.textScale) private var scale
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    var canSend: Bool
    var onSend: () -> Void
    var onVoice: (() -> Void)?
    var expandable: Bool
    private let field: Field
    private let attach: Attach
    private let mic: Mic

    init(
        conversationStore: ConversationStore,
        accountStore: AccountStore,
        canSend: Bool,
        onSend: @escaping () -> Void,
        onVoice: (() -> Void)? = nil,
        expandable: Bool = true,
        @ViewBuilder field: () -> Field,
        @ViewBuilder attach: () -> Attach,
        @ViewBuilder mic: () -> Mic
    ) {
        self.conversationStore = conversationStore
        self.accountStore = accountStore
        self.canSend = canSend
        self.onSend = onSend
        self.onVoice = onVoice
        self.expandable = expandable
        self.field = field()
        self.attach = attach()
        self.mic = mic()
    }

    private var control: CGFloat {
        (Metrics.control * scale).rounded()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !conversationStore.draft.isEmpty {
                AttachmentTrayView(items: conversationStore.draft, onRemove: conversationStore.removeAttachment)
            }

            ComposerLayout(control: control, expandable: expandable) {
                attach
                field
                mic
                sendButton
            }
            .padding(.horizontal, 8)
            .chromeSurface(ComposerShape())
        }
    }

    @ViewBuilder
    private var sendButton: some View {
        if conversationStore.conversationState == .loading {
            Button(action: conversationStore.stopGenerate) {
                PrimaryDisc(systemImage: "stop.fill", enabled: true)
            }
            .buttonStyle(PrimaryDiscStyle())
            .help(Text("Stop"))
            .accessibilityLabel(Text("Stop"))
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
        }
    }
}

struct ComposerLayout: Layout {
    var control: CGFloat
    var expandable: Bool = true
    var spacing: CGFloat = 4

    private func height(of field: LayoutSubview, width: CGFloat) -> CGFloat {
        field.sizeThatFits(ProposedViewSize(width: max(width, 1), height: nil)).height
    }

    private func compactFieldWidth(_ width: CGFloat) -> CGFloat {
        max(width - control * 3 - spacing * 3 - 8, 1)
    }

    private func expanded(_ field: LayoutSubview, width: CGFloat) -> Bool {
        expandable && height(of: field, width: compactFieldWidth(width)) > control * 0.7
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let minimum = control * 4 + spacing * 3
        guard subviews.count == 4, let width = proposal.width, width.isFinite, width >= minimum else {
            let width = proposal.width.map { $0.isFinite ? max($0, minimum) : $0 } ?? minimum
            return CGSize(width: width, height: control)
        }
        guard expanded(subviews[1], width: width) else {
            return CGSize(width: width, height: control)
        }
        return CGSize(width: width, height: 12 + height(of: subviews[1], width: width - 16) + 4 + control)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        let attach = subviews[0], field = subviews[1], mic = subviews[2], send = subviews[3]
        let square = ProposedViewSize(width: control, height: control)
        let rowY = bounds.maxY - control
        attach.place(at: CGPoint(x: bounds.minX, y: rowY), proposal: square)
        mic.place(at: CGPoint(x: bounds.maxX - control * 2 - spacing, y: rowY), proposal: square)
        send.place(at: CGPoint(x: bounds.maxX - control, y: rowY), proposal: square)
        if expandable && bounds.height > control + 1 {
            let width = max(bounds.width - 16, 1)
            field.place(
                at: CGPoint(x: bounds.minX + 8, y: bounds.minY + 12),
                proposal: ProposedViewSize(width: width, height: height(of: field, width: width))
            )
        } else {
            let width = compactFieldWidth(bounds.width)
            let fieldHeight = min(height(of: field, width: width), control)
            field.place(
                at: CGPoint(x: bounds.minX + control + spacing + 4, y: bounds.midY - fieldHeight / 2),
                proposal: ProposedViewSize(width: width, height: fieldHeight)
            )
        }
    }
}

struct PrimaryDisc: View {
    var systemImage: String
    var enabled: Bool

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: Metrics.type(16), weight: .semibold)
            .foregroundStyle(enabled ? Palette.onPrimary : Palette.text.opacity(0.38))
            .scaledFrame(width: Metrics.type(32), height: Metrics.type(32))
            .background(Circle().fill(enabled ? Palette.primary : Palette.text.opacity(0.10)))
            .scaledFrame(width: Metrics.control, height: Metrics.control)
            .contentShape(Rectangle())
    }
}

struct PrimaryDiscStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
    }
}

struct ComposerIcon: View {
    var systemImage: String
    var color: Color = Palette.secondaryText

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: Metrics.type(24))
            .foregroundStyle(color)
            .scaledFrame(width: Metrics.control, height: Metrics.control)
            .contentShape(Rectangle())
    }
}

enum ComposerPrompt {
    static var text: Text {
        Text("Ask AK.AI").foregroundStyle(Palette.secondaryText.opacity(0.5))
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
