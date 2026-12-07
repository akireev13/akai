import SwiftUI
import WebKit
import Combine
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
@Observable
final class BrowserPage {
    let start: URL
    let callback: String?
    @ObservationIgnored var onCallback: (String) -> Void = { _ in }

    private(set) var route: BrowserSession.Route?
    private(set) var setupFailure: String?
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var hasOnlySecureContent = false
    var failure: String?
    var popup: WKWebView?

    @ObservationIgnored private(set) weak var webView: WKWebView?
    @ObservationIgnored private var subscriptions = Set<AnyCancellable>()
    @ObservationIgnored private var delivered = false
    @ObservationIgnored private var lastFailedURL: URL?

    var failedURL: URL? {
        lastFailedURL
    }

    init(start: URL, callback: String? = nil) {
        self.start = start
        self.callback = callback
        url = start
    }

    var shownURL: URL? {
        url.map(BrowserBox.shown)
    }

    var host: String {
        guard let shown = shownURL, let host = shown.host(percentEncoded: false), !host.isEmpty else {
            return shownURL?.absoluteString ?? ""
        }
        if BrowserBox.isBox(url) {
            return shown.port.map { "\(host):\($0)" } ?? host
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    func request(for target: URL) -> URLRequest {
        URLRequest(url: route == .hub ? BrowserBox.inside(target) ?? target : target)
    }

    var isSecure: Bool {
        url?.scheme?.lowercased() == "https"
    }

    func prepare() async {
        setupFailure = nil
        do {
            route = try await BrowserSession.shared.prepare()
        } catch {
            route = nil
            setupFailure = error.localizedDescription
        }
    }

    func retrySetup() {
        route = nil
        Task {
            await prepare()
        }
    }

    func attach(_ webView: WKWebView) {
        self.webView = webView
        subscriptions.removeAll()
        webView.publisher(for: \.url)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                guard let self, let value else { return }
                self.url = value
                self.inspect(value)
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.title)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.title = value ?? ""
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.canGoBack)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.canGoBack = value
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.canGoForward)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.canGoForward = value
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.isLoading)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.isLoading = value
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.estimatedProgress)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.progress = value
            }
            .store(in: &subscriptions)
        webView.publisher(for: \.hasOnlySecureContent)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                self?.hasOnlySecureContent = value
            }
            .store(in: &subscriptions)
    }

    func detach() {
        subscriptions.removeAll()
        popup?.stopLoading()
        popup = nil
        webView?.stopLoading()
        webView = nil
    }

    func load(_ target: URL) {
        failure = nil
        url = target
        webView?.load(request(for: target))
    }

    func go(to text: String) {
        guard let target = Self.destination(for: text) else { return }
        load(target)
    }

    func goBack() {
        failure = nil
        webView?.goBack()
    }

    func goForward() {
        failure = nil
        webView?.goForward()
    }

    func reload() {
        failure = nil
        if let webView, webView.url != nil {
            webView.reload()
        } else {
            load(lastFailedURL ?? url ?? start)
        }
    }

    func stop() {
        webView?.stopLoading()
    }

    func closePopup() {
        popup?.stopLoading()
        popup = nil
    }

    func isCallback(_ target: URL) -> Bool {
        guard let callback, !callback.isEmpty else { return false }
        return target.absoluteString.hasPrefix(callback + "?")
    }

    @discardableResult
    func inspect(_ target: URL) -> Bool {
        guard isCallback(target) else { return false }
        if !delivered {
            delivered = true
            webView?.stopLoading()
            onCallback(target.absoluteString)
        }
        return true
    }

    var hasDelivered: Bool {
        delivered
    }

    func report(_ error: Error, in webView: WKWebView) {
        let nsError = error as NSError
        if let failing = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL {
            if inspect(failing) {
                return
            }
            lastFailedURL = failing
        }
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        if nsError.domain == "WebKitErrorDomain" && (nsError.code == 102 || nsError.code == 204) {
            return
        }
        guard !delivered, webView === self.webView else { return }
        var text = nsError.localizedDescription
        if route == .hub, let relay = BrowserSession.shared.lastFailure, !relay.isEmpty {
            text += "\n" + relay
        }
        failure = text
    }

    func finished() {
        failure = nil
        lastFailedURL = nil
    }

    static func destination(for text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil {
            return url
        }
        if !value.contains(" "), let url = BrowserBox.typed(value) {
            return url
        }
        if !value.contains(" "), value.contains("."), let url = URL(string: "https://" + value), let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") {
            return url
        }
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: value)]
        return components?.url
    }
}
