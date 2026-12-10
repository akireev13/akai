import SwiftUI

extension Palette {
    static let glow = dynamic(0x88355E, 0xC4669C, lightAlpha: 0.5, darkAlpha: 0.65)
}

struct GlowField: Equatable {
    var on = false
    var window: CGRect = .zero
    var panel: CGRect?
}

private struct GlowFieldKey: EnvironmentKey {
    static let defaultValue = GlowField()
}

extension EnvironmentValues {
    var glowField: GlowField {
        get { self[GlowFieldKey.self] }
        set { self[GlowFieldKey.self] = newValue }
    }
}

enum Glow {
    static let lap: Double = 3
    static let reach: CGFloat = 30
    static let depth: CGFloat = 120
    static let spread = 0.7
    static let ambient = 0.08
    static let catchLight = 0.15
    static let lift: CGFloat = 3
    static let columnRadius: CGFloat = 18

    static func angle(at date: Date, still: Bool) -> Double {
        guard !still else { return -.pi / 2 }
        return -.pi / 2 + 2 * .pi * date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: lap) / lap
    }

    static func panel(_ column: CGRect, in window: CGRect) -> CGRect {
        let margin = max(column.minX - window.minX, 0)
        return CGRect(x: column.minX, y: window.minY + margin, width: column.width, height: max(window.height - 2 * margin, 0))
    }

    static func cast(at angle: Double, length: CGFloat) -> CGSize {
        CGSize(width: -cos(angle) * length, height: -sin(angle) * length)
    }

    static let band: [Gradient.Stop] = [CGFloat(0), 10, 20, 30, 45, 60, 80, 100, 120].map { distance in
        let strength: Double = distance < depth ? exp(Double(-distance / reach)) : 0
        return Gradient.Stop(color: Palette.glow.opacity(strength), location: distance / depth)
    }

    static let spot: [Gradient.Stop] = (0...36).map { index in
        let location = Double(index) / 36
        let offset = (location <= 0.5 ? location : location - 1) * 2 * .pi
        return Gradient.Stop(color: .black.opacity(ambient + (1 - ambient) * exp(-pow(offset / spread, 2))), location: location)
    }
}

struct ThinkingGlow: View {
    @Environment(\.glowField) private var glow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            let window = glow.window
            TimelineView(.animation(paused: !glow.on || reduceMotion)) { context in
                band
                    .mask { spot(Glow.angle(at: context.date, still: reduceMotion), size: window.size) }
                    .frame(width: window.width, height: window.height)
                    .offset(x: window.minX - frame.minX, y: window.minY - frame.minY)
            }
        }
        .clipped()
        .opacity(glow.on ? 1 : 0)
        .animation(.easeInOut(duration: 0.6), value: glow.on)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var band: some View {
        ZStack {
            edge(from: .top, to: .bottom, alignment: .top)
            edge(from: .bottom, to: .top, alignment: .bottom)
            edge(from: .leading, to: .trailing, alignment: .leading)
            edge(from: .trailing, to: .leading, alignment: .trailing)
        }
    }

    private func edge(from start: UnitPoint, to end: UnitPoint, alignment: Alignment) -> some View {
        let vertical = start == .top || start == .bottom
        return LinearGradient(stops: Glow.band, startPoint: start, endPoint: end)
            .frame(width: vertical ? nil : Glow.depth, height: vertical ? Glow.depth : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    private func spot(_ angle: Double, size: CGSize) -> some View {
        AngularGradient(stops: Glow.spot, center: .center, angle: .radians(angle))
            .frame(width: 100, height: 100)
            .scaleEffect(x: max(size.width, 1) / 100, y: max(size.height, 1) / 100)
            .frame(width: size.width, height: size.height)
    }
}

struct ThinkingGlowHost: ViewModifier {
    var on: Bool
    var window: CGRect?
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .overlay {
                ThinkingGlow()
                    .opacity(Glow.catchLight)
                    .ignoresSafeArea()
            }
            .background {
                ZStack {
                    Palette.background
                    ThinkingGlow()
                }
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { value in
                    frame = value
                }
            }
            .environment(\.glowField, GlowField(on: on, window: window ?? frame))
    }
}

struct GlowMargins: View {
    var field: GlowField

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            if let panel = field.panel?.offsetBy(dx: -frame.minX, dy: -frame.minY) {
                ZStack {
                    Palette.background
                    ThinkingGlow()
                    ThinkingGlow()
                        .opacity(Glow.catchLight)
                }
                .mask { cutout(panel, from: CGRect(origin: .zero, size: proxy.size)) }
            }
        }
        .opacity(field.on ? 1 : 0)
        .animation(.easeInOut(duration: 0.6), value: field.on)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .environment(\.glowField, field)
    }

    private func cutout(_ panel: CGRect, from area: CGRect) -> some View {
        Path { path in
            path.addRect(area)
            path.addRoundedRect(in: panel, cornerSize: CGSize(width: Glow.columnRadius, height: Glow.columnRadius), style: .continuous)
        }
        .fill(style: FillStyle(eoFill: true))
    }
}

struct PaperShadow: ViewModifier {
    @Environment(\.glowField) private var glow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !glow.on || reduceMotion)) { context in
            let offset = glow.on ? Glow.cast(at: Glow.angle(at: context.date, still: reduceMotion), length: Glow.lift) : CGSize(width: 0, height: Zones.shadowY)
            content
                .shadow(color: Palette.paperShadow, radius: Zones.shadowRadius, x: offset.width, y: offset.height)
                .animation(.easeInOut(duration: 0.6), value: glow.on)
        }
    }
}

extension View {
    func thinkingGlow(_ on: Bool, window: CGRect? = nil) -> some View {
        modifier(ThinkingGlowHost(on: on, window: window))
    }
}
