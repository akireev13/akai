//
//  SettingsView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import AVFoundation

struct SettingsView: View {
    @Binding var vibrations: Bool
    @Binding var colorScheme: AppColorScheme
    @Binding var voiceIdentifier: String
    var voices: [AVSpeechSynthesisVoice]
    var done: () -> Void
    var disconnectClaude: () async throws -> Void
    var signOut: () async -> Void

    @State private var showConnect = false
    @State private var disconnectDialog = false
    @State private var signOutDialog = false
    @State private var disconnecting = false
    @State private var signingOut = false
    @State private var claudeError: String?
    @State private var showConnections = SettingsDemo.opensConnections
    @State private var showMacAccess = SettingsDemo.opensMacAccess
    @State private var showLimits = SettingsDemo.opensLimits
    @State private var nameDraft = ""
    @State private var savingName = false
    @State private var nameError: String?
    @FocusState private var nameFocused: Bool
    @AppStorage(TextScale.storageKey) private var textScale: Double = TextScale.platformDefault
    @AppStorage(DictationLanguage.storageKey) private var dictationLanguage: DictationLanguage = .automatic
    @AppStorage(DictationRecognition.storageKey) private var dictationRecognition: DictationRecognition = .automatic
    @AppStorage(AppLanguage.storageKey) private var language: AppLanguage = .system

    private var account: AccountStore {
        AccountStore.shared
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            Form {
                Group {
                    accountSection
                    claudeSection
                    answersSection
                    dictationSection
                    VoiceChoiceSection(voiceIdentifier: $voiceIdentifier, voices: voices)
                    appSection
                    linksSection
                    signOutSection
                }
                .groupedRow()
            }
            .formStyle(.grouped)
        }
        .groupedSurface()
        .navigationTitle("Settings")
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#else
        .toolbar(.hidden, for: .windowToolbar)
#endif
        .preferredColorScheme(colorScheme.toiOSFormat)
#if os(macOS)
        .task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                if nameFocused {
                    nameFocused = false
                    return
                }
            }
        }
#endif
        .navigationDestination(isPresented: $showConnections) {
            ConnectionsView()
        }
        .navigationDestination(isPresented: $showLimits) {
            LimitsView()
        }
#if os(macOS)
        .navigationDestination(isPresented: $showMacAccess) {
            MacAccessView()
        }
#endif
        .sheet(isPresented: $showConnect, onDismiss: {
            Task {
                await AccountStore.shared.refreshClaude(fresh: true)
            }
        }) {
            ClaudeConnectView()
        }
        .confirmationDialog("Disconnect Claude?", isPresented: $disconnectDialog, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { disconnect() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("AK.AI will not answer until you connect Claude again.")
        }
        .confirmationDialog("Sign out of AK.AI?", isPresented: $signOutDialog, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { performSignOut() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This device will be removed from your account. Your chats stay on the server.")
        }
    }

    private var header: some View {
        ZStack {
            HStack {
                Spacer()

                Button(action: done) {
                    Text("Done")
                        .appFont(size: 16)
                        .foregroundStyle(Color(.label))
                }
            }

            HStack {
                Spacer()
                Text("Settings")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }

    private var accountSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.fill")
                    .appFont(size: 34)
                    .foregroundStyle(Color(.systemGray))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName.isEmpty ? String(localized: "AK.AI account") : account.displayName)
                        .appFont(.headline)
                        .foregroundStyle(Color(.label))

                    if let email = account.email, !email.isEmpty {
                        Text(email)
                            .appFont(.subheadline)
                            .foregroundStyle(Color(.systemGray))
                    }
                }
            }
            .padding(.vertical, 4)

            if canRename {
                nameRow

                if let nameError {
                    Text(nameError)
                        .appFont(size: 14)
                        .foregroundStyle(Color(.systemRed))
                }
            }
        } header: {
            Text("Account").appFont(.headline)
        } footer: {
            if canRename {
                Text("Claude uses this name in every chat. You can also ask Claude in a chat to call you something else.")
                    .appFont(.footnote)
            }
        }
        .onAppear {
            if !nameFocused {
                nameDraft = account.displayName
            }
        }
        .onChange(of: account.displayName) { _, name in
            if !nameFocused {
                nameDraft = name
            }
        }
        .onDisappear(perform: saveName)
    }

    private var canRename: Bool {
#if DEBUG
        if DemoMode.isOn {
            return true
        }
#endif
        return SpeechCapabilities.shared.flag("hub_display_name") == true
    }

    @ViewBuilder
    private var nameRow: some View {
#if os(iOS)
        VStack(alignment: .leading, spacing: 4) {
            Text("What should Claude call you?")
                .appFont(size: 13)
                .foregroundStyle(Color(.systemGray))
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                nameField
                    .textInputAutocapitalization(.words)
                if savingName {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 2)
#else
        HStack(spacing: 8) {
            nameField
            if savingName {
                ProgressView()
                    .controlSize(.small)
            }
        }
#endif
    }

    private var nameField: some View {
        TextField(text: $nameDraft, prompt: Text("Your name")) {
            Text("What should Claude call you?")
        }
        .focused($nameFocused)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit(saveName)
        .onChange(of: nameDraft) { _, value in
            if value.count > 60 {
                nameDraft = String(value.prefix(60))
            }
        }
        .onChange(of: nameFocused) { _, focused in
            if !focused {
                saveName()
            }
        }
        .accessibilityIdentifier("settings-display-name")
    }

    private var claudeSection: some View {
        Section(header: Text("Claude").appFont(.headline)) {
            claudeStatus

            if let claude = account.claude {
                if claude.connected {
                    if !account.shownLimits.isEmpty {
                        NavigationLink {
                            LimitsView()
                        } label: {
                            HStack {
                                Label("Limits", systemImage: "gauge.with.dots.needle.33percent")
                                    .foregroundStyle(Color(.label))
                                Spacer()
                                if let window = account.mainLimit {
                                    Text(verbatim: UsageLimits.summary(window))
                                        .foregroundStyle(Color(.systemGray))
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.limits")
                    }

                    Button(action: openConnect) {
                        Label("Reconnect Claude", systemImage: "arrow.clockwise")
                    }

                    Button(role: .destructive, action: { disconnectDialog = true }) {
                        HStack {
                            Label("Disconnect Claude", systemImage: "xmark.circle")
                            Spacer()
                            if disconnecting {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .disabled(disconnecting)
                } else {
                    Button(action: openConnect) {
                        Label("Connect Claude", systemImage: "link")
                    }
                }
            }

            Button(action: { Browser.open(Browser.claude) }) {
                Label("Open claude.ai", systemImage: "safari")
            }
            .accessibilityIdentifier("settings.open-claude")

            if let claudeError {
                Text(claudeError)
                    .appFont(size: 14)
                    .foregroundStyle(Color(.systemRed))
            }
        }
    }

    @ViewBuilder
    private var claudeStatus: some View {
        if let claude = account.claude {
            if claude.connected {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .appFont(size: 20)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        if let email = claude.email, !email.isEmpty {
                            Text("Connected as \(email)")
                                .foregroundStyle(Color(.label))
                        } else {
                            Text("Connected")
                                .foregroundStyle(Color(.label))
                        }

                        if let plan = claude.plan, !plan.isEmpty {
                            Text(Self.planTitle(plan))
                                .appFont(size: 13)
                                .foregroundStyle(Color(.systemGray))
                        }

                        if let banner = claude.banner, case let title = ClaudeBannerText(banner, expiresAt: claude.expiresAt).title, !title.isEmpty {
                            Text(title)
                                .appFont(size: 13)
                                .foregroundStyle(Color(.systemRed))
                        }
                    }
                }
                .padding(.vertical, 2)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .appFont(size: 18)
                        .foregroundStyle(Color(.systemRed))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.bannerTitle(claude))
                            .foregroundStyle(Color(.label))

                        if let text = Self.bannerText(claude), !text.isEmpty {
                            Text(text)
                                .appFont(size: 13)
                                .foregroundStyle(Color(.systemGray))
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        } else {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking Claude…")
                    .foregroundStyle(Color(.systemGray))
            }
        }
    }

    private var answersSection: some View {
        Section {
            Picker(selection: levelBinding) {
                ForEach(account.levels) { level in
                    Text(level.title).tag(level.id)
                }
            } label: {
                Label("Model", systemImage: "brain")
                    .foregroundStyle(Color(.label))
            }
        } header: {
            Text("Answers").appFont(.headline)
        } footer: {
            if let until = blockedUntil {
                Text("Fable is unavailable until \(until.formatted(date: .omitted, time: .shortened)) — answers come from Opus")
                    .appFont(.footnote)
            }
        }
    }

    private var dictationSection: some View {
        Section {
            Picker(selection: $dictationLanguage) {
                Text("Automatic").tag(DictationLanguage.automatic)
                Text(verbatim: "Русский").tag(DictationLanguage.russian)
                Text(verbatim: "English").tag(DictationLanguage.english)
            } label: {
                Label("Dictation language", systemImage: "globe")
                    .foregroundStyle(Color(.label))
            }

            Picker(selection: $dictationRecognition) {
                Text("Automatic").tag(DictationRecognition.automatic)
                Text("On device").tag(DictationRecognition.device)
                Text("Server").tag(DictationRecognition.server)
            } label: {
                Label("Recognition", systemImage: "waveform.badge.mic")
                    .foregroundStyle(Color(.label))
            }
        } header: {
            Text("Dictation").appFont(.headline)
        } footer: {
            Group {
                switch dictationRecognition {
                case .automatic:
                    if SpeechCapabilities.shared.flag("hub_transcribe_stream") == true {
                        Text("Your AK.AI server recognises speech as you talk and tells Russian from English by itself. When it can't, the device does.")
                    } else {
                        Text("Speech is recognised on this device. When it can't be, the recording goes to your AK.AI server.")
                    }
                case .device:
                    Text("Speech is recognised on this device. When it can't be, the recording goes to your AK.AI server.")
                case .server:
                    if SpeechCapabilities.shared.flag("hub_transcribe") == false {
                        Text("This server cannot recognise speech, so dictation uses the device.")
                    } else {
                        Text("Your AK.AI server recognises speech and tells Russian from English by itself.")
                    }
                }
            }
            .appFont(.footnote)
        }
        .task {
            await SpeechCapabilities.shared.refresh(AccountStore.shared.client)
        }
    }

    private var appSection: some View {
        Section {
            Picker(selection: languageBinding) {
                Text("Language: System").tag(AppLanguage.system)
                Text(verbatim: "Русский").tag(AppLanguage.russian)
                Text(verbatim: "English").tag(AppLanguage.english)
            } label: {
                Label("Interface language", systemImage: "character.bubble")
                    .foregroundStyle(Color(.label))
            }

            Picker(selection: $colorScheme) {
                ForEach(AppColorScheme.allCases) { scheme in
                    Self.schemeTitle(scheme).tag(scheme)
                }
            } label: {
                Label("Appearance", systemImage: "sun.max")
                    .foregroundStyle(Color(.label))
            }

            Picker(selection: $textScale) {
                ForEach(TextScale.steps, id: \.self) { step in
                    Text(step.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.locale))).tag(step)
                }
            } label: {
                Label("Interface size", systemImage: "textformat.size")
                    .foregroundStyle(Color(.label))
            }

#if os(iOS)
            Toggle(isOn: $vibrations) {
                Label("Vibrations", systemImage: "water.waves")
                    .foregroundStyle(Color(.label))
            }
#endif
        } header: {
            Text("App").appFont(.headline)
        } footer: {
            if AppLanguage.resolve(language) != AppLanguage.launchCode {
                Text("Some system screens switch language after you reopen AK.AI.")
                    .appFont(.footnote)
            }
        }
    }

    private var linksSection: some View {
        Section {
#if os(macOS)
            NavigationLink {
                MacAccessView()
            } label: {
                HStack {
                    Label("Access to this Mac", systemImage: "laptopcomputer")
                        .foregroundStyle(Color(.label))
                    Spacer()
                    (MacAccess.shared.enabled ? Text("On") : Text("Off"))
                        .foregroundStyle(Color(.systemGray))
                }
            }
#endif

            if SpeechCapabilities.shared.flag("hub_connections") == true {
                NavigationLink {
                    ConnectionsView()
                } label: {
                    Label("Connections", systemImage: "puzzlepiece.extension")
                        .foregroundStyle(Color(.label))
                }
            }

            NavigationLink {
                DevicesView()
            } label: {
                Label("Devices", systemImage: "laptopcomputer.and.iphone")
                    .foregroundStyle(Color(.label))
            }

            NavigationLink {
                LicencesView()
            } label: {
                Label("Licences", systemImage: "doc.text")
                    .foregroundStyle(Color(.label))
            }
        }
    }

    private var signOutSection: some View {
        Section {
            Button(action: { signOutDialog.toggle() }) {
                HStack {
                    Spacer()

                    if signingOut {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.vertical, 6)
                    } else {
                        Text("Sign Out")
                            .foregroundStyle(Color(.systemRed))
                            .padding(.vertical, 6)
                    }

                    Spacer()
                }
            }
            .disabled(signingOut)
        }
    }

    private var levelBinding: Binding<String> {
        Binding(
            get: { AccountStore.shared.level },
            set: { AccountStore.shared.selectLevel($0) }
        )
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { language },
            set: { value in
                guard value != language else { return }
                AppLanguage.select(value)
                WatchLink.shared.languageChanged()
            }
        )
    }

    private var blockedUntil: Date? {
        guard account.levels.contains(where: { account.isBlocked($0) }) else { return nil }
        return account.fableBlockedUntil
    }

    private func openConnect() {
        Haptics.shared.mediumTap()
        claudeError = nil
        showConnect = true
    }

    private func disconnect() {
        Haptics.shared.mediumTap()
        disconnecting = true
        claudeError = nil
        Task {
            do {
                try await disconnectClaude()
            } catch {
                AccountStore.shared.handle(error)
                claudeError = error.localizedDescription
            }
            disconnecting = false
        }
    }

    private func saveName() {
        let value = nameDraft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let current = account.displayName
        guard !value.isEmpty else {
            nameDraft = current
            return
        }
        nameDraft = value
        guard value != current, !savingName else { return }
        savingName = true
        nameError = nil
        Task {
            do {
                try await AccountStore.shared.setDisplay(value)
            } catch {
                AccountStore.shared.handle(error)
                nameError = error.localizedDescription
            }
            savingName = false
        }
    }

    private func performSignOut() {
        Haptics.shared.mediumTap()
        signingOut = true
        Task {
            await signOut()
            signingOut = false
        }
    }

    private static func schemeTitle(_ scheme: AppColorScheme) -> Text {
        switch scheme {
        case .system:
            return Text("System")
        case .light:
            return Text("Light")
        case .dark:
            return Text("Dark")
        }
    }

    private static func planTitle(_ plan: String) -> String {
        String(plan.prefix(1)).uppercased() + String(plan.dropFirst())
    }

    private static func bannerTitle(_ claude: HubClaudeStatus) -> String {
        if let banner = claude.banner, case let title = ClaudeBannerText(banner, expiresAt: claude.expiresAt).title, !title.isEmpty {
            return title
        }
        return String(localized: "Claude is not connected")
    }

    private static func bannerText(_ claude: HubClaudeStatus) -> String? {
        claude.banner.map { ClaudeBannerText($0, expiresAt: claude.expiresAt).text }
    }
}

#Preview {
    NavigationStack {
        SettingsView(
            vibrations: .constant(true),
            colorScheme: .constant(.system),
            voiceIdentifier: .constant("sample"),
            voices: [],
            done: {},
            disconnectClaude: {},
            signOut: {}
        )
    }
}
