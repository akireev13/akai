import SwiftUI
import WebKit

struct ClaudeConnectView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var reconnect: HubReconnect?
    @State private var loading = true
    @State private var submitting = false
    @State private var failure: String?
    @State private var manualCode = ""
    @State private var attempt = 0
    @State private var controller = ClaudeLoginController()
    @State private var pageError: String?
    @State private var relay: ClaudeLoginRelay?
    @State private var webProxy: ClaudeLoginProxy?
    @State private var webStore: WKWebsiteDataStore?
    @State private var showDetails = false
#if os(iOS)
    @State private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
#endif

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .task(id: attempt) {
            await start()
        }
        .task(id: reconnect?.proxy?.expiresAt) {
            await watchExpiry()
        }
        .onDisappear {
            relay?.stop()
            relay = nil
#if os(iOS)
            endBackgroundTask()
#endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
#if os(iOS)
                endBackgroundTask()
#endif
                relay?.revive()
                if webStore != nil {
                    BrowserSession.shared.revive()
                }
            case .background:
#if os(iOS)
                beginBackgroundTask()
#endif
            default:
                break
            }
        }
        .groupedSheet()
#if os(iOS)
        .interactiveDismissDisabled(submitting)
#endif
#if os(macOS)
        .frame(minWidth: 560, idealWidth: 720, minHeight: 640, idealHeight: 780)
#endif
    }

    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    Text("Cancel")
                        .appFont(size: 16)
                        .foregroundStyle(Color(.label))
                }

                Spacer()
            }

            HStack {
                Spacer()
                Text("Connect Claude")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }

    @ViewBuilder
    private var content: some View {
        if let reconnect {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sign in to Claude below and press “Authorize”. AK.AI connects by itself.")
                    Text("If Claude emails you a sign-in link, copy the link and press “Paste the link from the email”.")
                }
                .appFont(size: 14)
                .foregroundStyle(Color(.systemGray))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)
                .padding(.bottom, 12)

                Divider()
                    .overlay(Palette.border)

                ClaudeLoginWebView(url: reconnect.url, proxy: webProxy, store: webStore, controller: controller, onLoadError: { error in
                    withAnimation {
                        pageError = error.map { describe($0, proxy: reconnect.proxy) }
                    }
                }, onCode: { code in
                    submit(code)
                })
                .id(attempt)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if submitting {
                        connectingOverlay
                    } else if let pageError {
                        failureBanner(pageError)
                            .frame(maxWidth: 520)
                            .transition(.opacity)
                    }
                }

                Divider()
                    .overlay(Palette.border)

                if let failure {
                    failureBanner(failure)
                        .transition(.opacity)
                }

                codeRow
            }
        } else if loading {
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                Text("Starting Claude sign-in…")
                    .appFont(size: 14)
                    .foregroundStyle(Color(.systemGray))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack {
                Spacer()
                failureBanner(failure ?? String(localized: "Could not start the Claude sign-in."))
                    .frame(maxWidth: 520)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var connectingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Connecting Claude…")
                .appFont(size: 14)
                .foregroundStyle(Color(.label))
        }
        .padding(20)
        .background(Palette.groupedRow, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Palette.border, lineWidth: 1)
        }
        .transition(.opacity)
    }

    private var codeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: pasteEmailLink) {
                    Label("Paste the link from the email", systemImage: "envelope")
                        .appFont(size: 13)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(submitting)

                Spacer()

                Button(action: { withAnimation { showDetails.toggle() } }) {
                    Group {
                        if showDetails {
                            Text("Hide details")
                        } else {
                            Text("Details")
                        }
                    }
                    .appFont(size: 13)
                    .foregroundStyle(Color(.systemGray))
                }
                .buttonStyle(PlainButtonStyle())
            }

            if showDetails {
                details
            }

            codeField
        }
        .padding()
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(controller.events.suffix(10).enumerated()), id: \.offset) { _, event in
                Text(verbatim: event)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let upstream = webStore != nil ? BrowserSession.shared.lastFailure : relay?.lastFailure {
                Text(verbatim: "relay: " + upstream)
                    .lineLimit(2)
            }
        }
        .appFont(size: 11, design: .monospaced)
        .foregroundStyle(Color(.systemGray))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var codeField: some View {
        HStack(spacing: 10) {
            TextField("Paste the code from the page", text: $manualCode)
                .textFieldStyle(.plain)
                .appFont(size: 14)
                .autocorrectionDisabled()
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .submitLabel(.go)
                .onSubmit { submit(manualCode) }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 0.5))
                )

            Button(action: { submit(manualCode) }) {
                Group {
                    if submitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.white)
                    } else {
                        Text("Connect")
                    }
                }
                .appFont(size: 14, weight: .semibold)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(GrowingButton())
            .disabled(submitting || manualCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func failureBanner(_ message: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(message)
                .lineLimit(nil)
                .fontWeight(.medium)
                .appFont(size: 14)
                .foregroundStyle(Color(.label))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button(action: retry) {
                Label("Try again", systemImage: "arrow.clockwise")
                    .appFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
            .buttonStyle(GrowingButton())
            .disabled(submitting)
        }
        .padding()
        .background(colorScheme == .dark ? Color(hex: "3A1D1F") : Color(hex: "FDECEC"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(.systemRed).opacity(0.4), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding()
    }

#if os(iOS)
    private func beginBackgroundTask() {
        guard backgroundTask == .invalid, relay != nil || webStore != nil else { return }
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Claude sign-in") {
            UIApplication.shared.endBackgroundTask(task)
        }
        backgroundTask = task
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
#endif

    private func retry() {
        Haptics.shared.mediumTap()
        attempt += 1
    }

    private func start() async {
        guard let client = AccountStore.shared.client else {
            failure = HubError.notSignedIn.localizedDescription
            loading = false
            return
        }
        loading = true
        reconnect = nil
        pageError = nil
        controller.reset()
        relay?.stop()
        relay = nil
        webProxy = nil
        webStore = nil
        manualCode = ""
        withAnimation {
            failure = nil
        }
        do {
            let result = try await client.claudeReconnect()
            if result.proxy != nil, let route = try? await BrowserSession.shared.prepare(), route == .hub {
                if Task.isCancelled {
                    return
                }
                webStore = BrowserSession.shared.store(for: .hub)
            } else {
                let prepared = try await prepareProxy(result.proxy)
                if Task.isCancelled {
                    prepared.relay?.stop()
                    return
                }
                relay = prepared.relay
                webProxy = prepared.proxy
            }
            withAnimation {
                reconnect = result
            }
        } catch {
            if Task.isCancelled {
                return
            }
            AccountStore.shared.handle(error)
            withAnimation {
                failure = error.localizedDescription
            }
        }
        loading = false
    }

    private func watchExpiry() async {
        guard let expires = reconnect?.proxy?.expiresAt else { return }
        let delay = expires.timeIntervalSinceNow
        if delay > 0 {
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
        }
        guard !submitting else { return }
        relay?.stop()
        relay = nil
        withAnimation {
            reconnect = nil
            loading = false
            failure = String(localized: "This sign-in has expired. Start it again.")
        }
    }

    private func pasteEmailLink() {
        Haptics.shared.mediumTap()
        let text = Clipboard.shared.getText()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let url = Self.claudeLink(in: text) else {
            withAnimation {
                failure = String(localized: "Copy the sign-in link from Claude's email first, then tap here.")
            }
            return
        }
        withAnimation {
            failure = nil
        }
        controller.load(url)
    }

    private static func claudeLink(in text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return nil }
        let allowed = ["claude.ai", "claude.com", "anthropic.com"]
        guard allowed.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        if url.path.contains("/oauth/code/callback") {
            return nil
        }
        return url
    }

    private func submit(_ raw: String) {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let link = Self.claudeLink(in: code), controller.isReady {
            manualCode = ""
            controller.load(link)
            return
        }
        guard !code.isEmpty, !submitting, let client = AccountStore.shared.client else { return }
        submitting = true
        withAnimation {
            failure = nil
        }
        Task {
            do {
                let result = try await client.claudeCode(code)
                if result.ok {
                    await AccountStore.shared.refreshClaude(fresh: true)
                    Haptics.shared.mediumTap()
                    submitting = false
                    dismiss()
                    return
                }
                withAnimation {
                    failure = Self.message(for: result.reason)
                }
            } catch {
                AccountStore.shared.handle(error)
                withAnimation {
                    failure = error.localizedDescription
                }
            }
            submitting = false
        }
    }

    private struct ProxyFailure: LocalizedError {
        var errorDescription: String? {
            String(localized: "The server sent a sign-in proxy AK.AI cannot use.")
        }
    }

    private func prepareProxy(_ proxy: HubLoginProxy?) async throws -> (proxy: ClaudeLoginProxy?, relay: ClaudeLoginRelay?) {
        guard let proxy else { return (nil, nil) }
        let host = Self.proxyHost(proxy.host)
        guard proxy.usesTLS else {
            return (ClaudeLoginProxy(host: host, port: proxy.port, username: proxy.username, password: proxy.password), nil)
        }
        guard let relay = ClaudeLoginRelay(host: host, port: proxy.port, pin: proxy.trusted ? nil : proxy.certSHA256) else {
            throw ProxyFailure()
        }
        let port = try await relay.start()
        return (ClaudeLoginProxy(host: "127.0.0.1", port: Int(port), username: proxy.username, password: proxy.password), relay)
    }

    static func isLoopback(_ host: String) -> Bool {
        let value = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return value == "localhost" || value == "::1" || value == "0.0.0.0" || value.hasPrefix("127.")
    }

    static func proxyHost(_ host: String) -> String {
        guard isLoopback(host), let server = AccountStore.shared.credentials?.baseURL.host, !server.isEmpty, !isLoopback(server) else {
            return host
        }
        return server
    }

    private func describe(_ error: Error, proxy: HubLoginProxy?) -> String {
        let nsError = error as NSError
        var lines = [String(localized: "The Claude sign-in page did not open: \(nsError.localizedDescription)")]
        var details = "\(nsError.domain) \(nsError.code)"
        if let proxy {
            details += " · " + String(localized: "proxy \(Self.proxyHost(proxy.host)):\(String(proxy.port))")
        }
        lines.append(details)
        if let upstream = relay?.lastFailure {
            lines.append(String(localized: "Server proxy: \(upstream)"))
        }
        if let last = controller.events.last {
            lines.append(String(localized: "Last page: \(last)"))
        }
        return lines.joined(separator: "\n")
    }

    private static func message(for reason: String?) -> String {
        switch reason ?? "" {
        case "empty":
            return String(localized: "The code is empty. Copy it from the page and try again.")
        case "timeout":
            return String(localized: "Claude took too long to answer. Start the sign-in again.")
        case "no-login":
            return String(localized: "This sign-in has expired. Start it again.")
        default:
            return String(localized: "Claude did not accept the code. Start the sign-in again.")
        }
    }
}

#Preview {
    ClaudeConnectView()
}
