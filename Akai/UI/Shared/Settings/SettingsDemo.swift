import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum SettingsDemo {
    static var opensSettings: Bool {
#if DEBUG
        if DemoMode.screen == "settings-top" || DemoMode.screen == "connections" || DemoMode.screen == "mac-access" || DemoMode.screen == "mac-access-bottom" || DemoMode.screen == "mac-access-commands" || opensLimits {
            return true
        }
        guard DemoMode.screen == "settings" else { return false }
        SettingsDemoRunner.start()
        return true
#else
        return false
#endif
    }

    static var opensConnections: Bool {
#if DEBUG
        DemoMode.screen == "connections"
#else
        false
#endif
    }

    static var opensLimits: Bool {
#if DEBUG
        DemoMode.screen == "limits" || DemoMode.screen == "limits-weekly"
#else
        false
#endif
    }

    static var opensLimitsPopover: Bool {
#if DEBUG
        DemoMode.screen?.hasPrefix("limits-popover") == true
#else
        false
#endif
    }

    static var opensMacAccess: Bool {
#if DEBUG && os(macOS)
        DemoMode.screen == "mac-access" || DemoMode.screen == "mac-access-bottom" || DemoMode.screen == "mac-access-commands"
#else
        false
#endif
    }

    @ViewBuilder
    static var anchor: some View {
#if DEBUG
        if DemoMode.screen == "settings" {
            SettingsDemoAnchor()
        }
#endif
    }
}

#if DEBUG
enum ConnectionsDemo {
    static var connections: [HubConnection] {
        let json = """
        {"connections": [
          {"name": "claude.ai Slack", "source": "claude.ai", "url": "https://mcp.slack.com/mcp", "transport": "http", "status": "connected", "confirm": "ask"},
          {"name": "claude.ai Notion", "source": "claude.ai", "url": "https://mcp.notion.com/mcp", "transport": "http", "status": "connected", "confirm": "never"},
          {"name": "claude.ai Google Drive", "source": "claude.ai", "url": "https://drivemcp.googleapis.com/mcp", "transport": "http", "status": "connected", "confirm": "ask"},
          {"name": "claude.ai Linear", "source": "claude.ai", "url": "https://mcp.linear.app/mcp", "transport": "http", "status": "needs_auth", "confirm": "ask"},
          {"name": "github", "source": "own", "url": "https://api.githubcopilot.com/mcp/", "transport": "http", "status": "connected", "confirm": "ask"},
          {"name": "mac", "title": "Mac", "source": "mac", "url": null, "transport": "mac", "status": "connected", "confirm": "ask", "macs": [{"id": "6F1C2E0A", "name": "MacBook Air Андрея", "online": true}]}
        ]}
        """
        return (try? JSONDecoder().decode(HubConnectionList.self, from: Data(json.utf8)).connections) ?? []
    }
}

#if os(macOS)
private struct SettingsDemoAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        SettingsDemoRunner.anchor = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#else
private struct SettingsDemoAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        SettingsDemoRunner.anchor = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif

enum SettingsDemoRunner {
    private static var started = false
#if os(macOS)
    static weak var anchor: NSView?
#else
    static weak var anchor: UIView?
#endif

    static func start() {
        guard !started else { return }
        started = true
        DispatchQueue.main.async {
            Task { @MainActor in
                SpeechVoiceReport.write()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                for _ in 0..<30 {
                    if reveal() {
                        return
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
    }

#if os(macOS)
    @MainActor
    private static func reveal() -> Bool {
        if let anchor, anchor.window != nil, let scroll = anchor.enclosingScrollView, let document = scroll.documentView {
            let rect = anchor.convert(anchor.bounds, to: document)
            let clip = scroll.contentView
            let visible = clip.bounds.height
            let highest = max(document.frame.height - visible, 0)
            let target = document.isFlipped ? rect.minY - 140 : rect.maxY + 140 - visible
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(target, 0), highest)))
            scroll.reflectScrolledClipView(clip)
            return true
        }
        guard let scroll = sheetScroll(), let document = scroll.documentView else { return false }
        let clip = scroll.contentView
        let highest = max(document.frame.height - clip.bounds.height, 0)
        let next = document.isFlipped ? min(clip.bounds.minY + 240, highest) : max(clip.bounds.minY - 240, 0)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: next))
        scroll.reflectScrolledClipView(clip)
        return false
    }

    @MainActor
    private static func sheetScroll() -> NSScrollView? {
        guard let sheet = NSApp.windows.first(where: { $0.sheetParent != nil && $0.isVisible }), let content = sheet.contentView else { return nil }
        var best: NSScrollView?
        var queue: [NSView] = [content]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let scroll = view as? NSScrollView, let document = scroll.documentView,
               document.frame.height > scroll.contentView.bounds.height + 1,
               document.frame.height > best?.documentView?.frame.height ?? 0 {
                best = scroll
            }
            queue.append(contentsOf: view.subviews)
        }
        return best
    }
#else
    @MainActor
    private static func reveal() -> Bool {
        if let anchor, anchor.window != nil, let scroll = enclosingScroll(anchor) {
            let rect = anchor.convert(anchor.bounds, to: scroll)
            let inset = scroll.adjustedContentInset
            let lowest = -inset.top
            let highest = max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, lowest)
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(max(rect.minY - 140, lowest), highest)), animated: false)
            return true
        }
        guard let scroll = sheetScroll() else { return false }
        let inset = scroll.adjustedContentInset
        let highest = max(scroll.contentSize.height + inset.bottom - scroll.bounds.height, -inset.top)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(scroll.contentOffset.y + 240, highest)), animated: false)
        return false
    }

    @MainActor
    private static func enclosingScroll(_ view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current {
            if let scroll = candidate as? UIScrollView {
                return scroll
            }
            current = candidate.superview
        }
        return nil
    }

    @MainActor
    private static func sheetScroll() -> UIScrollView? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else { return nil }
        while let presented = top.presentedViewController {
            top = presented
        }
        guard top.presentingViewController != nil, let root = top.view else { return nil }
        var best: UIScrollView?
        var queue: [UIView] = [root]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1,
               scroll.contentSize.height > best?.contentSize.height ?? 0 {
                best = scroll
            }
            queue.append(contentsOf: view.subviews)
        }
        return best
    }
#endif
}

@MainActor
enum SpeechVoiceReport {
    static func write() {
        let client = HubClient(baseURL: URL(string: "https://ai.example.org")!, apiKey: nil)
        var lines: [String] = []
        for voice in SpeechVoice.allCases {
            lines.append("\(voice.rawValue) save: \(describe(client.speechVoiceRequest(voice)))")
            lines.append("\(voice.rawValue) voice mode: \(describe(client.speechEventsRequest(runID: "run_demo", format: "mp3", voice: voice)))")
            lines.append("\(voice.rawValue) read aloud: \(describe(client.speechSayRequest(text: "Привет", voice: voice, format: "pcm")))")
        }
        lines.append("default: \(SpeechVoice.standard.rawValue), current: \(SpeechVoices.shared.voice.rawValue)")
        lines.append("ui language setting: \(UserDefaults.standard.string(forKey: "appLanguage") ?? "unset"), forced: \(UserDefaults.standard.string(forKey: "AkaiLanguage") ?? "none")")
        lines.append("sample phrase: \(SpeechSample.phrase)")
        for voice in SpeechVoice.allCases {
            lines.append("\(voice.rawValue) sample: \(describe(SpeechSample.request(voice, client: client)))")
        }
        let cases: [(String?, SpeechVoice, Bool)] = [
            (nil, .kore, false), ("Aoede", .kore, false), ("Kore", .kore, false),
            ("Charon", .kore, false), ("Kore", .charon, true), ("Charon", .kore, true),
        ]
        for (server, local, unsynced) in cases {
            lines.append("sync server=\(server ?? "none") local=\(local.rawValue) unsynced=\(unsynced): \(SpeechVoiceSync.decide(server: server, local: local, unsynced: unsynced))")
        }
        let sample = #"{"available":true,"provider":"google","languages":["ru","en"],"voices":[{"id":"Kore","gender":"female","languages":["ru","en"]},{"id":"Charon","gender":"male","languages":["ru","en"]}],"voice":"Aoede","rate":1.0,"formats":["mp3","pcm"],"usage":{"month":"2026-12","chars":0,"limit":500000}}"#
        if let decoded = try? JSONDecoder().decode(HubSpeechSettings.self, from: Data(sample.utf8)) {
            let voices = decoded.voices.map { "\($0.id)/\($0.gender ?? "?")/\($0.languages.joined(separator: "+"))" }.joined(separator: ",")
            lines.append("decoded: available=\(decoded.available) voice=\(decoded.voice ?? "none") voices=\(voices) formats=\(decoded.formats.joined(separator: ","))")
        } else {
            lines.append("decoded: failed")
        }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("speech-voice-report.txt"), atomically: true, encoding: .utf8)
    }

    private static func describe(_ request: URLRequest) -> String {
        let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return "\(request.httpMethod ?? "?") \(request.url?.absoluteString ?? "?") \(body)"
    }
}
#endif
