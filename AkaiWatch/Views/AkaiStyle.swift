import SwiftUI

enum AkaiPalette {
    static let blue = Color(akaiHex: "4285f4")
    static let violet = Color(akaiHex: "9b72cb")
    static let rose = Color(akaiHex: "d96570")
    static let colors: [Color] = [blue, violet, rose]

    static var horizontal: LinearGradient {
        LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    static var diagonal: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var homeBackground: LinearGradient {
        LinearGradient(colors: [violet.opacity(0.55), blue.opacity(0.22), Color.black], startPoint: .top, endPoint: .bottom)
    }

    static var chatBackground: LinearGradient {
        LinearGradient(colors: [violet.opacity(0.3), Color.black], startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    init(akaiHex hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let value = UInt64(digits, radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct AkaiGradientText: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(AkaiPalette.horizontal)
    }
}

extension View {
    func akaiGradient() -> some View {
        modifier(AkaiGradientText())
    }
}

struct AkaiMark: View {
    var size: CGFloat = 18

    var body: some View {
        Image("akai-mark")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
