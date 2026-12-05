//
//  EmptyConversaitonView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct EmptyConversaitonView: View {
    var name: String = ""
    @State private var appeared = false

    private var greeting: String {
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? String(localized: "Hello") : String(localized: "Hello, \(first)")
    }

    var body: some View {
        GeometryReader { proxy in
            let lift = max(proxy.size.height, 0) * 0.04
            ScrollView {
                Text(verbatim: greeting)
                    .appFont(size: Metrics.type(28), weight: .bold)
                    .tracking(0.38)
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.center)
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
