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
    var accessory: AnyView? = nil
    let sendPrompt: (String) -> Void
    @State private var prompts: [SamplePrompts] = Array(SamplePrompts.samples.shuffled().prefix(3))
    @State private var appeared = false

    private var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? ""
    }

    private var greeting: String {
        var hour = Calendar.current.component(.hour, from: .now)
#if DEBUG
        hour = DemoMode.hour ?? hour
#endif
        let first = firstName
        switch hour {
        case 5..<12:
            return first.isEmpty ? String(localized: "Good morning") : String(localized: "Good morning, \(first)")
        case 12..<18:
            return first.isEmpty ? String(localized: "Good afternoon") : String(localized: "Good afternoon, \(first)")
        case 18..<23:
            return first.isEmpty ? String(localized: "Good evening") : String(localized: "Good evening, \(first)")
        default:
            return first.isEmpty ? String(localized: "Good night") : String(localized: "Good night, \(first)")
        }
    }

    private var showsPrompts: Bool {
#if os(macOS)
        return true
#else
        return UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.isiOSAppOnMac
#endif
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                content
                Spacer(minLength: 0)
                if accessory != nil {
                    Spacer(minLength: 0)
                }
            }

            ScrollView {
                content
                    .padding(.vertical)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(.easeOut(duration: 0.35)) {
                appeared = true
            }
        }
    }

    private var content: some View {
        VStack(spacing: 26) {
            title

            if let accessory {
                accessory
            }

            if showsPrompts {
                ChipFlow(spacing: 8) {
                    ForEach(prompts) { prompt in
                        chip(prompt)
                    }
                }
                .frame(maxWidth: Metrics.column)
                .padding(.horizontal, 24)
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 8)
    }

    @ViewBuilder
    private var title: some View {
#if os(macOS)
        HStack(spacing: 14) {
            mark
            greetingText
        }
        .padding(.horizontal, 24)
#else
        VStack(spacing: 16) {
            mark
            greetingText
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
#endif
    }

    private var mark: some View {
        Image("akai-mark")
            .resizable()
            .scaledToFit()
            .scaledFrame(width: 38, height: 38)
            .accessibilityHidden(true)
    }

    private var greetingText: some View {
        Text(verbatim: greeting)
#if os(macOS)
            .appFont(size: 32, design: .serif)
#else
            .appFont(size: 30, design: .serif)
#endif
            .foregroundStyle(Palette.text)
    }

    private func chip(_ prompt: SamplePrompts) -> some View {
        Button(action: {
            withAnimation {
                sendPrompt(prompt.prompt)
            }
        }) {
            HStack(spacing: 7) {
                Image(systemName: prompt.type == .question ? "questionmark.bubble" : "pencil.line")
                    .appFont(size: 13)
                    .foregroundStyle(Palette.secondaryText)
                Text(prompt.prompt)
                    .appFont(size: 13)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Capsule().fill(Palette.background))
            .overlay(Capsule().stroke(Palette.border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(prompt.prompt))
    }
}

struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                let fitted = CGSize(width: min(size.width, bounds.width), height: size.height)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(fitted))
                x += fitted.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let itemWidth = min(size.width, width)
            let needed = current.indices.isEmpty ? itemWidth : current.width + spacing + itemWidth
            if needed > width && !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? itemWidth : current.width + spacing + itemWidth
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
