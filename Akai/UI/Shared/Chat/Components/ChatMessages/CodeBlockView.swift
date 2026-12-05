//
//  CodeBlockView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 13/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import MarkdownUI

struct CodeBlockView: View {
    var configuration: CodeBlockConfiguration
    @State private var copied = false

    var language: String {
        CodeLanguage.displayName(configuration.language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(language)
                    .appFont(size: Metrics.type(13))
                    .foregroundStyle(Palette.secondaryText)
                Spacer()

                Button(action: {
                    Clipboard.shared.setString(configuration.content)
                    withAnimation(.easeOut(duration: 0.16)) {
                        copied = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            copied = false
                        }
                    }
                }) {
                    HStack(spacing: 6) {
                        if copied {
                            Text("Copied")
                                .appFont(size: Metrics.type(13))
                        }
                        Image(systemName: copied ? "checkmark" : "square.on.square")
                            .appFont(size: Metrics.type(14))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("Copy"))
                .accessibilityLabel(Text("Copy"))
            }
            .padding(.leading, 12)
            .frame(height: 36)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(MarkdownColours.border)
                    .frame(height: 0.5)
            }

            ScrollView(.horizontal) {
                configuration.label
                    .streamingFade(code: configuration.content)
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.27))
                    .markdownTextStyle {
                        FontFamilyVariant(.monospaced)
                        FontSize(.em(13.0 / 17))
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 16)
                    .padding(.vertical, 10)
            }
        }
        .background(MarkdownColours.secondaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MarkdownColours.border, lineWidth: 0.5))
        .markdownMargin(top: 0, bottom: 16)
    }
}
