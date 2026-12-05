//
//  MarkdownColours.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 13/05/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
import MarkdownUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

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
        let size = (Metrics.messageSize * scale).rounded()
        return theme(size).text {
            FontSize(size)
            ForegroundColor(Palette.text)
        }
    }

    static func user(_ scale: CGFloat) -> Theme {
        let size = (Metrics.userMessageSize * scale).rounded()
        return theme(size).text {
            FontSize(size)
            ForegroundColor(Palette.text)
        }
    }

    static func reasoning(_ scale: CGFloat) -> Theme {
        let size = (Metrics.messageSize * scale).rounded()
        return theme(size).text {
            FontSize(size)
            ForegroundColor(Palette.secondaryText)
        }
    }

    static func blockSpacing(_ scale: CGFloat) -> CGFloat {
        (Rhythm.block * (Metrics.messageSize * scale).rounded()).rounded()
    }

    private enum Rhythm {
        static let line: CGFloat = 0.34
        static let block: CGFloat = 1.16
        static let item: CGFloat = 0.61
        static let afterList: CGFloat = 1.98
        static let afterHeading: CGFloat = 0.89
        static let rule: CGFloat = 1.8
    }

    private static func heading(_ configuration: BlockConfiguration, size: CGFloat, body: CGFloat, top: CGFloat, lineSpacing: CGFloat, color: Color = Palette.text) -> some View {
        configuration.label
            .streamingFade(configuration.content)
            .relativeLineSpacing(.em(lineSpacing))
            .markdownMargin(top: (top * body).rounded(), bottom: (Rhythm.afterHeading * body).rounded())
            .markdownTextStyle {
                FontWeight(.semibold)
                FontSize(.em(size / 17))
                ForegroundColor(color)
            }
    }

    private static func theme(_ size: CGFloat) -> Theme {
        let block = (Rhythm.block * size).rounded()
        let rule = (Rhythm.rule * size).rounded()
        return Theme()
            .text {
                FontSize(size)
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
                heading(configuration, size: 24, body: size, top: 2.39, lineSpacing: 0.17)
            }
            .heading2 { configuration in
                heading(configuration, size: 22, body: size, top: 1.98, lineSpacing: 0.23)
            }
            .heading3 { configuration in
                heading(configuration, size: 20, body: size, top: 1.7, lineSpacing: 0.23)
            }
            .heading4 { configuration in
                heading(configuration, size: 17, body: size, top: 1.7, lineSpacing: 0.23)
            }
            .heading5 { configuration in
                heading(configuration, size: 17, body: size, top: 1.7, lineSpacing: 0.23)
            }
            .heading6 { configuration in
                heading(configuration, size: 15, body: size, top: 1.7, lineSpacing: 0.23, color: secondaryText)
            }
            .paragraph { configuration in
                configuration.label
                    .streamingFade(configuration.content)
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(Rhythm.line))
                    .markdownMargin(top: 0, bottom: block)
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
                .markdownMargin(top: 0, bottom: block)
            }
            .codeBlock { configuration in
                CodeBlockView(configuration: configuration)
                    .markdownMargin(top: 0, bottom: block)
            }
            .list { configuration in
                configuration.label
                    .markdownMargin(bottom: (Rhythm.afterList * size).rounded())
            }
            .listItem { configuration in
                configuration.label
                    .markdownMargin(top: (Rhythm.item * size).rounded())
            }
            .taskListMarker { configuration in
                Image(systemName: configuration.isCompleted ? "checkmark.square.fill" : "square")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(checkbox, checkboxBackground)
                    .imageScale(.small)
                    .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
            }
            .table { configuration in
                TableScroll {
                    configuration.label
                        .fixedSize(horizontal: false, vertical: true)
                        .markdownTableBorderStyle(.init(color: tableRule))
                        .markdownTableBackgroundStyle(
                            TableBackgroundStyle { row, _ in
                                row == 0 ? tableHeader : Color.clear
                            }
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .markdownMargin(top: 0, bottom: rule)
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
                    .frame(minWidth: longestWord(configuration.content.renderPlainText(), size: size * 15 / 17, limit: 16 * size), alignment: .leading)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 12)
                    .relativeLineSpacing(.em(Rhythm.line))
            }
            .thematicBreak {
                Divider()
                    .overlay(divider)
                    .markdownMargin(top: rule, bottom: rule)
            }
    }
}

private func longestWord(_ text: String, size: CGFloat, limit: CGFloat) -> CGFloat {
#if canImport(UIKit)
    let fonts = [UIFont.systemFont(ofSize: size, weight: .semibold), UIFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular)]
#elseif canImport(AppKit)
    let fonts = [NSFont.systemFont(ofSize: size, weight: .semibold), NSFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular)]
#endif
    let widest = text.split(whereSeparator: \.isWhitespace).map { word in
        fonts.map { (String(word) as NSString).size(withAttributes: [.font: $0]).width }.max() ?? 0
    }.max() ?? 0
    return min(widest.rounded(.up) + 1, limit)
}

private struct TableScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            TableMinimumWidth {
                content
            }
            ScrollView(.horizontal) {
                TableMinimumWidth {
                    content
                }
            }
        }
    }
}

private struct TableMinimumWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let table = subviews.first else { return .zero }
        let width = proposal.width ?? table.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
        return table.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
