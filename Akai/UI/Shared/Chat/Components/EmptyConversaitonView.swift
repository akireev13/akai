//
//  EmptyConversaitonView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct EmptyConversaitonView: View, KeyboardReadable {
    @State private var showPromptsAnimation = false
    @State private var prompts: [SamplePrompts] = []
    let sendPrompt: (String) -> Void
#if os(iOS)
    @State private var isKeyboardVisible = false
#endif
    
    @State private var visibleItems = Set<Int>()
    
    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack {
                Spacer(minLength: 0)
                content
                Spacer(minLength: 0)
            }

            ScrollView {
                content
                    .padding(.vertical)
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                withAnimation {
                    prompts = SamplePrompts.samples.shuffled()
                    showPromptsAnimation = true
                }
            }
        }
#if os(iOS)
        .onReceive(keyboardPublisher) { newIsKeyboardVisible in
            DispatchQueue.main.async {
                withAnimation {
                    isKeyboardVisible = newIsKeyboardVisible
                }
            }
        }
#endif

    }

    private var content: some View {
        VStack(spacing: 25) {
            VStack(alignment: .center) {
                Text(verbatim: "AK.AI")
                    .appFont(size: 46, weight: .thin)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: "4285f4"), Color(hex: "9b72cb"), Color(hex: "d96570"), Color(hex: "#d96570")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
            
            cards
                .onAppear {
                    for index in 0..<4 {
                        DispatchQueue.main.async {
                            visibleItems.insert(index)
                        }
                    }
                }
                .frame(maxWidth: 700)
                .padding()
                .transition(AnyTransition(.opacity).combined(with: .slide))
#if os(iOS)
                .showIf(!isKeyboardVisible)
#endif
        }
    }

    @ViewBuilder
    private var cards: some View {
#if os(macOS)
        ViewThatFits(in: .horizontal) {
            cardGrid(columns: 4)
            cardGrid(columns: 2)
        }
#else
        cardGrid(columns: 2)
#endif
    }

    private func cardGrid(columns: Int) -> some View {
        let count = min(prompts.count, 4)
        let rows = stride(from: 0, to: count, by: columns).map { Array($0..<min($0 + columns, count)) }
        return Grid(horizontalSpacing: 15, verticalSpacing: 15) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { index in
                        promptButton(for: prompts[index], index: index)
#if os(macOS)
                            .frame(minWidth: 150, idealWidth: 150, maxWidth: .infinity)
#endif
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func promptButton(for prompt: SamplePrompts, index: Int) -> some View {
        Button(action: {
            withAnimation {
                sendPrompt(prompt.prompt)
            }
        }) {
            VStack(alignment: .leading, spacing: 10) {
                Text(prompt.prompt)
                    .appFont(size: 15)
                    .foregroundStyle(Color.labelCustom)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 8)

                HStack {
                    Spacer()
                    Image(systemName: prompt.type.icon)
                        .imageScale(.medium)
                        .foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .padding(15)
            .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .opacity(visibleItems.contains(index) ? 1 : 0)
        .animation(.easeOut(duration: 0.3).delay(0.2 * Double(index)), value: visibleItems)
        .transition(.slide)
        .showIf(showPromptsAnimation)
        .buttonStyle(.plain)
        .accessibilityLabel(Text(prompt.prompt))
    }
}

#Preview(traits: .fixedLayout(width: 1000, height: 1000)) {
    EmptyConversaitonView(sendPrompt: {_ in})
}
