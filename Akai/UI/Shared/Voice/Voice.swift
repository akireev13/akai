//
//  Voice.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 26/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

enum VoiceMode {
    static let enabled = false
}

struct Voice: View {
    var conversationStore: ConversationStore
    var appStore: AppStore

    var body: some View {
        VStack(spacing: 25) {
            Spacer()

            Image(systemName: "waveform")
                .appFont(size: 56, weight: .thin)
                .enchantifyMoving()

            Text("Voice mode")
                .appFont(size: 46, weight: .thin)
                .enchantify()

            Text("Talk to Claude hands-free. Coming in the next version.")
                .appFont(size: 15)
                .foregroundStyle(Color(.systemGray))
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Spacer()

            SimpleFloatingButton(systemImage: "xmark", onClick: {
                withAnimation {
                    appStore.appState = .chat
                }
            })
            .padding(.bottom, 30)
        }
        .frame(maxWidth: .infinity)
    }
}
