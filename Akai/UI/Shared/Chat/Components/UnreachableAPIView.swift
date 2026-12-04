//
//  UnreachableAPIView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import ActivityIndicatorView

struct UnreachableAPIView: View {
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("No connection to the server. Reconnecting…")
                    .lineLimit(nil)
                    .fontWeight(.medium)
                    .font(.system(size: 14))
                    .foregroundStyle(Color(.label))
            }

            Spacer()

            ActivityIndicatorView(isVisible: .constant(true), type: .growingCircle)
                .frame(width: 21, height: 21)
                .accessibilityLabel(Text("Reconnecting to the server"))
        }
        .padding()
        .background(Color(.systemRed).opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(.systemRed).opacity(0.2), lineWidth: 1)
        }
        .padding()
    }
}

struct ClaudeBannerView: View {
    let banner: HubClaudeBanner
    @State private var showConnect = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(.label))
                    .fixedSize(horizontal: false, vertical: true)

                if !content.text.isEmpty {
                    Text(content.text)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(.systemGray))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            Button(action: {
                Haptics.shared.mediumTap()
                showConnect = true
            }) {
                Text(actionTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
            .buttonStyle(GrowingButton())
        }
        .padding()
        .background(Color(.systemRed).opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color(.systemRed).opacity(0.2), lineWidth: 1)
        }
        .padding()
        .sheet(isPresented: $showConnect, onDismiss: {
            Task {
                await AccountStore.shared.refreshClaude(fresh: true)
            }
        }) {
            ClaudeConnectView()
        }
    }

    private var content: ClaudeBannerText {
        ClaudeBannerText(banner, expiresAt: AccountStore.shared.claude?.expiresAt)
    }

    private var title: String {
        content.title.isEmpty ? String(localized: "Claude is not connected") : content.title
    }

    private var actionTitle: String {
        content.action
    }
}

#Preview {
    UnreachableAPIView()
}
