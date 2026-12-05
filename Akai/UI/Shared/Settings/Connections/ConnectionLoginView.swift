import SwiftUI
import WebKit
import Combine

struct ConnectionLoginView: View {
    let login: ConnectionWebLogin
    var onCallback: (String) -> Void
    var onCancel: () -> Void

    @State private var progress: Double = 0
    @State private var loading = true
    @State private var pageError: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            header

            ZStack(alignment: .top) {
                ConnectionLoginWebView(
                    url: login.url,
                    callback: login.callback,
                    onCallback: onCallback,
                    onError: { message in
                        withAnimation {
                            pageError = message
                        }
                    },
                    progress: $progress,
                    loading: $loading
                )
                .id(attempt)

                if loading {
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(Palette.primary)
                        .controlSize(.small)
                        .transition(.opacity)
                        .accessibilityLabel(Text("Loading"))
                }

                if let pageError {
                    ConnectionsMessageCard(tone: .failure, message: String(localized: "Couldn't open the sign-in page."), detail: pageError) {
                        Button(action: retry) {
                            ConnectionsCapsule(title: Text("Try again"), prominent: false)
                        }
                        .buttonStyle(PrimaryDiscStyle())
                    }
                    .padding(ConnectionsLook.pageInset)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: loading)
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
#if os(macOS)
        .frame(minWidth: 560, idealWidth: 720, minHeight: 640, idealHeight: 780)
#endif
    }

    private var header: some View {
        ZStack {
            HStack {
                Button(action: onCancel) {
                    Text("Cancel")
                        .appFont(size: 16)
                        .foregroundStyle(Palette.text)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)

                Spacer()
            }

            HStack {
                Spacer(minLength: 80)
                Text("Sign in to \(login.title)")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 80)
            }
        }
        .padding()
    }

    private func retry() {
        withAnimation {
            pageError = nil
        }
        progress = 0
        loading = true
        attempt += 1
    }
}

private struct ConnectionLoginWebView {
    let url: URL
    let callback: String
    let onCallback: (String) -> Void
    let onError: (String?) -> Void
    @Binding var progress: Double
    @Binding var loading: Bool
}

#if os(iOS)
extension ConnectionLoginWebView: UIViewRepresentable {
    func makeCoordinator() -> ConnectionLoginCoordinator {
        ConnectionLoginCoordinator(callback: callback, onCallback: onCallback, onError: onError, progress: $progress, loading: $loading)
    }

    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(url: url)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCallback: onCallback, onError: onError, progress: $progress, loading: $loading)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: ConnectionLoginCoordinator) {
        coordinator.tearDown(webView)
    }
}
#elseif os(macOS)
extension ConnectionLoginWebView: NSViewRepresentable {
    func makeCoordinator() -> ConnectionLoginCoordinator {
        ConnectionLoginCoordinator(callback: callback, onCallback: onCallback, onError: onError, progress: $progress, loading: $loading)
    }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView(url: url)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(onCallback: onCallback, onError: onError, progress: $progress, loading: $loading)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: ConnectionLoginCoordinator) {
        coordinator.tearDown(webView)
    }
}
#endif

@MainActor
private final class ConnectionLoginCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let callback: String
    private let callbackURL: URL?
    private var onCallback: (String) -> Void
    private var onError: (String?) -> Void
    private var progress: Binding<Double>
    private var loading: Binding<Bool>
    private var subscriptions = Set<AnyCancellable>()
    private var delivered = false

    init(callback: String, onCallback: @escaping (String) -> Void, onError: @escaping (String?) -> Void, progress: Binding<Double>, loading: Binding<Bool>) {
        self.callback = callback
        self.callbackURL = URL(string: callback)
        self.onCallback = onCallback
        self.onError = onError
        self.progress = progress
        self.loading = loading
        super.init()
    }

    func update(onCallback: @escaping (String) -> Void, onError: @escaping (String?) -> Void, progress: Binding<Double>, loading: Binding<Bool>) {
        self.onCallback = onCallback
        self.onError = onError
        self.progress = progress
        self.loading = loading
    }

    func makeWebView(url: URL) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.applicationNameForUserAgent = Self.safariSuffix
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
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
                self?.loading.wrappedValue = value
            }
            .store(in: &subscriptions)
        webView.load(URLRequest(url: url))
        return webView
    }

    func tearDown(_ webView: WKWebView) {
        subscriptions.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    private func isCallback(_ url: URL) -> Bool {
        if url.absoluteString.hasPrefix(callback + "?") || url.absoluteString == callback {
            return true
        }
        guard let expected = callbackURL,
              url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              host == "localhost" || host == "127.0.0.1",
              url.port == expected.port,
              url.path == expected.path else {
            return false
        }
        return true
    }

    private func deliver(_ url: URL) {
        guard !delivered else { return }
        delivered = true
        onCallback(url.absoluteString)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if let url = navigationAction.request.url, isCallback(url) {
            deliver(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard let url = webView.url, isCallback(url) else { return }
        webView.stopLoading()
        deliver(url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onError(nil)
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

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if isCallback(url) {
                deliver(url)
            } else {
                webView.load(navigationAction.request)
            }
        }
        return nil
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        if let failing = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL, isCallback(failing) {
            deliver(failing)
            return
        }
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        guard !delivered else { return }
        onError(nsError.localizedDescription)
    }

    private static var safariSuffix: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
#if os(iOS)
        return "Version/\(os.majorVersion).\(os.minorVersion) Mobile/15E148 Safari/604.1"
#else
        let major: Int
        switch os.majorVersion {
        case ..<14:
            major = 16
        case 14:
            major = 17
        case 15:
            major = 18
        default:
            major = os.majorVersion
        }
        return "Version/\(major).\(os.minorVersion) Safari/605.1.15"
#endif
    }
}
