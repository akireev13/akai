//
//  UnreachableAPIView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import ActivityIndicatorView

struct PromptCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Palette.border, lineWidth: 1)
            }
            .shadow(color: Palette.dynamic(0x000000, 0xECECEC).opacity(0.06), radius: 6, x: 0, y: 3)
    }
}

extension View {
    func promptCardSurface() -> some View {
        modifier(PromptCardSurface())
    }
}

struct UnreachableAPIView: View {
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("No connection to the server. Reconnecting…")
                .appFont(size: Metrics.type(16), weight: .semibold)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            ActivityIndicatorView(isVisible: .constant(true), type: .growingCircle)
                .foregroundStyle(Palette.secondaryText)
                .scaledFrame(width: 21, height: 21)
                .accessibilityLabel(Text("Reconnecting to the server"))
        }
        .promptCardSurface()
        .padding(.horizontal, 16)
    }
}

struct ClaudeBannerView: View {
    let banner: HubClaudeBanner
    @State private var showConnect = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .appFont(size: Metrics.type(16), weight: .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(2)

            if !content.text.isEmpty {
                Text(content.text)
                    .appFont(size: Metrics.type(13))
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(4)
            }

            Button(action: {
                Haptics.shared.mediumTap()
                showConnect = true
            }) {
                Text(actionTitle)
                    .appFont(size: Metrics.type(16), weight: .semibold)
                    .foregroundStyle(Palette.onPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .scaledFrame(height: Metrics.control)
                    .modifier(ProminentCapsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .padding(.top, 12)
        }
        .promptCardSurface()
        .padding(.horizontal, 16)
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

struct ProminentCapsule: ViewModifier {
    func body(content: Content) -> some View {
#if os(iOS)
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(Palette.primary).interactive(), in: Capsule())
        } else {
            content.background(Palette.primary, in: Capsule())
        }
#else
        content.background(Palette.primary, in: Capsule())
#endif
    }
}

struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
        }
    }
}
