//
//  ApplicationEntry.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct ApplicationEntry: View {
    @AppStorage("colorScheme") private var colorScheme: AppColorScheme = .system
    @Environment(\.scenePhase) private var scenePhase
    @State private var accountStore = AccountStore.shared
    @State private var conversationStore = ConversationStore.shared
    @State private var appStore = AppStore.shared
    @State private var pairingError: String?
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif

    var body: some View {
        VStack {
            if accountStore.isSignedIn {
                switch appStore.appState {
                case .chat:
                    Chat(accountStore: accountStore, conversationStore: conversationStore, appStore: appStore)
                case .voice:
                    Voice(conversationStore: conversationStore, appStore: appStore)
                }
            } else {
                SignInView()
            }
        }
        .task {
            WatchLink.shared.activate()
#if os(macOS)
            MacAccess.shared.start()
#endif
            guard accountStore.isSignedIn else { return }
            let account = accountStore
            let chats = conversationStore
            async let me: () = account.refresh(freshLimits: true)
            async let list: () = chats.loadConversations()
            _ = await (me, list)
#if DEBUG
            await chats.openRequestedChat()
            PerfHook.start()
            if BrowserHook.isOn {
                try? await Task.sleep(for: .seconds(1))
                BrowserHook.start()
            }
#endif
        }
#if os(macOS)
        .onChange(of: accountStore.credentials) { _, _ in
            MacAccess.shared.refresh()
        }
#endif
        .onChange(of: scenePhase) { _, phase in
            conversationStore.visible = phase != .background
            if phase == .background {
                conversationStore.stopListening()
            }
            guard phase == .active, accountStore.isSignedIn else { return }
            Task {
                await accountStore.refresh(freshLimits: true)
                await accountStore.refreshClaude()
                await conversationStore.loadConversations()
            }
            conversationStore.resumeIfNeeded()
            appStore.checkNow()
            BrowserSession.shared.revive()
        }
        .onOpenURL { url in
            guard !accountStore.isSignedIn, let target = SignInView.pairingTarget(from: url.absoluteString) else { return }
            Task {
                do {
                    try await accountStore.pair(server: target.server, code: target.code, invite: target.invite)
                } catch {
                    pairingError = error.localizedDescription
                }
            }
        }
        .alert(String(localized: "Could not sign in"), isPresented: Binding(get: { pairingError != nil }, set: { if !$0 { pairingError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pairingError ?? "")
        }
        .environment(\.openURL, OpenURLAction { url in
            Browser.handle(url)
        })
#if os(macOS)
        .onAppear {
            Browser.openWindow = openWindow
        }
#endif
        .preferredColorScheme(colorScheme.toiOSFormat)
    }
}
