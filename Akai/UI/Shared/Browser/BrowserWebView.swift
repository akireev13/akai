import SwiftUI
import WebKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct BrowserWebView {
    let page: BrowserPage
    let store: WKWebsiteDataStore
}

#if os(iOS)
extension BrowserWebView: UIViewRepresentable {
    func makeCoordinator() -> BrowserCoordinator {
        BrowserCoordinator(page: page)
    }

    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(store: store)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: BrowserCoordinator) {
        coordinator.tearDown(webView)
    }
}

struct BrowserPopupHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
#elseif os(macOS)
extension BrowserWebView: NSViewRepresentable {
    func makeCoordinator() -> BrowserCoordinator {
        BrowserCoordinator(page: page)
    }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(store: store)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}

    static func dismantleNSView(_ webView: WKWebView, coordinator: BrowserCoordinator) {
        coordinator.tearDown(webView)
    }
}

struct BrowserPopupHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
}
#endif

@MainActor
final class BrowserCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let page: BrowserPage
    private weak var main: WKWebView?

    init(page: BrowserPage) {
        self.page = page
        super.init()
    }

    func makeWebView(store: WKWebsiteDataStore) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
#if os(iOS)
        configuration.allowsInlineMediaPlayback = true
#endif
        let webView = WKWebView(frame: .zero, configuration: configuration)
        prepare(webView)
        webView.allowsBackForwardNavigationGestures = true
        main = webView
        page.attach(webView)
        webView.load(page.request(for: page.url ?? page.start))
        return webView
    }

    private func prepare(_ webView: WKWebView) {
        webView.customUserAgent = BrowserIdentity.safariUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
#if DEBUG
        webView.isInspectable = true
#endif
    }

    func tearDown(_ webView: WKWebView) {
        if let popup = page.popup {
            popup.stopLoading()
            popup.navigationDelegate = nil
            popup.uiDelegate = nil
        }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        if webView === page.webView {
            page.detach()
        }
    }

    private static let webSchemes: Set<String> = ["http", "https", "about", "blob", "data", "javascript"]

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        if page.inspect(url) {
            return .cancel
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if !Self.webSchemes.contains(scheme) {
            if navigationAction.targetFrame?.isMainFrame ?? true {
                Browser.openExternally(url)
            }
            return .cancel
        }
        if page.route == .hub, navigationAction.targetFrame?.isMainFrame ?? false, let inside = BrowserBox.inside(url) {
            webView.load(URLRequest(url: inside))
            return .cancel
        }
#if os(iOS)
        if (scheme == "http" || scheme == "https"), navigationAction.targetFrame?.isMainFrame ?? false, let stayInside = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) {
            return stayInside
        }
#endif
        return .allow
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        if let url = webView.url {
            page.inspect(url)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === main else { return }
        page.finished()
#if DEBUG
        BrowserHook.finished(webView, route: page.route)
#endif
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    private func failed(_ webView: WKWebView, _ error: Error) {
        page.report(error, in: webView)
#if DEBUG
        if webView === main {
            BrowserHook.failed(webView, route: page.route, error: error)
        }
#endif
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, page.inspect(url) {
            return nil
        }
        if navigationAction.navigationType == .linkActivated {
            main?.load(navigationAction.request)
            return nil
        }
        if let existing = page.popup {
            existing.load(navigationAction.request)
            return nil
        }
        let child = WKWebView(frame: webView.bounds, configuration: configuration)
        prepare(child)
        page.popup = child
        return child
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === page.popup {
            page.closePopup()
        }
    }

#if os(iOS)
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        let host = frame.request.url?.host
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MainActor.assumeIsolated {
                let alert = UIAlertController(title: host, message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in
                    continuation.resume()
                })
                if !Browser.present(alert) {
                    continuation.resume()
                }
            }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let host = frame.request.url?.host
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            MainActor.assumeIsolated {
                let alert = UIAlertController(title: host, message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                    continuation.resume(returning: false)
                })
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in
                    continuation.resume(returning: true)
                })
                if !Browser.present(alert) {
                    continuation.resume(returning: false)
                }
            }
        }
    }
#elseif os(macOS)
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        let alert = NSAlert()
        alert.messageText = frame.request.url?.host ?? ""
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let alert = NSAlert()
        alert.messageText = frame.request.url?.host ?? ""
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        return panel.runModal() == .OK ? panel.urls : nil
    }
#endif
}
