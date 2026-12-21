import SwiftUI

struct ConnectionsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = ConnectionsModel()
    @State private var showAdd = false
    @State private var pendingRemoval: HubConnection?
    @State private var pendingForget: HubMacSummary?
    @State private var loginAfterAdd: HubConnection?

    var body: some View {
        VStack(spacing: 0) {
#if os(macOS)
            header
#endif

            content
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .navigationTitle("Connections")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                reloadButton
            }
        }
#else
        .navigationBarBackButtonHidden(true)
#endif
        .task {
            if AccountStore.shared.claude == nil {
                await AccountStore.shared.refreshClaude()
            }
        }
        .task {
            await model.load()
        }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation {
                model.notice = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ConnectionsModel.changed)) { _ in
            Task {
                await model.load(fresh: true)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await model.returnedFromBrowser()
                }
            }
        }
#if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await model.returnedFromBrowser()
            }
        }
#endif
        .sheet(isPresented: $showAdd, onDismiss: startLoginAfterAdd) {
            AddConnectionView(model: model) { created in
                if created.status == .needsAuth {
                    loginAfterAdd = created
                }
            }
        }
        .sheet(item: $model.webLogin) { login in
            ConnectionLoginView(login: login) { callback in
                model.webLogin = nil
                Task {
                    await model.finishLogin(login, callback: callback)
                }
            } onCancel: {
                model.cancelLogin()
            }
        }
        .confirmationDialog("Remove this server?", isPresented: removalBinding, titleVisibility: .visible, presenting: pendingRemoval) { connection in
            Button("Remove", role: .destructive) {
                Haptics.shared.mediumTap()
                Task {
                    await model.remove(connection)
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: { connection in
            Text("\(connection.title) will be removed and signed out. Claude will stop using it.")
        }
    }

#if os(macOS)
    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Settings")
                    }
                    .appFont(size: 16)
                    .foregroundStyle(Palette.text)
                }
                .buttonStyle(.plain)

                Spacer()

                reloadButton
            }

            HStack {
                Spacer()
                Text("Connections")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Palette.text)
                Spacer()
            }
        }
        .padding()
    }
#endif

    @ViewBuilder
    private var reloadButton: some View {
        if model.loading && model.loaded {
            ConnectionsPending()
        } else {
            Button(action: reload) {
                Image(systemName: "arrow.clockwise")
                    .appFont(size: Metrics.type(16), weight: .medium)
                    .foregroundStyle(Palette.text)
            }
            .buttonStyle(.plain)
            .disabled(model.loading)
            .help(Text("Check again"))
            .accessibilityLabel(Text("Check again"))
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {
                accountSection

                if let failure = model.failure {
                    ConnectionsMessageCard(tone: .failure, message: failure.message, detail: failure.detail) {
                        closeButton { model.failure = nil }
                    }
                    .transition(.opacity)
                }

                if let notice = model.notice {
                    ConnectionsMessageCard(tone: .success, message: notice) {
                        closeButton { model.notice = nil }
                    }
                    .transition(.opacity)
                }

                if !model.loaded {
                    loadingCard
                } else if let loadFailure = model.loadFailure, model.connections.isEmpty {
                    ConnectionsMessageCard(tone: .failure, message: loadFailure.message, detail: loadFailure.detail) {
                        Button(action: reload) {
                            ConnectionsCapsule(title: Text("Try again"), prominent: false)
                        }
                        .buttonStyle(PressStyle())
                        .disabled(model.loading)
                    }
                } else {
                    claudeSection
                    computersSection
                    ownSection
                    confirmNote
                }
            }
            .frame(maxWidth: ConnectionsLook.maxWidth)
            .padding(.horizontal, ConnectionsLook.pageInset)
            .padding(.top, ConnectionsLook.pageTop)
            .padding(.bottom, ConnectionsLook.pageBottom)
            .frame(maxWidth: .infinity)
        }
#if os(iOS)
        .refreshable {
            await model.load(fresh: true)
        }
#endif
        .confirmationDialog("Forget this Mac?", isPresented: forgetBinding, titleVisibility: .visible, presenting: pendingForget) { mac in
            Button("Forget", role: .destructive) {
                Haptics.shared.mediumTap()
                Task {
                    await model.forget(mac)
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: { mac in
            Text("Claude will stop using \(mac.name). It connects again only when access is turned on in AK.AI on that Mac. Files Claude brought over from it stay in your files.")
        }
    }

    private var macSupported: Bool {
        SpeechCapabilities.shared.flag("hub_mac") == true
    }

    @ViewBuilder
    private var computersSection: some View {
        let items = model.macConnections
        if !items.isEmpty || macSupported {
            ConnectionsSection(
                title: Text("Computers"),
                footer: Text("Claude can use a Mac while AK.AI runs there with access turned on. Commands and changes ask you first while “Ask for confirmation” is on.")
            ) {
                if items.isEmpty {
                    ConnectionsRowFrame {
                        ConnectionsGlyph(systemImage: "laptopcomputer")
#if os(macOS)
                        ConnectionsTexts(title: Text("This Mac is not connected"), subtitle: Text("Turn on access to let Claude use its folders and run commands."))
#else
                        ConnectionsTexts(title: Text("No Mac yet"), subtitle: Text("Open AK.AI on your Mac and turn on Settings → Access to this Mac."))
#endif
                    }
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, connection in
                        if index > 0 {
                            ConnectionsSeparator()
                        }
                        ConnectionRow(
                            connection: connection,
                            busy: model.busy.contains(connection.name) || connection.macs.contains { model.busy.contains("mac:" + $0.id) },
                            saving: model.saving.contains(connection.name),
                            onConfirm: { setConfirm(connection, $0) },
                            onLogin: { },
                            onForget: { pendingForget = $0 }
                        )
                    }
                }
#if os(macOS)
                ConnectionsSeparator()
                NavigationLink {
                    MacAccessView(backTitle: "Connections")
                } label: {
                    ConnectionsRowFrame {
                        ConnectionsGlyph(systemImage: "gearshape")
                        ConnectionsTexts(title: Text("Access to this Mac"), subtitle: Text(MacAccessStatusRow.title(MacAccess.shared.enabled ? MacAccess.shared.state : .off)))
                        Image(systemName: "chevron.right")
                            .appFont(size: Metrics.type(13), weight: .semibold)
                            .foregroundStyle(Palette.tertiaryText)
                            .padding(.leading, ConnectionsLook.trailingGap)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
#endif
            }
        }
    }

    private var forgetBinding: Binding<Bool> {
        Binding(
            get: { pendingForget != nil },
            set: { presented in
                if !presented {
                    pendingForget = nil
                }
            }
        )
    }

    @ViewBuilder
    private var accountSection: some View {
        if let claude = AccountStore.shared.claude, claude.connected, let email = claude.email, !email.isEmpty {
            ConnectionsSection {
                ConnectionsRowFrame {
                    ConnectionsGlyph(systemImage: "person.crop.circle")
                    ConnectionsTexts(title: Text("Claude account: \(email)"), subtitle: Text("Connectors and skills come from this account."))
                }
            }
        }
    }

    private var loadingCard: some View {
        ConnectionsSection {
            ConnectionsRowFrame {
                ConnectionsTexts(title: Text("Checking connections…"), subtitle: Text("The server asks every connection, which takes a few seconds."))
                ConnectionsPending()
                    .padding(.leading, ConnectionsLook.trailingGap)
            }
        }
    }

    private var claudeSection: some View {
        ConnectionsSection(
            title: Text("From your Claude account"),
            footer: Text("New connectors are added and removed at claude.ai → Settings → Connectors.")
        ) {
            Button(action: model.manageAtClaude) {
                Text("Manage")
                    .appFont(size: Metrics.type(17))
                    .foregroundStyle(Palette.primary)
                    .padding(.horizontal, 14)
                    .scaledFrame(height: Metrics.control)
                    .modifier(GlassCapsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Manage connectors at claude.ai"))
            .accessibilityIdentifier("connections.manage")
        } content: {
            let items = model.claudeConnections
            if items.isEmpty {
                ConnectionsRowFrame {
                    ConnectionsGlyph(systemImage: "puzzlepiece.extension")
                    ConnectionsTexts(title: claudeEmptyTitle, subtitle: claudeEmptySubtitle)
                }
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, connection in
                    if index > 0 {
                        ConnectionsSeparator()
                    }
                    ConnectionRow(
                        connection: connection,
                        busy: model.busy.contains(connection.name),
                        saving: model.saving.contains(connection.name),
                        onConfirm: { setConfirm(connection, $0) },
                        onLogin: { login(connection) }
                    )
                }
            }
        }
    }

    private var ownSection: some View {
        let items = model.ownConnections
        return ConnectionsSection(
            title: Text("Your servers"),
            footer: Text("Remote MCP servers added by their https address. Claude finds their tools by itself; a new connection works from the next message.")
        ) {
            if !items.isEmpty {
                Button(action: openAdd) {
                    Text("Add")
                        .appFont(size: Metrics.type(17))
                        .foregroundStyle(Palette.primary)
                        .padding(.horizontal, 14)
                        .scaledFrame(height: Metrics.control)
                        .modifier(GlassCapsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Text("Add a server"))
            }
        } content: {
            if items.isEmpty {
                Button(action: openAdd) {
                    ConnectionsRowFrame {
                        ConnectionsGlyph(systemImage: "server.rack")
                        ConnectionsTexts(title: Text("No servers yet"), subtitle: Text("Add a remote MCP server by its https address."))
                        Image(systemName: "plus.circle")
                            .appFont(size: ConnectionsLook.glyph)
                            .foregroundStyle(Palette.primary)
                            .padding(.leading, ConnectionsLook.trailingGap)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add a server"))
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, connection in
                    if index > 0 {
                        ConnectionsSeparator()
                    }
                    ConnectionRow(
                        connection: connection,
                        busy: model.busy.contains(connection.name),
                        saving: model.saving.contains(connection.name),
                        onConfirm: { setConfirm(connection, $0) },
                        onLogin: { login(connection) },
                        onLogout: { logout(connection) },
                        onRemove: { pendingRemoval = connection }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var confirmNote: some View {
        if model.connections.contains(where: { $0.confirm != nil }) {
            Text("When “Ask for confirmation” is on, Claude shows a card in the chat before every action that changes something: sending, creating, editing or deleting. When it is off, there is no confirmation. Reading never asks.")
                .appFont(size: ConnectionsLook.smallSize)
                .foregroundStyle(Palette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, ConnectionsLook.headerInset)
        }
    }

    private var claudeEmptyTitle: Text {
        if AccountStore.shared.claude?.connected == false {
            return Text("Claude is not connected")
        }
        return Text("No connectors yet")
    }

    private var claudeEmptySubtitle: Text {
        if AccountStore.shared.claude?.connected == false {
            return Text("Connect Claude in Settings to use the connectors of your Claude account.")
        }
        return Text("Connectors you add at claude.ai show up here.")
    }

    private func closeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: {
            withAnimation {
                action()
            }
        }) {
            Image(systemName: "xmark")
                .appFont(size: Metrics.type(13), weight: .semibold)
                .foregroundStyle(Palette.secondaryText)
                .scaledFrame(width: Metrics.type(24), height: Metrics.type(24))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close"))
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { pendingRemoval != nil },
            set: { presented in
                if !presented {
                    pendingRemoval = nil
                }
            }
        )
    }

    private func reload() {
        Haptics.shared.lightTap()
        Task {
            await AccountStore.shared.refreshClaude(fresh: true)
        }
        Task {
            await model.load(fresh: true)
        }
    }

    private func openAdd() {
        Haptics.shared.mediumTap()
        model.clearMessages()
        showAdd = true
    }

    private func login(_ connection: HubConnection) {
        Haptics.shared.mediumTap()
        Task {
            await model.login(connection)
        }
    }

    private func setConfirm(_ connection: HubConnection, _ confirm: HubConnection.Confirm) {
        Haptics.shared.lightTap()
        Task {
            await model.setConfirm(connection, confirm)
        }
    }

    private func logout(_ connection: HubConnection) {
        Haptics.shared.mediumTap()
        Task {
            await model.logout(connection)
        }
    }

    private func startLoginAfterAdd() {
        guard let connection = loginAfterAdd else { return }
        loginAfterAdd = nil
        Task {
            await model.login(connection)
        }
    }
}

#Preview {
    NavigationStack {
        ConnectionsView()
    }
}
