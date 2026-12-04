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
final class ClaudeLoginController {
    fileprivate weak var webView: WKWebView?

    var isReady: Bool {
        webView != nil
    }

    func load(_ url: URL) {
        webView?.load(URLRequest(url: url))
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

    var body: some View {
        ClaudeLoginWebContainer(
            url: url,
            proxy: proxy,
            controller: controller,
            onLoadError: { error in onLoadError(error) },
            onCode: { code in onCode(code) },
            progress: $progress,
            isLoading: $isLoading
        )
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
}

#if os(iOS)
extension ClaudeLoginWebContainer: UIViewRepresentable {
    func makeCoordinator() -> ClaudeLoginWebCoordinator {
        ClaudeLoginWebCoordinator(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView(url: url, proxy: proxy)
        controller?.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: ClaudeLoginWebCoordinator) {
        coordinator.tearDown(webView)
    }
}
#elseif os(macOS)
extension ClaudeLoginWebContainer: NSViewRepresentable {
    func makeCoordinator() -> ClaudeLoginWebCoordinator {
        ClaudeLoginWebCoordinator(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = context.coordinator.makeWebView(url: url, proxy: proxy)
        controller?.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCode: onCode, onLoadError: onLoadError, progress: $progress, isLoading: $isLoading)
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
    private var hasDeliveredCode = false
    private var subscriptions = Set<AnyCancellable>()

    init(onCode: @escaping (String) -> Void, onLoadError: @escaping (Error?) -> Void, progress: Binding<Double>, isLoading: Binding<Bool>) {
        self.onCode = onCode
        self.onLoadError = onLoadError
        self.progress = progress
        self.isLoading = isLoading
        super.init()
    }

    func update(onCode: @escaping (String) -> Void, onLoadError: @escaping (Error?) -> Void, progress: Binding<Double>, isLoading: Binding<Bool>) {
        self.onCode = onCode
        self.onLoadError = onLoadError
        self.progress = progress
        self.isLoading = isLoading
    }

    func makeWebView(url: URL, proxy: ClaudeLoginProxy?) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.dataStore(for: proxy)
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
        inspect(webView.url)
        onLoadError(nil)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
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
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

#Preview {
    ClaudeLoginWebView(url: URL(string: "https://claude.ai/login")!, proxy: nil, onCode: { _ in })
}
