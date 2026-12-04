import SwiftUI

struct SignInView: View {
    private enum Method: Hashable {
        case google
        case code
        case scan
        case paste
    }

    private enum Field: Hashable {
        case code
        case server
    }

    private struct Failure: Equatable {
        let method: Method
        let message: String
    }

    @AppStorage("serverURL") private var serverURL: String = AkaiServer.defaultBaseURL.absoluteString
    @State private var busy: Method?
    @State private var failure: Failure?
    @State private var codeExpanded = false
    @State private var code = ""
    @State private var editingServer = false
    @State private var serverText = ""
    @State private var serverError: String?
    @State private var visibleItems = Set<Int>()
#if os(iOS)
    @State private var showScanner = false
#endif
    @FocusState private var focusedField: Field?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 25) {
                    Spacer(minLength: 0)
                    hero
                    cards
                    Spacer(minLength: 0)
                    serverFooter
                }
                .padding()
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            for index in methods.indices {
                DispatchQueue.main.async {
                    visibleItems.insert(index)
                }
            }
        }
#if os(iOS)
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerView { text in
                showScanner = false
                pair(fromText: text, method: .scan)
            }
        }
#endif
    }

    private var hero: some View {
        VStack(spacing: 6) {
            Text(verbatim: "Akai")
                .font(Font.system(size: 46, weight: .thin))
                .multilineTextAlignment(.center)
                .enchantify()

            Text("Your Claude on every device")
                .font(.system(size: 15))
                .foregroundStyle(Color(.systemGray))
                .multilineTextAlignment(.center)
        }
    }

    private var methods: [Method] {
        var list: [Method] = []
        if AccountStore.googleAvailable {
            list.append(.google)
        }
        list.append(.code)
#if os(iOS)
        list.append(.scan)
#else
        list.append(.paste)
#endif
        return list
    }

    private var cards: some View {
        VStack(spacing: 15) {
            ForEach(methods.indices, id: \.self) { index in
                card(for: methods[index], index: index)
            }
        }
        .frame(maxWidth: 420)
        .disabled(busy != nil)
    }

    private func card(for method: Method, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: { tap(method) }) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        title(for: method)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.labelCustom)
                            .multilineTextAlignment(.leading)

                        caption(for: method)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(.systemGray))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    if busy == method {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: icon(for: method))
                            .imageScale(.medium)
                            .foregroundStyle(Color(.systemGray))
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if method == .code && codeExpanded {
                codeEntry
                    .transition(.opacity)
            }

            if let failure, failure.method == method {
                Text(failure.message)
                    .font(.system(size: 14))
                    .foregroundStyle(Color(.systemRed))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
        }
        .opacity(busy != nil && busy != method ? 0.6 : 1)
        .opacity(visibleItems.contains(index) ? 1 : 0)
        .animation(.easeOut(duration: 0.3).delay(0.2 * Double(index)), value: visibleItems)
    }

    private var codeEntry: some View {
        HStack(spacing: 10) {
            TextField(text: $code, prompt: Text(verbatim: "ABCD-EFGH")) {
                Text("Code")
            }
            .textFieldStyle(.plain)
            .font(.system(size: 17, weight: .medium, design: .monospaced))
            .autocorrectionDisabled()
#if os(iOS)
            .textInputAutocapitalization(.characters)
            .keyboardType(.asciiCapable)
#endif
            .focused($focusedField, equals: .code)
            .submitLabel(.go)
            .onSubmit(submitCode)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.bgCustom, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
            }

            Button(action: submitCode) {
                Text("Continue")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(GrowingButton())
            .disabled(!codeComplete)
            .opacity(codeComplete ? 1 : 0.5)
        }
        .onChange(of: code) { _, value in
            let formatted = Self.formatCode(value)
            if formatted != value {
                code = formatted
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                focusedField = .code
            }
        }
    }

    private var serverFooter: some View {
        VStack(spacing: 10) {
            Button(action: toggleServerEditor) {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .imageScale(.small)
                    Text("Server: \(serverHost)")
                }
                .font(.system(size: 13))
                .foregroundStyle(Color(.systemGray))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if editingServer {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        TextField("Server address", text: $serverText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .autocorrectionDisabled()
#if os(iOS)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
#endif
                            .focused($focusedField, equals: .server)
                            .submitLabel(.done)
                            .onSubmit(saveServer)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
                            }

                        Button(action: saveServer) {
                            Text("Save")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.accentColor, in: Capsule())
                        }
                        .buttonStyle(GrowingButton())
                    }

                    if let serverError {
                        Text(serverError)
                            .font(.system(size: 14))
                            .foregroundStyle(Color(.systemRed))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 420)
                .transition(.opacity)
            }
        }
        .disabled(busy != nil)
    }

    private func title(for method: Method) -> Text {
        switch method {
        case .google:
            return Text("Sign in with Google")
        case .code:
            return Text("Enter a code")
        case .scan:
            return Text("Scan QR code")
        case .paste:
            return Text("Paste a link")
        }
    }

    private func caption(for method: Method) -> Text {
        switch method {
        case .google:
            return Text("Use the Google account your admin allowed")
        case .code:
            return Text("Eight characters from your admin or another device")
        case .scan:
            return Text("Point the camera at the code on another device")
        case .paste:
            return Text("Copy the pairing link, then click here")
        }
    }

    private func icon(for method: Method) -> String {
        switch method {
        case .google:
            return "g.circle"
        case .code:
            return "keyboard"
        case .scan:
            return "qrcode.viewfinder"
        case .paste:
            return "doc.on.clipboard"
        }
    }

    private var server: URL {
        AkaiServer.normalized(serverURL) ?? AkaiServer.defaultBaseURL
    }

    private var serverHost: String {
        let url = server
        guard let host = url.host else { return url.absoluteString }
        if let port = url.port {
            return "\(host):\(port)"
        }
        return host
    }

    private var codeComplete: Bool {
        Self.formatCode(code).filter { $0 != "-" }.count == 8
    }

    private func tap(_ method: Method) {
        switch method {
        case .google:
            let server = self.server
            run(.google) {
                try await AccountStore.shared.signInWithGoogle(server: server)
            }
        case .code:
            Haptics.shared.mediumTap()
            withAnimation(.easeOut(duration: 0.2)) {
                codeExpanded.toggle()
                if failure?.method == .code {
                    failure = nil
                }
            }
        case .scan:
#if os(iOS)
            Haptics.shared.mediumTap()
            withAnimation {
                failure = nil
            }
            showScanner = true
#else
            break
#endif
        case .paste:
            pair(fromText: Clipboard.shared.getText() ?? "", method: .paste)
        }
    }

    private func submitCode() {
        guard codeComplete, busy == nil else { return }
        let value = code
        let server = self.server
        focusedField = nil
        run(.code) {
            try await AccountStore.shared.pair(server: server, code: value, invite: nil)
        }
    }

    private func pair(fromText text: String, method: Method) {
        guard let target = Self.pairingTarget(from: text) else {
            let message: String
            if method == .scan {
                message = String(localized: "This QR code is not an Akai pairing code.")
            } else {
                message = String(localized: "The clipboard has no Akai pairing link. Copy the link on another device first.")
            }
            withAnimation {
                failure = Failure(method: method, message: message)
            }
            return
        }
        run(method) {
            try await AccountStore.shared.pair(server: target.server, code: target.code, invite: target.invite)
        }
    }

    private func run(_ method: Method, _ work: @escaping () async throws -> Void) {
        guard busy == nil else { return }
        Haptics.shared.mediumTap()
        withAnimation {
            busy = method
            failure = nil
        }
        Task {
            do {
                try await work()
            } catch GoogleAuthError.cancelled {
            } catch {
                withAnimation {
                    failure = Failure(method: method, message: error.localizedDescription)
                }
            }
            withAnimation {
                busy = nil
            }
        }
    }

    private func toggleServerEditor() {
        let opening = !editingServer
        if opening {
            serverText = serverURL
        }
        withAnimation(.easeOut(duration: 0.2)) {
            serverError = nil
            editingServer = opening
        }
        if opening {
            DispatchQueue.main.async {
                focusedField = .server
            }
        } else {
            focusedField = nil
        }
    }

    private func saveServer() {
        guard let url = AkaiServer.normalized(serverText) else {
            withAnimation {
                serverError = String(localized: "This does not look like a server address.")
            }
            return
        }
        serverURL = url.absoluteString
        focusedField = nil
        withAnimation(.easeOut(duration: 0.2)) {
            serverError = nil
            editingServer = false
        }
    }

    private static func formatCode(_ text: String) -> String {
        let characters = Array(text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8))
        guard characters.count > 4 else { return String(characters) }
        return String(characters[0..<4]) + "-" + String(characters[4...])
    }

    nonisolated static func pairingTarget(from text: String) -> (server: URL, invite: String?, code: String?)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased() else { return nil }

        if scheme == "akai" {
            let items = components.queryItems ?? []
            func value(_ name: String) -> String? {
                guard let found = items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines), !found.isEmpty else {
                    return nil
                }
                return found
            }
            if let link = value("link") {
                return pairingTarget(from: link)
            }
            let server = value("server").flatMap { AkaiServer.normalized($0) } ?? AkaiServer.defaultBaseURL
            if let code = value("code") {
                return (server: server, invite: nil, code: code)
            }
            if let invite = value("invite") ?? value("token") {
                return (server: server, invite: invite, code: nil)
            }
            return nil
        }

        guard scheme == "https" || scheme == "http", let url = components.url, url.host != nil, let server = AkaiServer.root(of: url) else {
            return nil
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let index = parts.lastIndex(of: "i"), index + 1 < parts.count else { return nil }
        let token = parts[index + 1]
        guard !token.isEmpty else { return nil }
        return (server: server, invite: token, code: nil)
    }
}

#Preview {
    SignInView()
}
