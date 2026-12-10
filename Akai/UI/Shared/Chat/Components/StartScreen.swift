import SwiftUI

extension Palette {
    static let engraving = dynamic(0x722552, 0xC4669C)
    static let wordmark = dynamic(0x151A29, 0xECECEC)
    static let logoGlow = dynamic(0x722552, 0xC4669C, lightAlpha: 0.1, darkAlpha: 0.16)
}

struct StartScreen: View {
    var name: String
    @State private var appeared = false

    private var greeting: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "Hello") : String(localized: "Hello, \(name)")
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 560
            let lift = max(proxy.size.height, 0) * 0.04
            let room: CGFloat = max((proxy.size.height * 0.92 - 120) / 1.07, 72)
            let logo: CGFloat = min(wide ? 150 : 120, room)
            ScrollView {
                VStack(spacing: logo < 120 ? 18 : (wide ? 28 : 22)) {
                    StartLogo(size: logo)
                    Text(verbatim: greeting)
                        .appFont(size: Metrics.type(28), weight: .bold)
                        .tracking(0.38)
                        .foregroundStyle(Palette.text)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: max(proxy.size.height - lift * 2, 0))
                .padding(.bottom, lift * 2)
                .opacity(appeared ? 1 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.26)) {
                appeared = true
            }
        }
    }
}

struct StartLogo: View {
    var size: CGFloat

    private var letterSize: CGFloat {
        max(size * 0.12, 17)
    }

    private var spacing: CGFloat {
        letterSize * 0.42
    }

    var body: some View {
        VStack(spacing: size * 0.07) {
            Image("akai-logo")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .background {
                    RadialGradient(stops: [
                        .init(color: Palette.logoGlow, location: 0),
                        .init(color: Palette.logoGlow.opacity(0.45), location: 0.3),
                        .init(color: Palette.logoGlow.opacity(0.12), location: 0.62),
                        .init(color: Palette.logoGlow.opacity(0), location: 1),
                    ], center: .center, startRadius: 0, endRadius: size * 1.1)
                    .frame(width: size * 2.2, height: size * 2.2)
                    .allowsHitTesting(false)
                }
            HStack(spacing: letterSize * 1.1) {
                rule(from: .leading, to: .trailing)
                HStack(spacing: spacing) {
                    letter("A")
                    letter("K")
                    Circle()
                        .fill(Palette.engraving)
                        .frame(width: letterSize * 0.17, height: letterSize * 0.17)
                    letter("A")
                    letter("I")
                }
                rule(from: .trailing, to: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "AK.AI"))
    }

    private func letter(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: letterSize, weight: .semibold))
            .foregroundStyle(Palette.wordmark)
    }

    private func rule(from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(colors: [Palette.engraving.opacity(0), Palette.engraving.opacity(0.55)], startPoint: start, endPoint: end)
            .frame(width: size * 0.34, height: 1)
    }
}
