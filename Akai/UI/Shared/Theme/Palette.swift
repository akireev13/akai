import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Palette {
    static let background = dynamic(0xF8FAFC, 0x0D1119)
    static let container = dynamic(0xF1F5F9, 0x161E2C)
    static let containerHighest = dynamic(0xE8EEF5, 0x202B3C)
    static let sidebar = dynamic(0xEEF2F7, 0x141C29)
    static let userBubble = containerHighest
    static let control = dynamic(0xE2E8F0, 0x263246)
    static let border = dynamic(0xD9E0EA, 0x2C3749)
    static let divider = dynamic(0xE6EBF2, 0x1F2838)
    static let groupedBackground = dynamic(0xEEF2F7, 0x111826)
    static let groupedRow = dynamic(0xFFFFFF, 0x1B2434)
    static let text = dynamic(0x000000, 0xECECEC)
    static let secondaryText = dynamic(0x6E6E73, 0x98989F)
    static let tertiaryText = dynamic(0x929295, 0x636367)
    static let sectionHeader = dynamic(0x6E6E73, 0x818187)
    static let primary = dynamic(0x000000, 0xECECEC)
    static let onPrimary = dynamic(0xFFFFFF, 0x000000)
    static let accent = primary
    static let accentText = onPrimary
    static let success = dynamic(0x10A37F, 0x10A37F)
    static let warning = dynamic(0xF59E0B, 0xF59E0B)
    static let danger = dynamic(0xE21313, 0xEF4444)
    static let dangerContainer = dynamic(0xE21313, 0xEF4444, lightAlpha: 0.12, darkAlpha: 0.24)
    static let orange = dynamic(0xFF9800, 0xFF9800)
    static let selection = ink(0.08, 0.13)
    static let brand = dynamic(0x88355E, 0xC4669C)
    static let pressed = ink(0.13, 0.19)
    static let treeGuide = ink(0.3, 0.3)
    static let inlineCode = ink(0.07, 0.14)
    static let codeBackground = ink(0.04, 0.09)
    static let monogramTop = dynamic(0x737378, 0x6A6A6F)
    static let monogramBottom = dynamic(0x5A5A5F, 0x4E4E53)
    static let homeTop = dynamic(0x9A416C, 0xA54D7D)
    static let homeBottom = dynamic(0x7A2A52, 0x86385F)

    static func ink(_ light: CGFloat, _ dark: CGFloat) -> Color {
        dynamic(0x000000, 0xECECEC, lightAlpha: light, darkAlpha: dark)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
#if canImport(UIKit)
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
#elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark, alpha: darkAlpha) : NSColor(hex: light, alpha: lightAlpha)
        })
#endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
#elseif canImport(AppKit)
private extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}
#endif

enum Metrics {
    static func type(_ size: CGFloat) -> CGFloat {
        size / CGFloat(TextScale.platformDefault)
    }

    static func sidebar(_ size: CGFloat) -> CGFloat {
        type(size) * (TextScale.isMac ? 14 / 17 : 1)
    }

    static let messageSize = type(17)
    static let userMessageSize = type(17)
    static let composerSize = type(17)
    static let control = type(44)
    static let column: CGFloat = 740
}

struct ChromeSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var shape: AnyShape
    var shadow: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26, macOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content
                    .background(shape.fill(Palette.containerHighest))
                    .overlay(shape.stroke(Palette.border, lineWidth: 0.5))
            }
        }
        .background {
            if shadow && colorScheme == .light {
                ZStack {
                    shape
                        .fill(Color(white: 0, opacity: 24.0 / 255))
                        .padding(2)
                        .blur(radius: 8)
                        .offset(y: 4)
                    shape
                        .fill(Color(white: 0, opacity: 10.0 / 255))
                        .blur(radius: 2)
                        .offset(y: 1)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func chromeSurface(_ shape: some Shape, shadow: Bool = false) -> some View {
        modifier(ChromeSurface(shape: AnyShape(shape), shadow: shadow))
    }
}

struct ComposerShape: Shape {
    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: min(24, rect.height / 2), style: .continuous).path(in: rect)
    }
}

struct ChromeFade: View {
    var edge: VerticalEdge

    var body: some View {
        let alphas: [Double] = edge == .top ? [0.92, 0.72, 0.28, 0] : [0, 0.28, 0.72, 0.92]
        let steps = Array(zip(alphas, [0, 0.3, 0.65, 1]))
        LinearGradient(
            stops: steps.map { Gradient.Stop(color: Palette.background.opacity($0), location: $1) },
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay {
            ThinkingGlow()
                .mask {
                    LinearGradient(stops: steps.map { Gradient.Stop(color: .black.opacity($0), location: $1) }, startPoint: .top, endPoint: .bottom)
                }
        }
        .allowsHitTesting(false)
    }
}

private struct WindowWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var windowWidth: CGFloat {
        get { self[WindowWidthKey.self] }
        set { self[WindowWidthKey.self] = newValue }
    }
}

private struct WindowWidthReader: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.windowWidth, width)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
            } action: { value in
                width = value
            }
    }
}

extension View {
    func tracksWindowWidth() -> some View {
        modifier(WindowWidthReader())
    }

    func fitsWidth() -> some View {
        frame(minWidth: 0, maxWidth: .infinity)
    }
}
