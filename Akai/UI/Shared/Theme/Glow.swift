import SwiftUI
import QuartzCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Glow {
    static let lap: CFTimeInterval = 3
    static let reach: CGFloat = 30
    static let depth: CGFloat = 120
    static let spread: CGFloat = 0.11
    static let tail: CGFloat = 2.2
    static let ambient: CGFloat = 0.08
    static let frameRate = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 20)

    static func tint(dark: Bool) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        let hex: UInt32 = dark ? 0xC4669C : 0x88355E
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        let alpha: CGFloat = dark ? 0.65 : 0.5
        return (red, green, blue, alpha)
    }

    static func image(along: Int, across: Int, vertical: Bool, dark: Bool, moving: Bool) -> CGImage? {
        let width = vertical ? across : along
        let height = vertical ? along : across
        let color = tint(dark: dark)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let u = (CGFloat(vertical ? row : column) + 0.5) / CGFloat(along)
                let v = (CGFloat(vertical ? column : row) + 0.5) / CGFloat(across)
                let edge = exp(-abs(v - 0.5) * 2 * depth / reach)
                let offset = (u - 0.5) * 2 * tail
                let alpha = color.alpha * edge * (moving ? (1 - ambient) * exp(-offset * offset) : ambient)
                let index = (row * width + column) * 4
                pixels[index] = UInt8((color.red * alpha * 255).rounded())
                pixels[index + 1] = UInt8((color.green * alpha * 255).rounded())
                pixels[index + 2] = UInt8((color.blue * alpha * 255).rounded())
                pixels[index + 3] = UInt8((alpha * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    static func track(start: CGFloat, length: CGFloat, perimeter: CGFloat, origin: CGFloat, overhang: CGFloat) -> [(time: CGFloat, offset: CGFloat)] {
        let wrap = { (value: CGFloat) in value - perimeter * (value / perimeter).rounded(.down) }
        let enter = wrap(perimeter - overhang - wrap(origin - start)) / perimeter
        let leave = enter + (length + 2 * overhang) / perimeter
        let jump: CGFloat = 0.0001
        if leave <= 1 {
            return [(0, -overhang), (enter, -overhang), (leave, length + overhang), (min(leave + jump, 1), -overhang), (1, -overhang)]
        }
        let first = -overhang + (1 - enter) * perimeter
        return [(0, first), (leave - 1, length + overhang), (leave - 1 + jump, -overhang), (enter, -overhang), (1, first)]
    }
}

#if canImport(UIKit)
typealias GlowBaseView = UIView
#elseif canImport(AppKit)
typealias GlowBaseView = NSView
#endif

final class GlowLayerView: GlowBaseView {
    private struct Side {
        var start: CGFloat
        var length: CGFloat
        var vertical: Bool
        var band: CGRect
        var point: (CGFloat) -> CGPoint
    }

    private let field = CALayer()
    private let bands = (0..<4).map { _ in CALayer() }
    private let lights = (0..<4).map { _ in CALayer() }
    private let start = CACurrentMediaTime()
    private var dark: Bool?
    private var still = false
    private var laid: CGSize = .zero

    init() {
        super.init(frame: .zero)
#if canImport(UIKit)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(field)
#elseif canImport(AppKit)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(field)
        field.isGeometryFlipped = true
#endif
        for sublayer in bands + lights {
            sublayer.contentsGravity = .resize
            field.addSublayer(sublayer)
        }
    }

    required init?(coder: NSCoder) {
        return nil
    }

#if canImport(UIKit)
    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }
#elseif canImport(AppKit)
    override func layout() {
        super.layout()
        place()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
#endif

    func update(dark: Bool, still: Bool) {
        if self.dark != dark {
            self.dark = dark
            paint(dark: dark)
        }
        if self.still != still {
            self.still = still
            place(again: true)
        }
    }

    private func paint(dark: Bool) {
        let across = 96
        let flat = Glow.image(along: 128, across: across, vertical: false, dark: dark, moving: true)
        let upright = Glow.image(along: 128, across: across, vertical: true, dark: dark, moving: true)
        let flatBand = Glow.image(along: 1, across: across, vertical: false, dark: dark, moving: false)
        let uprightBand = Glow.image(along: 1, across: across, vertical: true, dark: dark, moving: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, light) in lights.enumerated() {
            light.contents = index.isMultiple(of: 2) ? flat : upright
        }
        for (index, band) in bands.enumerated() {
            band.contents = index.isMultiple(of: 2) ? flatBand : uprightBand
        }
        CATransaction.commit()
    }

    private func place(again: Bool = false) {
        let size = bounds.size
        guard again || size != laid else { return }
        laid = size
        let width = size.width
        let height = size.height
        let depth = Glow.depth
        let perimeter = 2 * (width + height)
        let overhang = Glow.tail * Glow.spread * perimeter
        let sides = [
            Side(start: 0, length: width, vertical: false, band: CGRect(x: 0, y: -depth, width: width, height: 2 * depth)) { CGPoint(x: $0, y: 0) },
            Side(start: width, length: height, vertical: true, band: CGRect(x: width - depth, y: 0, width: 2 * depth, height: height)) { CGPoint(x: width, y: $0) },
            Side(start: width + height, length: width, vertical: false, band: CGRect(x: 0, y: height - depth, width: width, height: 2 * depth)) { CGPoint(x: width - $0, y: height) },
            Side(start: 2 * width + height, length: height, vertical: true, band: CGRect(x: -depth, y: 0, width: 2 * depth, height: height)) { CGPoint(x: 0, y: height - $0) },
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        field.frame = CGRect(origin: .zero, size: size)
        for (index, side) in sides.enumerated() {
            let band = bands[index]
            let light = lights[index]
            band.frame = side.band
            light.bounds = side.vertical ? CGRect(x: 0, y: 0, width: 2 * depth, height: 2 * overhang) : CGRect(x: 0, y: 0, width: 2 * overhang, height: 2 * depth)
            light.removeAnimation(forKey: "travel")
            guard width > 0, height > 0 else { continue }
            let keys = Glow.track(start: side.start, length: side.length, perimeter: perimeter, origin: width / 2, overhang: overhang)
            light.position = side.point(keys[0].offset)
            guard !still else { continue }
            let travel = CAKeyframeAnimation(keyPath: "position")
#if canImport(UIKit)
            travel.values = keys.map { NSValue(cgPoint: side.point($0.offset)) }
#elseif canImport(AppKit)
            travel.values = keys.map { NSValue(point: side.point($0.offset)) }
#endif
            travel.keyTimes = keys.map { NSNumber(value: Double($0.time)) }
            travel.calculationMode = .linear
            travel.duration = Glow.lap
            travel.repeatCount = .infinity
            travel.beginTime = light.convertTime(start, from: nil)
            travel.isRemovedOnCompletion = false
            travel.preferredFrameRateRange = Glow.frameRate
            light.add(travel, forKey: "travel")
        }
        CATransaction.commit()
    }
}

#if canImport(UIKit)
private struct GlowLayer: UIViewRepresentable {
    var dark: Bool
    var still: Bool

    func makeUIView(context: Context) -> GlowLayerView {
        GlowLayerView()
    }

    func updateUIView(_ view: GlowLayerView, context: Context) {
        view.update(dark: dark, still: still)
    }
}
#elseif canImport(AppKit)
private struct GlowLayer: NSViewRepresentable {
    var dark: Bool
    var still: Bool

    func makeNSView(context: Context) -> GlowLayerView {
        GlowLayerView()
    }

    func updateNSView(_ view: GlowLayerView, context: Context) {
        view.update(dark: dark, still: still)
    }
}
#endif

struct ThinkingGlow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlowLayer(dark: colorScheme == .dark, still: reduceMotion)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct ThinkingGlowHost: ViewModifier {
    var on: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if on {
                        ThinkingGlow()
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.6), value: on)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
    }
}

extension View {
    func thinkingGlow(_ on: Bool) -> some View {
        modifier(ThinkingGlowHost(on: on))
    }
}
