import SwiftUI

struct VoiceOrb: View {
    var phase: VoiceSession.Phase
    var muted: Bool
    var inputLevel: Float
    var outputLevel: Float

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = VoiceOrbClock()

    private static let dotRatio: CGFloat = 0.26

    private var connecting: Bool {
        phase == .starting
    }

    private var level: Double {
        switch phase {
        case .listening:
            return muted ? 0 : Double(min(max(inputLevel, 0), 1))
        case .speaking:
            return Double(min(max(outputLevel, 0), 1))
        default:
            return 0
        }
    }

    private var motion: VoiceOrbMotion {
        let motion: VoiceOrbMotion
        switch phase {
        case .starting:
            motion = VoiceOrbMotion(speed: 0.6, gain: 0, breath: 0)
        case .listening:
            motion = muted ? VoiceOrbMotion(speed: 0.35, gain: 0, breath: 0) : VoiceOrbMotion(speed: 1, gain: 0.1, breath: 0)
        case .transcribing, .thinking:
            motion = VoiceOrbMotion(speed: 0.55, gain: 0, breath: 0.045)
        case .speaking:
            motion = VoiceOrbMotion(speed: 1.8, gain: 0.16, breath: 0)
        case .failed:
            motion = VoiceOrbMotion(speed: 0, gain: 0, breath: 0)
        }
        return reduceMotion ? motion.calm : motion
    }

    private var restScale: CGFloat {
        switch phase {
        case .transcribing, .thinking, .failed:
            return 0.88
        default:
            return 1
        }
    }

    private var saturation: Double {
        switch phase {
        case .starting:
            return 1
        case .listening:
            return muted ? 0.45 : 0.9
        case .transcribing, .thinking:
            return 0.75
        case .speaking:
            return 1.05
        case .failed:
            return 0
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                sky(side: side)
                    .saturation(saturation)
                    .scaleEffect(connecting ? Self.dotRatio : restScale)
                    .animation(.spring(response: 0.6, dampingFraction: 0.86), value: phase)
                    .opacity(connecting ? 0 : 1)
                    .animation(.easeInOut(duration: 0.45), value: phase)
                dot(side: side)
                    .scaleEffect(connecting ? 1 : restScale / Self.dotRatio)
                    .animation(.spring(response: 0.6, dampingFraction: 0.86), value: phase)
                    .opacity(connecting ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: phase)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(.easeInOut(duration: 0.3), value: muted)
    }

    private func sky(side: CGFloat) -> some View {
        let motion = self.motion
        let level = self.level
        let clock = self.clock
        return TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 15 : nil, paused: phase == .failed)) { context in
            let frame = clock.advance(to: context.date, motion: motion, level: level)
            VoiceOrbSky(time: frame.time, swell: frame.level * 0.1)
                .frame(width: side, height: side)
                .scaleEffect(CGFloat((1 + frame.level * frame.gain) * (1 + frame.breath)))
        }
    }

    private func dot(side: CGFloat) -> some View {
        let calm = reduceMotion
        return TimelineView(.animation(minimumInterval: nil, paused: !connecting || calm)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let pulse = calm ? 0 : (sin(time * .pi * 2 / 1.4) + 1) / 2
            Circle()
                .fill(Palette.primary)
                .frame(width: side * Self.dotRatio, height: side * Self.dotRatio)
                .scaleEffect(CGFloat(0.9 + pulse * 0.12))
                .opacity(1 - pulse * 0.25)
        }
    }
}

struct VoiceOrbMotion {
    var speed: Double
    var gain: Double
    var breath: Double

    var calm: VoiceOrbMotion {
        VoiceOrbMotion(speed: speed * 0.15, gain: gain * 0.3, breath: 0)
    }
}

final class VoiceOrbClock {
    struct Frame {
        var time: Double
        var level: Double
        var gain: Double
        var breath: Double
    }

    private var last: Date?
    private var time = Double.random(in: 0...600)
    private var speed: Double = 1
    private var level: Double = 0
    private var gain: Double = 0
    private var breathAmount: Double = 0
    private var breathPhase: Double = 0

    func advance(to date: Date, motion: VoiceOrbMotion, level target: Double) -> Frame {
        let step = last.map { min(max(date.timeIntervalSince($0), 0), 0.1) } ?? 0
        last = date
        speed += (motion.speed - speed) * min(step * 2.5, 1)
        gain += (motion.gain - gain) * min(step * 4, 1)
        breathAmount += (motion.breath - breathAmount) * min(step * 3, 1)
        level += (target - level) * min(step * (target > level ? 14 : 6), 1)
        time += step * speed
        breathPhase += step * .pi * 2 / 1.6
        return Frame(time: time, level: level, gain: gain, breath: sin(breathPhase) * breathAmount)
    }
}

struct VoiceOrbSky: View {
    var time: Double
    var swell: Double

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let horizon = 0.53 + 0.06 * sin(time * 0.45) - swell
            let tilt = 0.14 * sin(time * 0.6 + 1.1)
            ZStack {
                LinearGradient(stops: Self.sky, startPoint: .top, endPoint: .bottom)
                layer(Self.wisps, side: side, horizon: horizon, tilt: tilt)
                VoiceOrbWave(time: time, horizon: horizon, tilt: tilt)
                    .fill(LinearGradient(stops: Self.sea, startPoint: .top, endPoint: .bottom))
                    .blur(radius: side * 0.03)
                layer(Self.depths, side: side, horizon: horizon, tilt: tilt)
                layer(Self.clouds, side: side, horizon: horizon, tilt: tilt)
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .drawingGroup()
    }

    private func layer(_ puffs: [VoiceOrbPuff], side: CGFloat, horizon: Double, tilt: Double) -> some View {
        ZStack {
            ForEach(0..<puffs.count, id: \.self) { index in
                puff(puffs[index], side: side, horizon: horizon, tilt: tilt)
            }
        }
    }

    private func puff(_ puff: VoiceOrbPuff, side: CGFloat, horizon: Double, tilt: Double) -> some View {
        let travel = puff.x + puff.speed * time
        let x = (travel - travel.rounded(.down)) * 1.8 - 0.4
        let y = horizon + tilt * (x - 0.5) + puff.y + puff.bob * sin((time * puff.rate + puff.x) * .pi * 2)
        return Ellipse()
            .fill(puff.color.opacity(puff.opacity))
            .frame(width: side * CGFloat(puff.width), height: side * CGFloat(puff.height))
            .blur(radius: side * CGFloat(puff.blur))
            .position(x: side * CGFloat(x), y: side * CGFloat(y))
    }

    private static let sky: [Gradient.Stop] = [
        .init(color: orbColor(0xDCF5FF), location: 0),
        .init(color: orbColor(0xE9F8FD), location: 0.32),
        .init(color: orbColor(0xD6F1FC), location: 0.48),
        .init(color: orbColor(0xAEE2FB), location: 0.64),
        .init(color: orbColor(0x7CCBFC), location: 1),
    ]

    private static let sea: [Gradient.Stop] = [
        .init(color: orbColor(0x74C8FE), location: 0),
        .init(color: orbColor(0x48B0FE), location: 0.2),
        .init(color: orbColor(0x309DFB), location: 0.55),
        .init(color: orbColor(0x2189F2), location: 1),
    ]

    private static let cloud = orbColor(0xFFFFFF)
    private static let deep = orbColor(0x1477E8)
    private static let shallow = orbColor(0x9ADBFD)

    private static let wisps: [VoiceOrbPuff] = [
        VoiceOrbPuff(x: 0.15, speed: 0.045, y: -0.3, bob: 0.025, rate: 0.17, width: 0.72, height: 0.12, blur: 0.05, opacity: 0.65, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.65, speed: -0.035, y: -0.4, bob: 0.02, rate: 0.13, width: 0.6, height: 0.1, blur: 0.06, opacity: 0.55, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.4, speed: 0.06, y: -0.2, bob: 0.03, rate: 0.23, width: 0.34, height: 0.12, blur: 0.04, opacity: 0.6, color: VoiceOrbSky.cloud),
    ]

    private static let depths: [VoiceOrbPuff] = [
        VoiceOrbPuff(x: 0.2, speed: 0.06, y: 0.34, bob: 0.05, rate: 0.21, width: 0.62, height: 0.3, blur: 0.09, opacity: 0.45, color: VoiceOrbSky.deep),
        VoiceOrbPuff(x: 0.7, speed: -0.05, y: 0.4, bob: 0.04, rate: 0.27, width: 0.56, height: 0.28, blur: 0.1, opacity: 0.4, color: VoiceOrbSky.deep),
        VoiceOrbPuff(x: 0.45, speed: 0.1, y: 0.14, bob: 0.04, rate: 0.29, width: 0.4, height: 0.09, blur: 0.045, opacity: 0.4, color: VoiceOrbSky.shallow),
    ]

    private static let clouds: [VoiceOrbPuff] = [
        VoiceOrbPuff(x: 0, speed: 0.09, y: -0.04, bob: 0.03, rate: 0.31, width: 0.56, height: 0.22, blur: 0.04, opacity: 0.95, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.33, speed: -0.07, y: -0.01, bob: 0.035, rate: 0.23, width: 0.48, height: 0.2, blur: 0.04, opacity: 0.92, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.6, speed: 0.11, y: -0.07, bob: 0.025, rate: 0.37, width: 0.42, height: 0.17, blur: 0.035, opacity: 0.9, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.82, speed: -0.055, y: 0.03, bob: 0.035, rate: 0.19, width: 0.52, height: 0.18, blur: 0.045, opacity: 0.85, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.12, speed: 0.13, y: -0.12, bob: 0.03, rate: 0.41, width: 0.22, height: 0.14, blur: 0.028, opacity: 0.85, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.5, speed: -0.1, y: -0.13, bob: 0.025, rate: 0.33, width: 0.2, height: 0.13, blur: 0.028, opacity: 0.8, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.76, speed: 0.12, y: -0.1, bob: 0.03, rate: 0.29, width: 0.24, height: 0.15, blur: 0.03, opacity: 0.85, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.28, speed: 0.08, y: 0.16, bob: 0.04, rate: 0.17, width: 0.5, height: 0.07, blur: 0.035, opacity: 0.45, color: VoiceOrbSky.cloud),
        VoiceOrbPuff(x: 0.9, speed: -0.09, y: 0.22, bob: 0.03, rate: 0.21, width: 0.44, height: 0.06, blur: 0.035, opacity: 0.35, color: VoiceOrbSky.cloud),
    ]
}

struct VoiceOrbPuff {
    var x: Double
    var speed: Double
    var y: Double
    var bob: Double
    var rate: Double
    var width: Double
    var height: Double
    var blur: Double
    var opacity: Double
    var color: Color
}

struct VoiceOrbWave: Shape {
    var time: Double
    var horizon: Double
    var tilt: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 48
        path.move(to: CGPoint(x: rect.minX - rect.width * 0.2, y: rect.maxY + rect.height * 0.2))
        for index in 0...steps {
            let u = -0.2 + 1.4 * Double(index) / Double(steps)
            let y = horizon + tilt * (u - 0.5)
                + 0.045 * sin((u * 1.2 + time * 0.16) * .pi * 2)
                + 0.028 * sin((u * 2.6 - time * 0.25) * .pi * 2 + 1.7)
                + 0.016 * sin((u * 5.3 + time * 0.4) * .pi * 2 + 0.4)
            path.addLine(to: CGPoint(x: rect.minX + CGFloat(u) * rect.width, y: rect.minY + CGFloat(y) * rect.height))
        }
        path.addLine(to: CGPoint(x: rect.maxX + rect.width * 0.2, y: rect.maxY + rect.height * 0.2))
        path.closeSubpath()
        return path
    }
}

private func orbColor(_ hex: UInt32) -> Color {
    Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
}
