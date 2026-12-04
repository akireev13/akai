import Foundation
import SwiftUI

struct ThinkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    let amount = reduceMotion ? 1 : DotWave.amount(time: time, index: index)
                    Circle()
                        .fill(AkaiPalette.colors[index])
                        .frame(width: 8, height: 8)
                        .scaleEffect(0.55 + 0.45 * amount)
                        .opacity(0.35 + 0.65 * amount)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Thinking"))
    }
}

private enum DotWave {
    static func amount(time: TimeInterval, index: Int) -> Double {
        (sin(time * 5 - Double(index) * 0.9) + 1) / 2
    }
}

struct ThinkingRow: View {
    let reconnecting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                AkaiMark(size: 18)
                ThinkingDots()
            }
            if reconnecting {
                Label("Reconnecting…", systemImage: "wifi.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
