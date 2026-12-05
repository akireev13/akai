import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Palette {
    static let background = dynamic(0xFAF9F5, 0x262624)
    static let sidebar = dynamic(0xF4F2EB, 0x1F1E1D)
    static let surface = dynamic(0xFFFFFF, 0x30302E)
    static let userBubble = dynamic(0xF0EEE6, 0x141413)
    static let control = dynamic(0xF0EEE7, 0x3B3B38)
    static let controlPressed = dynamic(0xE6E3D9, 0x464642)
    static let selection = dynamic(0xEAE7DD, 0x353532)
    static let border = dynamic(0xE3E0D5, 0x46463F)
    static let text = dynamic(0x1F1E1D, 0xF4F3EE)
    static let secondaryText = dynamic(0x6E6C66, 0xA9A69D)
    static let tertiaryText = dynamic(0x9C9990, 0x78766F)
    static let accent = dynamic(0xD97757, 0xD97757)
    static let accentText = dynamic(0xFFFFFF, 0xFFFFFF)
    static let codeBackground = dynamic(0xF3F1EA, 0x1E1E1C)
    static let danger = dynamic(0xB4472F, 0xE5866C)
    static let shadow = Color.black.opacity(0.07)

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
