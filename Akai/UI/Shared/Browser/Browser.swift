import SwiftUI
import WebKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum Browser {
    static let claude = URL(string: "https://claude.ai/")!
    static let claudeConnectors = URL(string: "https://claude.ai/settings/connectors")!

    @MainActor
    static func handle(_ url: URL) -> OpenURLAction.Result {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return .systemAction
        }
        open(url)
        return .handled
    }

    @MainActor
    static func openExternally(_ url: URL) {
#if os(iOS)
        UIApplication.shared.open(url)
#elseif os(macOS)
        NSWorkspace.shared.open(url)
#endif
    }

#if os(iOS)
    @MainActor
    static func open(_ url: URL, onClose: (() -> Void)? = nil) {
        guard let top = topController() else {
            onClose?()
            return
        }
        let closer = BrowserCloser(onClose: onClose)
        let host = UIHostingController(rootView: BrowserRoot(url: url, close: { closer.close() }))
        host.modalPresentationStyle = .fullScreen
        closer.controller = host
        top.present(host, animated: true)
    }

    @MainActor
    @discardableResult
    static func present(_ controller: UIViewController) -> Bool {
        guard let top = topController() else { return false }
        top.present(controller, animated: true)
        return true
    }

    @MainActor
    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap(\.windows)
        guard var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
#elseif os(macOS)
    @MainActor static var openWindow: OpenWindowAction?
    @MainActor static weak var lastWindow: NSWindow?
    @MainActor private static var closers: [UUID: () -> Void] = [:]

    @MainActor
    static func open(_ url: URL, onClose: (() -> Void)? = nil) {
        guard let openWindow else {
            onClose?()
            return
        }
        let target = BrowserTarget(url: url, id: UUID())
        if let onClose {
            closers[target.id] = onClose
        }
        openWindow(id: BrowserWindow.id, value: target)
    }

    @MainActor
    static func closed(_ target: BrowserTarget) {
        closers.removeValue(forKey: target.id)?()
    }
#endif
}

#if os(iOS)
@MainActor
final class BrowserCloser {
    weak var controller: UIViewController?
    private var onClose: (() -> Void)?

    init(onClose: (() -> Void)?) {
        self.onClose = onClose
    }

    func close() {
        let done = onClose
        onClose = nil
        guard let controller else {
            done?()
            return
        }
        controller.dismiss(animated: true) {
            done?()
        }
    }
}

struct BrowserRoot: View {
    let url: URL
    let close: () -> Void
    @AppStorage("colorScheme") private var colorScheme: AppColorScheme = .system

    var body: some View {
        BrowserView(url: url, close: close)
            .appLanguage()
            .appTextScale()
            .preferredColorScheme(colorScheme.toiOSFormat)
    }
}
#elseif os(macOS)
struct BrowserTarget: Codable, Hashable {
    var url: URL
    var id: UUID
}

struct BrowserWindow: View {
    static let id = "browser"
    let target: BrowserTarget?
    @AppStorage("colorScheme") private var colorScheme: AppColorScheme = .system

    var body: some View {
        BrowserView(url: target?.url ?? Browser.claude, chrome: .toolbar, closeTitle: nil)
            .onDisappear {
                if let target {
                    Browser.closed(target)
                }
            }
        .frame(minWidth: 560, idealWidth: 1100, maxWidth: .infinity, minHeight: 420, idealHeight: 780, maxHeight: .infinity)
        .background(BrowserWindowHook())
        .preferredColorScheme(colorScheme.toiOSFormat)
    }
}

private struct BrowserWindowHook: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isRestorable = false
            window.tabbingMode = .disallowed
            Browser.lastWindow = window
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
#endif

#if DEBUG
enum BrowserHook {
    @MainActor private static var count = 0
    @MainActor private static var queue: [URL] = (UserDefaults.standard.string(forKey: "AkaiBrowseNext") ?? "")
        .split(whereSeparator: \.isWhitespace)
        .compactMap { URL(string: String($0)) }

    static var isOn: Bool {
        UserDefaults.standard.string(forKey: "AkaiBrowse") != nil
    }

    @MainActor
    static func start() {
        guard let value = UserDefaults.standard.string(forKey: "AkaiBrowse"), let url = URL(string: value) else { return }
        Browser.open(url)
    }

    @MainActor
    static func finished(_ webView: WKWebView, route: BrowserSession.Route?) {
        guard let name = UserDefaults.standard.string(forKey: "AkaiBrowseDump") else { return }
        let url = webView.url?.absoluteString ?? ""
        let title = webView.title ?? ""
        webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { result, _ in
            let text = (result as? String) ?? ""
            Task { @MainActor in
                write(name, "route: \(describe(route))\nurl: \(url)\ntitle: \(title)\n\n\(text.prefix(20000))\n")
                advance(webView)
            }
        }
    }

    @MainActor
    static func failed(_ webView: WKWebView, route: BrowserSession.Route?, error: Error) {
        guard let name = UserDefaults.standard.string(forKey: "AkaiBrowseDump") else { return }
        let nsError = error as NSError
        if (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) {
            return
        }
        let failing = (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString ?? webView.url?.absoluteString ?? ""
        write(name, "route: \(describe(route))\nurl: \(failing)\nfailed: \(nsError.domain) \(nsError.code) \(nsError.localizedDescription)\nrelay: \(BrowserSession.shared.lastFailure ?? "-")\nlocal port: \(BrowserSession.shared.localPort.map(String.init) ?? "-")\n")
        advance(webView)
    }

    @MainActor
    private static func describe(_ route: BrowserSession.Route?) -> String {
        switch route {
        case .hub:
            return "hub"
        case .direct:
            return "direct"
        case nil:
            return "none"
        }
    }

    @MainActor
    private static func write(_ name: String, _ report: String) {
        count += 1
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? report.write(to: folder.appendingPathComponent("\(name)-\(count).txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private static func advance(_ webView: WKWebView) {
        guard !queue.isEmpty else { return }
        let next = queue.removeFirst()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            webView.load(URLRequest(url: next))
        }
    }
}
#endif
