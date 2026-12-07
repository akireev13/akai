#if DEBUG
import SwiftUI
import QuartzCore
import Darwin
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
final class PerfHook: NSObject {
    static let shared = PerfHook()

    static var name: String? {
        UserDefaults.standard.string(forKey: "AkaiPerf")
    }

    private struct Phase {
        var name: String
        var seconds: Double
        var scroll: Bool
        var reload = false
        var typing = false
    }

    private let speed: Double = 2500
    private var link: CADisplayLink?
    private var intervals: [Double] = []
    private var nominal: [Double] = []
    private var lastStamp: CFTimeInterval = 0
    private var scrollStart: CFTimeInterval = 0
    private var scrolling = false
    private var travelled: Double = 0
    private var lastOffset: Double?
    private var phases: [[String: Any]] = []
    private var info: [String: Any] = [:]
    private var mainThread: thread_act_t = 0
#if os(macOS)
    private weak var target: NSScrollView?
#else
    private weak var target: UIScrollView?
#endif
    private var typing = false
    private var typed = 0
    private var typingStart: CFTimeInterval = 0
    private var pendingKey: CFTimeInterval?
    private var keyLatencies: [Double] = []
    private var keyCalls: [Double] = []
    private let typingText = Array("Проверка набора текста в длинном чате с картинками, ")
    private let typingRate: Double = 10

    static func start() {
        guard let name else { return }
        Task { @MainActor in
            await shared.run(name)
        }
    }

    private var folder: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func run(_ name: String) async {
        mainThread = mach_thread_self()
        let defaults = UserDefaults.standard
        let settle = defaults.object(forKey: "AkaiPerfSettle") != nil ? defaults.double(forKey: "AkaiPerfSettle") : 25
        let chats = ConversationStore.shared
        let began = Date()
        mark("loading")
        while chats.messages.count < 2 || chats.isLoadingMessages {
            if Date().timeIntervalSince(began) > 120 {
                break
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        info["messages"] = chats.messages.count
        info["images"] = chats.messages.reduce(0) { $0 + ($1.isUser ? $1.attachments : $1.allAttachments).filter(\.isImage).count }
        info["load_seconds"] = Date().timeIntervalSince(began)
        sizeWindow()
        mark("settle")
        try? await Task.sleep(for: .seconds(settle))
        info["scroll_views"] = describeScrollViews()
        info["footprint_mb_settled"] = Self.footprintMB()
        let plan = [
            Phase(name: "idle", seconds: 20, scroll: false),
            Phase(name: "typing", seconds: 15, scroll: false, typing: true),
            Phase(name: "scroll", seconds: 30, scroll: true),
            Phase(name: "after-scroll", seconds: 10, scroll: false),
            Phase(name: "reload", seconds: 15, scroll: false, reload: true),
            Phase(name: "scroll-after-reload", seconds: 20, scroll: true),
            Phase(name: "idle-end", seconds: 10, scroll: false),
        ]
        for phase in plan {
            await measure(phase)
        }
        info["footprint_mb_end"] = Self.footprintMB()
        save(name)
        mark("done")
        if defaults.bool(forKey: "AkaiPerfQuit") {
            exit(0)
        }
    }

    private func measure(_ phase: Phase) async {
        mark(phase.name)
        let wallStart = Date().timeIntervalSince1970
        let clockStart = CACurrentMediaTime()
        let cpuStart = Self.cpuSeconds()
        let mainStart = Self.threadSeconds(mainThread)
        intervals = []
        nominal = []
        lastStamp = 0
        travelled = 0
        lastOffset = nil
        keyLatencies = []
        keyCalls = []
        pendingKey = nil
        typed = 0
        if phase.typing {
            if focusComposer() {
                typingStart = CACurrentMediaTime()
                typing = true
            } else {
                info["typing_error"] = "no text field found"
            }
            startLink()
        }
        if phase.scroll {
            target = scrollView()
            scrollStart = CACurrentMediaTime()
            scrolling = true
            startLink()
        }
        if phase.reload, let id = ConversationStore.shared.selectedConversation?.id {
            Task { @MainActor in
                await ConversationStore.shared.reloadMessages(id)
            }
        }
        try? await Task.sleep(for: .seconds(phase.seconds))
        scrolling = false
        let wasTyping = typing
        typing = false
        stopLink()
        let wall = CACurrentMediaTime() - clockStart
        var entry: [String: Any] = [
            "name": phase.name,
            "start": wallStart,
            "end": Date().timeIntervalSince1970,
            "seconds": wall,
            "cpu_percent": (Self.cpuSeconds() - cpuStart) / wall * 100,
            "main_thread_percent": (Self.threadSeconds(mainThread) - mainStart) / wall * 100,
            "footprint_mb": Self.footprintMB(),
        ]
        if phase.scroll || phase.typing {
            entry.merge(frameStats(seconds: wall)) { _, new in new }
        }
        if phase.scroll {
            entry["scrolled_points"] = travelled
        }
        if phase.typing {
            let sorted = keyLatencies.sorted()
            entry["keys"] = typed
            entry["key_latency_p50_ms"] = sorted.isEmpty ? 0 : sorted[sorted.count / 2] * 1000
            entry["key_latency_p95_ms"] = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count * 95 / 100)] * 1000
            entry["key_latency_max_ms"] = (sorted.last ?? 0) * 1000
            entry["key_call_mean_ms"] = keyCalls.isEmpty ? 0 : keyCalls.reduce(0, +) / Double(keyCalls.count) * 1000
        }
        phases.append(entry)
        if wasTyping {
            clearComposer()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func frameStats(seconds: Double) -> [String: Any] {
        let sorted = nominal.sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let frame = median > 0.001 ? median : 1.0 / 60
        var dropped = 0
        var hitch = 0.0
        var worst = 0.0
        for interval in intervals {
            worst = max(worst, interval)
            if interval > frame * 1.5 {
                dropped += max(0, Int((interval / frame).rounded()) - 1)
                hitch += interval - frame
            }
        }
        let expected = seconds / frame
        return [
            "frames": intervals.count,
            "fps": Double(intervals.count) / seconds,
            "refresh_hz": 1 / frame,
            "dropped_frames": dropped,
            "dropped_percent": expected > 0 ? Double(dropped) / expected * 100 : 0,
            "hitch_ms_per_s": hitch * 1000 / seconds,
            "worst_frame_ms": worst * 1000,
        ]
    }

    private func startLink() {
#if os(macOS)
        guard let view = scrollView() ?? NSApp.windows.first(where: { $0.isVisible })?.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
#else
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
#endif
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        if lastStamp > 0 {
            intervals.append(link.timestamp - lastStamp)
        }
        nominal.append(link.duration > 0 ? link.duration : link.targetTimestamp - link.timestamp)
        lastStamp = link.timestamp
        let now = CACurrentMediaTime()
        if let pendingKey {
            keyLatencies.append(now - pendingKey)
            self.pendingKey = nil
        }
        if scrolling {
            step(now - scrollStart)
        }
        if typing, Double(typed) < (now - typingStart) * typingRate {
            let character = String(typingText[typed % typingText.count])
            typed += 1
            pendingKey = now
            typeKey(character)
            keyCalls.append(CACurrentMediaTime() - now)
        }
    }

    private static func fromTop(_ distance: Double, range: Double) -> Double {
        guard range > 0 else { return 0 }
        let position = distance.truncatingRemainder(dividingBy: 2 * range)
        return position < range ? range - position : position - range
    }

    private func moved(to offset: Double) {
        if let lastOffset {
            travelled += abs(offset - lastOffset)
        }
        lastOffset = offset
    }

#if os(macOS)
    private func allScrollViews() -> [NSScrollView] {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView {
                found.append(scroll)
            }
            view.subviews.forEach(walk)
        }
        NSApp.windows.filter(\.isVisible).compactMap(\.contentView).forEach(walk)
        return found
    }

    private func scrollView() -> NSScrollView? {
        allScrollViews().max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
    }

    private func describeScrollViews() -> [String] {
        allScrollViews().map { "\(type(of: $0)) doc=\(Int($0.documentView?.frame.height ?? 0)) visible=\(Int($0.contentView.bounds.height))" }
    }

    private func step(_ elapsed: Double) {
        guard let scroll = target, let document = scroll.documentView else { return }
        let clip = scroll.contentView
        let range = max(0, document.frame.height - clip.bounds.height)
        let top = Self.fromTop(elapsed * speed, range: range)
        moved(to: top)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: document.isFlipped ? top : range - top))
        scroll.reflectScrolledClipView(clip)
    }

    private var composerEditor: NSTextView? {
        NSApp.windows.first(where: { $0.isVisible })?.firstResponder as? NSTextView
    }

    private func focusComposer() -> Bool {
        guard let window = NSApp.windows.first(where: { $0.isVisible }), let content = window.contentView else { return false }
        var fields: [NSView] = []
        func walk(_ view: NSView) {
            if let text = view as? NSTextView, text.isEditable {
                fields.append(text)
            } else if let field = view as? NSTextField, field.isEditable {
                fields.append(field)
            }
            view.subviews.forEach(walk)
        }
        walk(content)
        info["text_fields"] = fields.map { "\(type(of: $0)) \(Int($0.convert($0.bounds, to: nil).minY))" }
        guard let field = fields.min(by: { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }) else { return false }
        window.makeFirstResponder(field)
        return composerEditor != nil
    }

    private func typeKey(_ character: String) {
        composerEditor?.insertText(character, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func clearComposer() {
        guard let editor = composerEditor else { return }
        editor.selectAll(nil)
        editor.deleteBackward(nil)
    }

    private func sizeWindow() {
        guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1240, height: 800)
        let size = NSSize(width: min(1240, visible.width), height: min(800, visible.height))
        window.setFrame(NSRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height), display: true)
        try? String(window.windowNumber).write(to: folder.appendingPathComponent("perf.window"), atomically: true, encoding: .utf8)
    }
#else
    private func allScrollViews() -> [UIScrollView] {
        var found: [UIScrollView] = []
        func walk(_ view: UIView) {
            if let scroll = view as? UIScrollView {
                found.append(scroll)
            }
            view.subviews.forEach(walk)
        }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(walk)
        return found
    }

    private func scrollView() -> UIScrollView? {
        allScrollViews().filter { $0.window != nil }.max { $0.contentSize.height < $1.contentSize.height }
    }

    private func describeScrollViews() -> [String] {
        allScrollViews().map { "\(type(of: $0)) content=\(Int($0.contentSize.height)) visible=\(Int($0.bounds.height))" }
    }

    private func step(_ elapsed: Double) {
        guard let scroll = target else { return }
        let inset = scroll.adjustedContentInset
        let range = max(0, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height)
        let top = Self.fromTop(elapsed * speed, range: range)
        moved(to: top)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top - inset.top), animated: false)
    }

    private var composerField: UIView?

    private func focusComposer() -> Bool {
        var fields: [UIView] = []
        func walk(_ view: UIView) {
            if let text = view as? UITextView, text.isEditable {
                fields.append(text)
            } else if let field = view as? UITextField, field.isEnabled {
                fields.append(field)
            }
            view.subviews.forEach(walk)
        }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(walk)
        info["text_fields"] = fields.map { "\(type(of: $0)) \(Int($0.convert($0.bounds, to: nil).maxY))" }
        guard let field = fields.filter({ $0.window != nil }).max(by: { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY }) else { return false }
        composerField = field
        return field.becomeFirstResponder()
    }

    private func typeKey(_ character: String) {
        (composerField as? UIKeyInput)?.insertText(character)
    }

    private func clearComposer() {
        guard let field = composerField else { return }
        if let text = field as? UITextView {
            text.selectAll(nil)
        } else if let text = field as? UITextField {
            text.selectAll(nil)
        }
        (field as? UIKeyInput)?.deleteBackward()
        field.resignFirstResponder()
    }

    private func sizeWindow() {}
#endif

    private func mark(_ phase: String) {
        let line = "\(phase) \(Date().timeIntervalSince1970)\n"
        try? line.write(to: folder.appendingPathComponent("perf-phase.txt"), atomically: true, encoding: .utf8)
    }

    private func save(_ name: String) {
        info["phases"] = phases
#if os(macOS)
        info["platform"] = "macos"
#else
        info["platform"] = "ios"
#endif
        guard let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: folder.appendingPathComponent("perf-\(name).json"))
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6 + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }

    private static func threadSeconds(_ thread: thread_act_t) -> Double {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6 + Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
    }

    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}
#endif
