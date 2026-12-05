import SwiftUI

struct VoiceOrb: View {
    var phase: VoiceSession.Phase
    var muted: Bool
    var inputLevel: Float
    var outputLevel: Float

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animated: Bool {
        guard !reduceMotion else { return false }
        switch phase {
        case .starting, .thinking, .transcribing, .speaking:
            return true
        case .listening:
            return !muted
        case .failed:
            return false
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !animated)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            content(wave: animated ? (time.truncatingRemainder(dividingBy: 2)) / 2 : 0, pulse: animated ? Self.pulse(time) : 0, spin: animated ? time : 0)
        }
        .frame(height: 120)
        .accessibilityHidden(true)
    }

    private static func pulse(_ time: TimeInterval) -> Double {
        let position = time.truncatingRemainder(dividingBy: 3) / 1.5
        return position <= 1 ? position : 2 - position
    }

    @ViewBuilder
    private func content(wave: Double, pulse: Double, spin: Double) -> some View {
        switch phase {
        case .listening where !muted:
            bars(wave: wave)
        case .speaking:
            speaking(pulse: pulse)
        case .starting:
            starting(spin: spin)
        case .thinking, .transcribing:
            thinking(wave: wave, pulse: pulse)
        default:
            idle
        }
    }

    private func bars(wave: Double) -> some View {
        let intensity = Double(min(max(inputLevel, 0), 1)) * 10
        return HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { index in
                let position = (wave + Double(index) * 0.2).truncatingRemainder(dividingBy: 1)
                let height = 20 + abs(sin(position * .pi * 2)) * 30 + intensity * 4
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Palette.primary)
                    .frame(width: 8, height: height)
                    .padding(.horizontal, 4)
            }
        }
        .frame(height: 120)
    }

    private func speaking(pulse: Double) -> some View {
        let level = Double(min(max(outputLevel, 0), 1))
        let scale = 1 + 0.2 * (0.35 * pulse + 0.65 * level)
        return Circle()
            .fill(Palette.primary.opacity(0.2))
            .overlay(Circle().strokeBorder(Palette.primary, lineWidth: 3))
            .overlay(
                Image(systemName: "speaker.wave.2.fill")
                    .appFont(size: Metrics.type(48))
                    .foregroundStyle(Palette.primary)
            )
            .frame(width: 120, height: 120)
            .scaleEffect(scale)
    }

    private func starting(spin: Double) -> some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(Palette.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .frame(width: 34, height: 34)
            .rotationEffect(.degrees(spin.truncatingRemainder(dividingBy: 1) * 360))
            .frame(width: 96, height: 96)
    }

    private func thinking(wave: Double, pulse: Double) -> some View {
        Circle()
            .fill(Palette.primary.opacity(0.1 + pulse * 0.14))
            .overlay(Circle().strokeBorder(Palette.primary.opacity(0.38), lineWidth: 1.5))
            .overlay(
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { index in
                        let position = (wave + Double(index) * 0.18).truncatingRemainder(dividingBy: 1)
                        let curve = sin(position * .pi)
                        Circle()
                            .fill(Palette.primary.opacity(min(max(0.45 + curve * 0.55, 0.2), 1)))
                            .frame(width: 7, height: 7)
                            .scaleEffect(0.7 + curve * 0.5)
                            .padding(.horizontal, 3)
                    }
                }
            )
            .frame(width: 96, height: 96)
    }

    private var idle: some View {
        Circle()
            .fill(Palette.ink(0.1, 0.1))
            .overlay(
                Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
                    .appFont(size: Metrics.type(48))
                    .foregroundStyle(Palette.ink(0.5, 0.5))
            )
            .frame(width: 120, height: 120)
    }
}
