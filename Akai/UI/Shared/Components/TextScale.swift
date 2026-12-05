import SwiftUI

enum TextScale {
    static let storageKey = "textScale"
    static let steps: [Double] = [0.9, 1.0, 1.15, 1.3, 1.5]

    static var isMac: Bool {
#if os(macOS)
        return true
#else
        return ProcessInfo.processInfo.isiOSAppOnMac
#endif
    }

    static var platformDefault: Double {
        isMac ? 1.15 : 1.0
    }

    static var bodySize: CGFloat {
#if os(macOS)
        return 13
#else
        return 17
#endif
    }

    static func size(of style: Font.TextStyle) -> CGFloat {
#if os(macOS)
        switch style {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline, .body: return 13
        case .callout: return 12
        case .subheadline: return 11
        case .footnote: return 10
        case .caption, .caption2: return 10
        @unknown default: return 13
        }
#else
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
#endif
    }

    static func dynamicFactor(_ size: DynamicTypeSize) -> Double {
        if isMac {
            return 1
        }
        switch size {
        case .xSmall: return 14.0 / 17
        case .small: return 15.0 / 17
        case .medium: return 16.0 / 17
        case .large: return 1
        case .xLarge: return 19.0 / 17
        case .xxLarge: return 21.0 / 17
        case .xxxLarge: return 23.0 / 17
        case .accessibility1: return 28.0 / 17
        case .accessibility2: return 33.0 / 17
        default: return 2
        }
    }
}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

private struct AppFont: ViewModifier {
    @Environment(\.textScale) private var scale
    let size: CGFloat
    let weight: Font.Weight?
    let design: Font.Design?

    func body(content: Content) -> some View {
        content.font(.system(size: (size * scale * 2).rounded() / 2, weight: weight, design: design))
    }
}

private struct AppTextScale: ViewModifier {
    @AppStorage(TextScale.storageKey) private var stored: Double = TextScale.platformDefault
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let scale = CGFloat(stored * TextScale.dynamicFactor(dynamicTypeSize))
        content
            .environment(\.textScale, scale)
            .font(.system(size: (TextScale.bodySize * scale).rounded()))
#if os(macOS)
            .controlSize(stored >= 1.3 ? .extraLarge : stored >= 1.1 ? .large : .regular)
#endif
    }
}

extension View {
    func appFont(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> some View {
        modifier(AppFont(size: size, weight: weight, design: design))
    }

    func appFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        modifier(AppFont(size: TextScale.size(of: style), weight: weight ?? (style == .headline ? .semibold : nil), design: nil))
    }

    func appTextScale() -> some View {
        modifier(AppTextScale())
    }
}

private struct ScaledFrame: ViewModifier {
    @Environment(\.textScale) private var scale
    let width: CGFloat?
    let height: CGFloat?
    let minHeight: CGFloat?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let minHeight {
            content.frame(minHeight: (minHeight * scale).rounded())
        } else {
            content.frame(width: width.map { ($0 * scale).rounded() }, height: height.map { ($0 * scale).rounded() })
        }
    }
}

extension View {
    func scaledFrame(width: CGFloat? = nil, height: CGFloat? = nil) -> some View {
        modifier(ScaledFrame(width: width, height: height, minHeight: nil))
    }

    func scaledFrame(minHeight: CGFloat) -> some View {
        modifier(ScaledFrame(width: nil, height: nil, minHeight: minHeight))
    }
}
