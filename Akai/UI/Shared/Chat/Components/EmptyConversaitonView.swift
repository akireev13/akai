//
//  EmptyConversaitonView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct StartGreeting: View {
    var name: String

    private var greeting: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "Hello") : String(localized: "Hello, \(name)")
    }

    var body: some View {
        Text(verbatim: greeting)
            .appFont(size: Metrics.type(28), weight: .bold)
            .tracking(0.38)
            .foregroundStyle(Palette.text)
            .multilineTextAlignment(.center)
    }
}

struct EmptyConversaitonView: View {
    var name: String = ""
    @State private var appeared = false

    var body: some View {
        GeometryReader { proxy in
            let lift = max(proxy.size.height, 0) * 0.04
            ScrollView {
                StartGreeting(name: name)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, minHeight: max(proxy.size.height - lift * 2, 0))
                    .padding(.bottom, lift * 2)
                    .opacity(appeared ? 1 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.26)) {
                appeared = true
            }
        }
    }
}
