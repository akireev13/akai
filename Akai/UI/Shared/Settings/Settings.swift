//
//  Settings.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 28/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import Combine

struct Settings: View {
    @AppStorage("vibrations") private var vibrations: Bool = true
    @AppStorage("colorScheme") private var colorScheme = AppColorScheme.system
    @AppStorage("voiceIdentifier") private var voiceIdentifier: String = ""

    @StateObject private var speechSynthesiser = SpeechSynthesizer.shared

    @Environment(\.dismiss) private var dismiss

    private let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    @State private var cancellable: AnyCancellable?

    private func disconnectClaude() async throws {
        guard let client = AccountStore.shared.client else { return }
        try await client.claudeLogout()
        await AccountStore.shared.refreshClaude(fresh: true)
    }

    private func signOut() async {
        await AccountStore.shared.signOut()
        dismiss()
    }

    var body: some View {
        NavigationStack {
            SettingsView(
                vibrations: $vibrations,
                colorScheme: $colorScheme,
                voiceIdentifier: $voiceIdentifier,
                voices: speechSynthesiser.voices,
                done: { dismiss() },
                disconnectClaude: { try await disconnectClaude() },
                signOut: { await signOut() }
            )
        }
        .groupedSheet()
        .environment(\.locale, LanguageRefresh.shared.locale)
        .frame(maxWidth: 700)
#if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 560, idealHeight: 720)
#endif
        .task {
            await AccountStore.shared.refresh()
            await AccountStore.shared.refreshClaude(fresh: true)
        }
        .onAppear {
            LanguageRefresh.shared.hold()
            cancellable = timer.sink { _ in
                speechSynthesiser.fetchVoices()
            }
        }
        .onDisappear {
            cancellable?.cancel()
            LanguageRefresh.shared.release()
        }
    }
}

#Preview {
    Settings()
}
