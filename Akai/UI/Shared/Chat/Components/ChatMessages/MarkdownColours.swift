//
//  MarkdownColours.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 13/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import MarkdownUI

struct MarkdownColours {
    static let text = Palette.text
    static let secondaryText = Palette.secondaryText
    static let tertiaryText = Palette.tertiaryText
    static let background = Palette.background
    static let secondaryBackground = Palette.codeBackground
    static let link = Palette.primary
    static let border = Palette.ink(0.07, 0.10)
    static let divider = Palette.divider
    static let quoteBar = Palette.ink(0.18, 0.28)
    static let tableHeader = Palette.ink(0.04, 0.08)
    static let tableRule = Palette.ink(0.11, 0.20)
    static let checkbox = Palette.tertiaryText
    static let checkboxBackground = Palette.control

    static func assistant(_ scale: CGFloat) -> Theme {
        akaiTheme.text {
            FontSize((Metrics.messageSize * scale).rounded())
            ForegroundColor(Palette.text)
        }
    }

    static func user(_ scale: CGFloat) -> Theme {
        akaiTheme.text {
            FontSize((Metrics.userMessageSize * scale).rounded())
            ForegroundColor(Palette.text)
        }
    }

    static func reasoning(_ scale: CGFloat) -> Theme {
        akaiTheme.text {
            FontSize((Metrics.messageSize * scale).rounded())
            ForegroundColor(Palette.secondaryText)
        }
    }

    private static func heading(_ configuration: BlockConfiguration, size: CGFloat, color: Color = Palette.text) -> some View {
        configuration.label
            .streamingFade(configuration.content)
            .relativeLineSpacing(.em(0.125))
            .markdownMargin(top: 12, bottom: 8)
            .markdownTextStyle {
                FontWeight(.semibold)
                FontSize(.em(size / 17))
                ForegroundColor(color)
            }
    }

    static let akaiTheme = Theme()
        .text {
            FontSize(17)
        }
        .code {
            FontFamilyVariant(.monospaced)
            FontSize(.em(0.88))
            BackgroundColor(Palette.inlineCode)
        }
        .strong {
            FontWeight(.semibold)
        }
        .link {
            ForegroundColor(link)
            UnderlineStyle(.single)
        }
        .heading1 { configuration in
            heading(configuration, size: 24)
        }
        .heading2 { configuration in
            heading(configuration, size: 22)
        }
        .heading3 { configuration in
            heading(configuration, size: 20)
        }
        .heading4 { configuration in
            heading(configuration, size: 17)
        }
        .heading5 { configuration in
            heading(configuration, size: 17)
        }
        .heading6 { configuration in
            heading(configuration, size: 15, color: secondaryText)
        }
        .paragraph { configuration in
            configuration.label
                .streamingFade(configuration.content)
                .fixedSize(horizontal: false, vertical: true)
                .relativeLineSpacing(.em(0.22))
                .markdownMargin(top: 0, bottom: 16)
        }
        .blockquote { configuration in
            HStack(spacing: 0) {
                Capsule()
                    .fill(quoteBar)
                    .frame(width: 3)
                configuration.label
                    .markdownTextStyle { ForegroundColor(secondaryText) }
                    .padding(.leading, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
            .markdownMargin(top: 0, bottom: 16)
        }
        .codeBlock { configuration in
            CodeBlockView(configuration: configuration)
        }
        .listItem { configuration in
            configuration.label
                .markdownMargin(top: 6)
        }
        .taskListMarker { configuration in
            Image(systemName: configuration.isCompleted ? "checkmark.square.fill" : "square")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(checkbox, checkboxBackground)
                .imageScale(.small)
                .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
        }
        .table { configuration in
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
                .markdownTableBorderStyle(.init(color: tableRule))
                .markdownTableBackgroundStyle(
                    TableBackgroundStyle { row, _ in
                        row == 0 ? tableHeader : Color.clear
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .markdownMargin(top: 0, bottom: 16)
        }
        .tableCell { configuration in
            configuration.label
                .markdownTextStyle {
                    if configuration.row == 0 {
                        FontWeight(.semibold)
                    }
                    FontSize(.em(15.0 / 17))
                    BackgroundColor(nil)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 9)
                .padding(.horizontal, 12)
                .relativeLineSpacing(.em(0.15))
        }
        .thematicBreak {
            Divider()
                .overlay(divider)
                .markdownMargin(top: 20, bottom: 20)
        }
}
