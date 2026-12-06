import SwiftUI

enum ConnectionsLook {
    static let page = Palette.dynamic(0xF4F4F4, 0x000000)
    static let card = Palette.dynamic(0xFFFFFF, 0x141414)
    static let sectionGap: CGFloat = 24
    static let maxWidth: CGFloat = 640
    static let pageInset: CGFloat = 16
    static let pageTop: CGFloat = 8
    static let pageBottom: CGFloat = 24
    static let headerInset: CGFloat = 4
    static let headerGap: CGFloat = 8
    static let footerGap: CGFloat = 4
    static let rowInset: CGFloat = 16
    static let rowVertical: CGFloat = 8
    static let rowHeight = Metrics.type(48)
    static let glyphBox = Metrics.type(40)
    static let glyphGap: CGFloat = 12
    static let glyph = Metrics.type(20)
    static let titleSize = Metrics.type(16)
    static let smallSize = Metrics.type(13)
    static let trailingGap: CGFloat = 8
    static let menuBox = Metrics.type(40)

    static var nativeIOS26: Bool {
#if os(iOS)
        if #available(iOS 26, *) {
            return true
        }
#endif
        return false
    }

    static var radius: CGFloat {
        nativeIOS26 ? 26 : 12
    }

    static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    static var separator: Color {
        nativeIOS26
            ? Palette.dynamic(0x3C3C43, 0x545458, lightAlpha: 0.12, darkAlpha: 0.5)
            : Palette.dynamic(0x3C3C43, 0x545458, lightAlpha: 0.29, darkAlpha: 0.6)
    }
}

struct ConnectionsSection<Accessory: View, Content: View>: View {
    let title: Text?
    let footer: Text?
    let card: Color
    let accessory: Accessory
    let content: Content

    init(title: Text? = nil, footer: Text? = nil, card: Color = ConnectionsLook.card, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.card = card
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(alignment: .center, spacing: ConnectionsLook.headerGap) {
                    title
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)

                    accessory
                }
                .padding(.horizontal, ConnectionsLook.headerInset)
                .padding(.bottom, ConnectionsLook.headerGap)
            }

            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity)
            .background(card, in: ConnectionsLook.shape)
            .clipShape(ConnectionsLook.shape)

            if let footer {
                footer
                    .appFont(size: ConnectionsLook.smallSize)
                    .foregroundStyle(Palette.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ConnectionsLook.headerInset)
                    .padding(.top, ConnectionsLook.footerGap)
            }
        }
    }
}

extension ConnectionsSection where Accessory == EmptyView {
    init(title: Text? = nil, footer: Text? = nil, card: Color = ConnectionsLook.card, @ViewBuilder content: () -> Content) {
        self.init(title: title, footer: footer, card: card, accessory: { EmptyView() }, content: content)
    }
}

struct ConnectionsSeparator: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(ConnectionsLook.separator)
            .frame(height: ConnectionsLook.nativeIOS26 ? 1 : 1 / max(displayScale, 1))
            .padding(.leading, ConnectionsLook.rowInset)
            .padding(.trailing, ConnectionsLook.nativeIOS26 ? ConnectionsLook.rowInset : 0)
            .accessibilityHidden(true)
    }
}

struct ConnectionsRowFrame<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 0) {
            content
        }
        .padding(.horizontal, ConnectionsLook.rowInset)
        .padding(.vertical, ConnectionsLook.rowVertical)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaledFrame(minHeight: ConnectionsLook.rowHeight)
        .contentShape(Rectangle())
    }
}

struct ConnectionsGlyph: View {
    var systemImage: String
    var color: Color = Palette.secondaryText

    var body: some View {
        Image(systemName: systemImage)
            .appFont(size: ConnectionsLook.glyph)
            .foregroundStyle(color)
            .scaledFrame(width: ConnectionsLook.glyphBox)
            .padding(.trailing, ConnectionsLook.glyphGap)
            .accessibilityHidden(true)
    }
}

struct ConnectionsTexts: View {
    var title: Text
    var subtitle: Text?
    var titleColor: Color = Palette.text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .appFont(size: ConnectionsLook.titleSize)
                .foregroundStyle(titleColor)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle {
                subtitle
                    .appFont(size: ConnectionsLook.smallSize)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ConnectionsCapsule: View {
    @Environment(\.discPressed) private var pressed
    var title: Text
    var prominent: Bool = true

    var body: some View {
        title
            .appFont(size: Metrics.type(14), weight: .semibold)
            .foregroundStyle(prominent ? Palette.onPrimary : Palette.text)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                Capsule()
                    .fill(prominent ? Palette.primary : Palette.control)
                    .overlay(Capsule().fill(Palette.background.opacity(pressed ? 0.2 : 0)))
            }
            .scaleEffect(pressed ? 0.95 : 1)
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: pressed)
            .contentShape(Capsule())
    }
}

struct ConnectionsPending: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .scaledFrame(width: Metrics.type(18), height: Metrics.type(18))
    }
}

struct ConnectionsMessageCard<Actions: View>: View {
    enum Tone {
        case failure
        case success
    }

    var tone: Tone
    var message: String
    var detail: String?
    let actions: Actions

    init(tone: Tone, message: String, detail: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.tone = tone
        self.message = message
        self.detail = detail
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: tone == .failure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .appFont(size: ConnectionsLook.glyph)
                .foregroundStyle(tone == .failure ? Palette.danger : Palette.success)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: message)
                    .appFont(size: Metrics.type(15))
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            actions
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ConnectionsLook.card, in: ConnectionsLook.shape)
    }
}

enum ConnectionsBrowser {
    @MainActor
    static func open(_ url: URL) {
#if os(iOS)
        UIApplication.shared.open(url)
#elseif os(macOS)
        NSWorkspace.shared.open(url)
#endif
    }
}
