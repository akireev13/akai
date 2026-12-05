import SwiftUI
import WebKit
import Network
import Combine
#if os(iOS)
import UIKit
#endif

struct ClaudeLoginProxy: Equatable {
    var host: String
    var port: Int
    var username: String?
    var password: String?
}

@MainActor
@Observable
final class ClaudeLoginController {
    @ObservationIgnored fileprivate weak var webView: WKWebView?
    private(set) var events: [String] = []

    var isReady: Bool {
        webView != nil
    }

    func load(_ url: URL) {
        webView?.load(URLRequest(url: url))
    }

    func reset() {
        events = []
    }

    fileprivate func record(_ event: String) {
        events.append(event)
        if events.count > 16 {
            events.removeFirst(events.count - 16)
        }
    }

    fileprivate static func place(_ url: URL?) -> String {
        guard let url else { return "-" }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            return (url.scheme ?? "?") + ":"
        }
        let path = url.path.count > 60 ? String(url.path.prefix(60)) + "…" : url.path
        return (url.host ?? "") + path
    }
}

struct ClaudeLoginWebView: View {
    let url: URL
    var proxy: ClaudeLoginProxy?
    var controller: ClaudeLoginController? = nil
    var onLoadError: (Error?) -> Void = { _ in }
    var onCode: (String) -> Void

    @State private var progress: Double = 0
    @State private var isLoading = true
    @State private var popup: WKWebView?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ClaudeLoginWebContainer(
            url: url,
            proxy: proxy,
            controller: controller,
            onLoadError: { error in onLoadError(error) },
            onCode: { code in onCode(code) },
            progress: $progress,
            isLoading: $isLoading,
            popup: $popup
        )
        .overlay {
            if let popup {
                popupView(popup)
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(.easeOut(duration: 0.25), value: popup)
        .id(identity)
        .overlay(alignment: .top) {
            if isLoading {
                ProgressView(value: min(max(progress, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
                    .controlSize(.small)
                    .transition(.opacity)
                    .accessibilityLabel(Text("Loading"))
            }
        }
        .animation(.easeOut(duration: 0.2), value: isLoading)
        .onChange(of: identity) { _, _ in
            closePopup()
        }
    }

    private func popupView(_ webView: WKWebView) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: closePopup) {
                    Image(systemName: "xmark")
                        .appFont(size: 15, weight: .semibold)
                        .foregroundStyle(Color(.label))
                        .padding(10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
            }
            .padding(.horizontal, 6)
            Divider()
            ClaudeLoginPopupHost(webView: webView)
        }
        .background(colorScheme == .dark ? Color(hex: "1C1C1E") : Color.white)
    }

    private func closePopup() {
        popup?.stopLoading()
        popup = nil
    }

    private var identity: String {
        guard let proxy else { return url.absoluteString }
        return [url.absoluteString, proxy.host, String(proxy.port), proxy.username ?? "", proxy.password ?? ""]
            .joined(separator: "\n")
    }
}

private struct ClaudeLoginWebContainer {
    let url: URL
    let proxy: ClaudeLoginProxy?
    let controller: ClaudeLoginController?
    let onLoadError: (Error?) -> Void
    let onCode: (String) -> Void
    @Binding var progress: Double
    @Binding var isLoading: Bool
    @Binding var popup: WKWebView?
}

#if os(iOS)
private struct ClaudeLoginPopupHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
#elseif os(macOS)
private struct ClaudeLoginPopupHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}
}
#endif

#if os(iOS)
extension ClaudeLoginWebContainer: UIViewRepresentable {
    func makeCoordinator() -> ClaudeLoginWebCoordinator {
        ClaudeLoginWebCoordinator(controller: controller, onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading, popup: $popup)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView(url: url, proxy: proxy)
        controller?.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading, popup: $popup)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: ClaudeLoginWebCoordinator) {
        coordinator.tearDown(webView)
    }
}
#elseif os(macOS)
extension ClaudeLoginWebContainer: NSViewRepresentable {
    func makeCoordinator() -> ClaudeLoginWebCoordinator {
        ClaudeLoginWebCoordinator(controller: controller, onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading, popup: $popup)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView(url: url, proxy: proxy)
        controller?.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading, popup: $popup)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: ClaudeLoginWebCoordinator) {
        coordinator.tearDown(webView)
    }
}
#endif

@MainActor
private final class ClaudeLoginWebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private var onCode: (String) -> Void
    private var onLoadError: (Error?) -> Void
    private var progress: Binding<Double>
    private var isLoading: Binding<Bool>
    private var popup: Binding<WKWebView?>
    private weak var controller: ClaudeLoginController?
    private var hasDeliveredCode = false
    private var subscriptions = Set<AnyCancellable>()

    init(controller: ClaudeLoginController?, onCode: @escaping (String) -> Void, onLoadError: @escaping (Error?) -> Void, progress: Binding<Double>, isLoading: Binding<Bool>, popup: Binding<WKWebView?>) {
        self.onCode = onCode
        self.onLoadError = onLoadError
        self.progress = progress
        self.isLoading = isLoading
        self.popup = popup
        self.controller = controller
        super.init()
    }

    private func label(_ webView: WKWebView) -> String {
        webView === popup.wrappedValue ? "window" : "page"
    }

    func update(onCode: @escaping (String) -> Void, onLoadError: @escaping (Error?) -> Void, progress: Binding<Double>, isLoading: Binding<Bool>, popup: Binding<WKWebView?>) {
        self.onCode = onCode
        self.onLoadError = onLoadError
        self.progress = progress
        self.isLoading = isLoading
        self.popup = popup
    }

    func makeWebView(url: URL, proxy: ClaudeLoginProxy?) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.dataStore(for: proxy)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = Self.safariUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observe(webView)
        webView.load(URLRequest(url: url))
        return webView
    }

    func tearDown(_ webView: WKWebView) {
        subscriptions.removeAll()
        if let child = popup.wrappedValue {
            child.stopLoading()
            child.navigationDelegate = nil
            child.uiDelegate = nil
        }
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    private static func dataStore(for proxy: ClaudeLoginProxy?) -> WKWebsiteDataStore {
        let dataStore = WKWebsiteDataStore.nonPersistent()
        guard let proxy,
              !proxy.host.isEmpty,
              let rawPort = UInt16(exactly: proxy.port),
              let port = NWEndpoint.Port(rawValue: rawPort) else {
            return dataStore
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(proxy.host), port: port)
        let configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        if let username = proxy.username, !username.isEmpty {
            configuration.applyCredential(username: username, password: proxy.password ?? "")
        }
        dataStore.proxyConfigurations = [configuration]
        return dataStore
    }

    private static var safariUserAgent: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let safari = "\(Self.safariMajor(os.majorVersion)).\(os.minorVersion)"
        let desktop = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Safari/605.1.15"
#if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return desktop
        }
        var system = "\(os.majorVersion)_\(os.minorVersion)"
        if os.patchVersion > 0 {
            system += "_\(os.patchVersion)"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(system) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Mobile/15E148 Safari/604.1"
#else
        return desktop
#endif
    }

    private static func safariMajor(_ systemMajor: Int) -> Int {
#if os(macOS)
        switch systemMajor {
        case ..<14:
            return 16
        case 14:
            return 17
        case 15:
            return 18
        default:
            return systemMajor
        }
#else
        return systemMajor
#endif
    }

    private func observe(_ webView: WKWebView) {
        webView.publisher(for: \.estimatedProgress)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.progress.wrappedValue = value
            }
            .store(in: &subscriptions)

        webView.publisher(for: \.isLoading)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.isLoading.wrappedValue = value
            }
            .store(in: &subscriptions)

        webView.publisher(for: \.url)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] url in
                self?.inspect(url)
            }
            .store(in: &subscriptions)
    }

    private func inspect(_ url: URL?) {
        guard !hasDeliveredCode, let url, let code = Self.authorizationCode(in: url) else { return }
        hasDeliveredCode = true
        controller?.record("code received at \(ClaudeLoginController.place(url))")
        onCode(code)
    }

    private static func authorizationCode(in url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.path.contains("/oauth/code/callback"),
              let items = components.queryItems,
              let code = items.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            return nil
        }
        if let state = items.first(where: { $0.name == "state" })?.value, !state.isEmpty {
            return "\(code)#\(state)"
        }
        return code
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.targetFrame?.isMainFrame ?? true {
            controller?.record("\(label(webView)) → \(ClaudeLoginController.place(navigationAction.request.url))")
        }
        if let url = navigationAction.request.url, Self.authorizationCode(in: url) != nil {
            inspect(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        inspect(webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        inspect(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        controller?.record("\(label(webView)) loaded \(ClaudeLoginController.place(webView.url))")
        inspect(webView.url)
        onLoadError(nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        note(error, in: webView)
        report(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        note(error, in: webView)
        report(error)
    }

    private func note(_ error: Error, in webView: WKWebView) {
        let nsError = error as NSError
        let url = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? webView.url
        controller?.record("\(label(webView)) failed \(ClaudeLoginController.place(url)) (\(nsError.domain) \(nsError.code))")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        controller?.record("\(label(webView)) web process ended, reloading")
        webView.reload()
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        guard !hasDeliveredCode else { return }
        onLoadError(error)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, Self.authorizationCode(in: url) != nil {
            inspect(url)
            return nil
        }
        if let existing = popup.wrappedValue {
            controller?.record("new window reused → \(ClaudeLoginController.place(navigationAction.request.url))")
            existing.load(navigationAction.request)
            return nil
        }
        controller?.record("new window → \(ClaudeLoginController.place(navigationAction.request.url))")
        let child = WKWebView(frame: webView.bounds, configuration: configuration)
        child.customUserAgent = Self.safariUserAgent
        child.navigationDelegate = self
        child.uiDelegate = self
        child.publisher(for: \.url)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] url in
                self?.inspect(url)
            }
            .store(in: &subscriptions)
        popup.wrappedValue = child
        return child
    }

    func webViewDidClose(_ webView: WKWebView) {
        controller?.record("\(label(webView)) closed itself")
        guard webView === popup.wrappedValue else { return }
        webView.stopLoading()
        popup.wrappedValue = nil
    }
}

#Preview {
    ClaudeLoginWebView(url: URL(string: "https://claude.ai/login")!, proxy: nil, onCode: { _ in })
}
