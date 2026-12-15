import SwiftUI
import MarkdownUI

extension View {
    func streamingReveal(id: String, text: String, streaming: Bool) -> some View {
        modifier(StreamingRevealHost(id: id, text: text, streaming: streaming))
    }

    func streamingFade(_ content: MarkdownContent) -> some View {
        modifier(StreamingFadeModifier(source: .markdown(content)))
    }

    func streamingFade(code: String) -> some View {
        modifier(StreamingFadeModifier(source: .code(code)))
    }
}

private struct StreamingRevealKey: EnvironmentKey {
    static let defaultValue: RevealSnapshot? = nil
}

extension EnvironmentValues {
    fileprivate var streamingReveal: RevealSnapshot? {
        get { self[StreamingRevealKey.self] }
        set { self[StreamingRevealKey.self] = newValue }
    }
}

final class StreamingRevealCenter {
    static let shared = StreamingRevealCenter()

    private struct Entry {
        var tracker: RevealTracker
        var tick: Int
        var snapshot: RevealSnapshot?
        var seen: Double
    }

    private var entries: [String: Entry] = [:]

    func snapshot(id: String, text: String, streaming: Bool, tick: Int) -> RevealSnapshot? {
        let now = Date.now.timeIntervalSinceReferenceDate
        guard var entry = entries[id] else {
            guard streaming else { return nil }
            entries = entries.filter { now - $0.value.seen < 300 }
            var tracker = RevealTracker(text: text.utf8.count < 500 ? "" : text, plain: Self.plain)
            tracker.update(text, at: now)
            let snapshot = tracker.snapshot(at: now)
            entries[id] = Entry(tracker: tracker, tick: tick, snapshot: snapshot, seen: now)
            return snapshot
        }
        let changed = entry.tracker.update(text, at: now)
        if changed || entry.tick != tick || entry.snapshot == nil {
            entry.snapshot = entry.tracker.snapshot(at: now)
            entry.tick = tick
        }
        entry.seen = now
        if !streaming, entry.snapshot?.settleTime == nil {
            entries[id] = nil
            return nil
        }
        entries[id] = entry
        return entry.snapshot
    }

    func pendingSettle(id: String) -> Double? {
        guard let settle = entries[id]?.snapshot?.settleTime, settle > Date.now.timeIntervalSinceReferenceDate else { return nil }
        return settle
    }

    private static func plain(_ markdown: String) -> String {
        MarkdownContent(markdown).renderPlainText()
    }
}

private struct StreamingRevealHost: ViewModifier {
    let id: String
    let text: String
    let streaming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick = 0

    func body(content: Content) -> some View {
        let snapshot = currentSnapshot
        content
            .environment(\.streamingReveal, snapshot)
            .task(id: snapshot?.settleTime) {
                guard let settle = snapshot?.settleTime else { return }
                let delay = settle - Date.now.timeIntervalSinceReferenceDate + 0.02
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
                guard !Task.isCancelled else { return }
                tick &+= 1
            }
    }

    private var currentSnapshot: RevealSnapshot? {
        guard !reduceMotion else { return nil }
        if #available(iOS 18.0, macOS 15.0, *) {
            return StreamingRevealCenter.shared.snapshot(id: id, text: text, streaming: streaming, tick: tick)
        }
        return nil
    }
}

private enum FadeSource: Equatable {
    case markdown(MarkdownContent)
    case code(String)

    var plainText: String {
        switch self {
        case .markdown(let content):
            return content.renderPlainText()
        case .code(let code):
            return code
        }
    }

    var fades: Bool {
        guard case .code(let code) = self else { return true }
        guard code.utf8.count <= 4096 else { return false }
        var lines = 0
        for byte in code.utf8 where byte == 10 {
            lines += 1
            if lines > 60 {
                return false
            }
        }
        return true
    }
}

private final class FadeMemo {
    private var source: FadeSource?
    private var units: RevealUnits?
    private var settled = false

    func fade(for source: FadeSource, in snapshot: RevealSnapshot) -> RevealFade? {
        if self.source != source {
            self.source = source
            units = nil
            settled = false
        }
        guard !settled else { return nil }
        let units = self.units ?? RevealUnits(source.plainText, mapsCharacters: true)
        self.units = units
        guard let first = snapshot.locate(units) else {
            settled = true
            return nil
        }
        return RevealFade(first: first, characters: units.characters, schedule: snapshot.schedule)
    }
}

private struct StreamingFadeModifier: ViewModifier {
    let source: FadeSource
    @Environment(\.streamingReveal) private var snapshot
    @State private var memo = FadeMemo()

    @ViewBuilder
    func body(content: Content) -> some View {
        if let snapshot, source.fades, let fade = memo.fade(for: source, in: snapshot) {
            if #available(iOS 18.0, macOS 15.0, *) {
                FadingText(label: content, fade: fade)
            } else {
                content
            }
        } else {
            content
        }
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct FadingText<Label: View>: View {
    let label: Label
    let fade: RevealFade

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            label.textRenderer(RevealRenderer(fade: fade, now: context.date.timeIntervalSinceReferenceDate))
        }
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct RevealRenderer: TextRenderer {
    let fade: RevealFade
    let now: Double

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var glyphs = 0
        for line in layout {
            for run in line {
                glyphs += run.count
            }
        }
        var index = 0
        for line in layout {
            var count = 0
            for run in line {
                count += run.count
            }
            if count == 0 || fade.opacity(glyph: index + count - 1, of: glyphs, at: now) >= 1 {
                context.draw(line)
                index += count
                continue
            }
            if fade.opacity(glyph: index, of: glyphs, at: now) <= 0 {
                return
            }
            for run in line {
                for slice in run {
                    let alpha = fade.opacity(glyph: index, of: glyphs, at: now)
                    index += 1
                    if alpha >= 1 {
                        context.draw(slice)
                    } else if alpha > 0 {
                        var faded = context
                        faded.opacity = alpha
                        faded.draw(slice)
                    }
                }
            }
        }
    }
}
