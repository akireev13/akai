import SwiftUI

struct AddConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    var model: ConnectionsModel
    var onAdded: (HubConnection) -> Void

    @State private var name = ""
    @State private var nameEdited = false
    @State private var address = ""
    @State private var token = ""
    @State private var tokenHeader = "Authorization"
    @State private var transport = "http"
    @State private var submitting = false
    @State private var failure: ConnectionsFailure?
    @State private var attempted = false
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case name
        case address
        case token
        case header
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar(title: Text("Add a server"))

            ScrollView {
                VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {
                    if let failure {
                        ConnectionsMessageCard(tone: .failure, message: failure.message, detail: failure.detail) {
                            EmptyView()
                        }
                        .transition(.opacity)
                    }

                    serverSection
                    accessSection
                    advancedSection
                }
                .frame(maxWidth: ConnectionsLook.maxWidth)
                .padding(.horizontal, ConnectionsLook.pageInset)
                .padding(.top, ConnectionsLook.pageTop)
                .padding(.bottom, ConnectionsLook.pageBottom)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .onAppear {
            focus = .address
        }
#if os(iOS)
        .interactiveDismissDisabled(submitting)
#endif
#if os(macOS)
        .frame(minWidth: 440, idealWidth: 520, minHeight: 560, idealHeight: 620)
#endif
    }

    private func topBar(title: Text) -> some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    Text("Cancel")
                        .appFont(size: 16)
                        .foregroundStyle(Palette.text)
                }
                .buttonStyle(.plain)
                .disabled(submitting)

                Spacer()

                if submitting {
                    ConnectionsPending()
                } else {
                    Button(action: submit) {
                        Text("Add")
                            .appFont(size: 16, weight: .semibold)
                            .foregroundStyle(canSubmit ? Palette.primary : Palette.tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .keyboardShortcut(.defaultAction)
                }
            }

            HStack {
                Spacer()
                title
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Palette.text)
                Spacer()
            }
        }
        .padding()
    }

    private var serverSection: some View {
        ConnectionsSection(
            title: Text("Server"),
            footer: Text("The address is given by the service, for example https://mcp.notion.com/mcp. Only https addresses on the internet work.")
        ) {
            fieldRow(error: attempted || (!address.isEmpty && focus != .address) ? addressProblem : nil) {
                TextField(text: $address, prompt: Text(verbatim: "https://mcp.example.com/mcp")) {
                    Text("Address")
                }
                .focused($focus, equals: .address)
#if os(iOS)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
#endif
                .autocorrectionDisabled()
                .submitLabel(.next)
                .onSubmit { focus = .name }
                .onChange(of: address) { _, _ in
                    suggestName()
                }
            }

            ConnectionsSeparator()

            fieldRow(error: attempted || (nameEdited && focus != .name) ? nameProblem : nil) {
                TextField(text: nameBinding, prompt: Text("Name, for example notion")) {
                    Text("Name")
                }
                .focused($focus, equals: .name)
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .autocorrectionDisabled()
                .submitLabel(.next)
                .onSubmit { focus = .token }
            }
        }
    }

    private var accessSection: some View {
        ConnectionsSection(
            title: Text("Access"),
            footer: Text("Only for servers that give you a token. Leave it empty if the server signs you in on its own page. The token is kept on your AK.AI server and is never shown again.")
        ) {
            fieldRow(error: attempted || !token.isEmpty ? tokenProblem : nil) {
                SecureField(text: $token, prompt: Text("Token (optional)")) {
                    Text("Token")
                }
                .focused($focus, equals: .token)
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(submit)
            }
        }
    }

    private var advancedSection: some View {
        ConnectionsSection(
            title: Text("Advanced"),
            footer: Text("Most servers use HTTP. Change the header only if the server's instructions name another one.")
        ) {
            ConnectionsRowFrame {
                Text("Transport")
                    .appFont(size: ConnectionsLook.titleSize)
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Picker(selection: $transport) {
                    Text(verbatim: "HTTP").tag("http")
                    Text(verbatim: "SSE").tag("sse")
                } label: {
                    Text("Transport")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            ConnectionsSeparator()

            fieldRow(error: attempted || tokenHeader != "Authorization" ? headerProblem : nil) {
                HStack(spacing: ConnectionsLook.trailingGap) {
                    Text("Token header")
                        .appFont(size: ConnectionsLook.titleSize)
                        .foregroundStyle(Palette.text)

                    TextField(text: $tokenHeader, prompt: Text(verbatim: "Authorization")) {
                        Text("Token header")
                    }
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .focused($focus, equals: .header)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                }
            }
            .disabled(token.isEmpty)
            .opacity(token.isEmpty ? 0.45 : 1)
        }
    }

    private func fieldRow<Content: View>(error: String?, @ViewBuilder content: () -> Content) -> some View {
        ConnectionsRowFrame {
            VStack(alignment: .leading, spacing: 4) {
                content()
                    .appFont(size: ConnectionsLook.titleSize)
                    .foregroundStyle(Palette.text)
                    .textFieldStyle(.plain)

                if let error {
                    Text(verbatim: error)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { name },
            set: { value in
                name = value
                nameEdited = !value.isEmpty
            }
        )
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedHeader: String {
        let value = tokenHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "Authorization" : value
    }

    private var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var serverURL: URL? {
        Self.serverURL(address)
    }

    private var addressProblem: String? {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return String(localized: "Enter the server's address.")
        }
        if raw.lowercased().hasPrefix("http://") {
            return String(localized: "The address must start with https://")
        }
        if serverURL == nil {
            return String(localized: "This is not an address on the internet. Example: https://mcp.example.com/mcp")
        }
        return nil
    }

    private var nameProblem: String? {
        let value = trimmedName
        if value.isEmpty {
            return String(localized: "Enter a name.")
        }
        if value.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$", options: .regularExpression) == nil {
            return String(localized: "Up to 40 Latin letters, digits, - or _, starting with a letter or digit.")
        }
        return nil
    }

    private var tokenProblem: String? {
        let value = trimmedToken
        if value.count > 4000 || value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) {
            return String(localized: "This doesn't look like a token.")
        }
        return nil
    }

    private var headerProblem: String? {
        guard !trimmedToken.isEmpty else { return nil }
        if trimmedHeader.range(of: "^[A-Za-z0-9][A-Za-z0-9-]{0,63}$", options: .regularExpression) == nil {
            return String(localized: "A header name has Latin letters, digits and -, for example X-API-Key.")
        }
        return nil
    }

    private var canSubmit: Bool {
        !submitting && addressProblem == nil && nameProblem == nil && tokenProblem == nil && headerProblem == nil
    }

    private var headers: [String: String] {
        let value = trimmedToken
        guard !value.isEmpty else { return [:] }
        let field = trimmedHeader
        let lowered = value.lowercased()
        if field.caseInsensitiveCompare("Authorization") == .orderedSame, !lowered.hasPrefix("bearer "), !lowered.hasPrefix("basic ") {
            return [field: "Bearer \(value)"]
        }
        return [field: value]
    }

    private func suggestName() {
        guard !nameEdited, let host = serverURL?.host(percentEncoded: false) else {
            if !nameEdited {
                name = ""
            }
            return
        }
        name = Self.suggestedName(for: host)
    }

    private func submit() {
        withAnimation {
            attempted = true
        }
        guard canSubmit, let url = serverURL else { return }
        Haptics.shared.mediumTap()
        focus = nil
        submitting = true
        withAnimation {
            failure = nil
        }
        let name = trimmedName
        let transport = self.transport
        let headers = self.headers
        Task {
            do {
                if let created = try await model.add(name: name, url: url, transport: transport, headers: headers) {
                    onAdded(created)
                }
                submitting = false
                dismiss()
            } catch {
                AccountStore.shared.handle(error)
                withAnimation {
                    failure = ConnectionsFailure(error, while: .add)
                }
                submitting = false
            }
        }
    }

    static func serverURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }) else { return nil }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard let components = URLComponents(string: text),
              components.scheme?.lowercased() == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              host.contains("."),
              host != "localhost",
              ![".localhost", ".local", ".internal", ".lan", ".home.arpa"].contains(where: { host.hasSuffix($0) }),
              text.count <= 500,
              let url = components.url else {
            return nil
        }
        return url
    }

    static func suggestedName(for host: String) -> String {
        let skipped: Set<String> = ["www", "mcp", "api", "app", "server", "remote", "sse", "com", "net", "org", "io", "ai", "dev", "co", "cloud"]
        let labels = host.lowercased().split(separator: ".").map(String.init)
        let picked = labels.dropLast().first(where: { !skipped.contains($0) }) ?? labels.first ?? ""
        let cleaned = picked.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" || $0 == "_" }
        var result = ""
        result.unicodeScalars.append(contentsOf: cleaned)
        while let first = result.first, first == "-" || first == "_" {
            result.removeFirst()
        }
        return String(result.prefix(40))
    }
}
