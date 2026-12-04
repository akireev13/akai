import SwiftUI

struct ClaudeConnectView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reconnect: HubReconnect?
    @State private var loading = true
    @State private var submitting = false
    @State private var failure: String?
    @State private var manualCode = ""
    @State private var attempt = 0
    @State private var controller = ClaudeLoginController()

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
                        .font(.system(size: 16))
                        .foregroundStyle(Color(.label))
                }

                Spacer()
            }

            HStack {
                Spacer()
                Text("Connect Claude")
                    .font(.system(size: 16))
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
                if let steps = reconnect.steps, !steps.isEmpty {
                    Text(steps)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(.systemGray))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                }

                Divider()

                ClaudeLoginWebView(url: reconnect.url, proxy: Self.loginProxy(reconnect.proxy), controller: controller, onCode: { code in
                    submit(code)
                })
                .id(attempt)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if submitting {
                        connectingOverlay
                    }
                }

                Divider()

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
                    .font(.system(size: 14))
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
                .font(.system(size: 14))
                .foregroundStyle(Color(.label))
        }
        .padding(20)
        .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
        }
        .transition(.opacity)
    }

    private var codeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: pasteEmailLink) {
                Label("Paste the link from the email", systemImage: "envelope")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(submitting)

            codeField
        }
        .padding()
    }

    private var codeField: some View {
        HStack(spacing: 10) {
            TextField("Paste the code from the page", text: $manualCode)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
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
                        .strokeBorder(Color.gray2Custom, style: StrokeStyle(lineWidth: 0.5))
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
                .font(.system(size: 14, weight: .semibold))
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
                .font(.system(size: 14))
                .foregroundStyle(Color(.label))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button(action: retry) {
                Label("Try again", systemImage: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
            .buttonStyle(GrowingButton())
            .disabled(submitting)
        }
        .padding()
        .background(Color(.systemRed).opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(.systemRed).opacity(0.2), lineWidth: 1)
        }
        .padding()
    }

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
        manualCode = ""
        withAnimation {
            failure = nil
        }
        do {
            let result = try await client.claudeReconnect()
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

    private static func loginProxy(_ proxy: HubLoginProxy?) -> ClaudeLoginProxy? {
        guard let proxy else { return nil }
        return ClaudeLoginProxy(host: proxy.host, port: proxy.port, username: proxy.username, password: proxy.password, certSHA256: proxy.certSHA256, usesTLS: proxy.usesTLS)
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
