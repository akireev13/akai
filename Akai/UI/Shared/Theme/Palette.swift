import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Palette {
    static let background = dynamic(0xFFFFFF, 0x000000)
    static let container = dynamic(0xFAFAFA, 0x0A0A0A)
    static let window = dynamic(0xF7F7F7, 0x0A0A0A)
    static let sidebar = dynamic(0xF4F4F4, 0x000000)
    static let card = dynamic(0xF4F4F4, 0x141414)
    static let muted = dynamic(0xF4F4F4, 0x1A1A1A)
    static let popover = dynamic(0xFFFFFF, 0x1A1A1A)
    static let surface = dynamic(0xFFFFFF, 0x1A1A1A)
    static let userBubble = dynamic(0xF4F4F4, 0x1A1A1A)
    static let control = dynamic(0xECECEC, 0x232323)
    static let controlPressed = dynamic(0xE2E2E2, 0x2C2C2C)
    static let selection = dynamic(0xEDEDED, 0x181818)
    static let hover = dynamic(0xF2F2F2, 0x0C0C0C)
    static let border = dynamic(0xE5E5E5, 0x1E1E1E)
    static let text = dynamic(0x000000, 0xECECEC)
    static let secondaryText = dynamic(0x6E6E73, 0x98989F)
    static let tertiaryText = dynamic(0x929295, 0x636367)
    static let primary = dynamic(0x000000, 0xECECEC)
    static let onPrimary = dynamic(0xFFFFFF, 0x000000)
    static let accent = primary
    static let accentText = onPrimary
    static let success = dynamic(0x10A37F, 0x10A37F)
    static let warning = dynamic(0xF59E0B, 0xF59E0B)
    static let codeBackground = dynamic(0xF4F4F4, 0x1A1A1A)
    static let codeBorder = dynamic(0xE5E5E5, 0x1E1E1E)
    static let danger = dynamic(0xE21313, 0xEF4444)
    static let shadow = Color.black.opacity(0.08)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
#if canImport(UIKit)
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
#elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
#endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#elseif canImport(AppKit)
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

enum Metrics {
#if os(macOS)
    static let messageSize: CGFloat = 15
    static let userMessageSize: CGFloat = 14
    static let composerSize: CGFloat = 14
    static let column: CGFloat = 740
#else
    static let messageSize: CGFloat = 17
    static let userMessageSize: CGFloat = 16
    static let composerSize: CGFloat = 16
    static let column: CGFloat = 740
#endif
}

struct CircleIconButtonStyle: ButtonStyle {
    var fill: Color = Palette.control
    var foreground: Color = Palette.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(Circle().fill(configuration.isPressed ? Palette.controlPressed : fill))
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct FloatingBarBackground: ViewModifier {
    var shape: AnyShape = AnyShape(Capsule())

    func body(content: Content) -> some View {
        content
            .background(shape.fill(Palette.surface))
            .overlay(shape.stroke(Palette.border.opacity(0.6), lineWidth: 0.5))
            .shadow(color: Palette.shadow, radius: 10, x: 0, y: 3)
    }
}

extension View {
    func floatingBar(_ shape: some Shape) -> some View {
        modifier(FloatingBarBackground(shape: AnyShape(shape)))
    }
}
