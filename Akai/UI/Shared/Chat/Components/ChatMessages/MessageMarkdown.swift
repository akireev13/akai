import Foundation
import SwiftUI
import Splash
#if canImport(UIKit)
import UIKit

typealias MarkdownFont = UIFont
typealias MarkdownColor = UIColor
typealias MarkdownWeight = UIFont.Weight
#elseif canImport(AppKit)
import AppKit

typealias MarkdownFont = NSFont
typealias MarkdownColor = NSColor
typealias MarkdownWeight = NSFont.Weight
#endif

extension NSAttributedString.Key {
    static let markdownInlineCode = NSAttributedString.Key("AkaiMarkdownInlineCode")
    static let markdownRule = NSAttributedString.Key("AkaiMarkdownRule")
}

struct MarkdownParagraph {
    let range: NSRange
    let text: String
}

final class RenderedMarkdown {
    let string: NSAttributedString
    let paragraphs: [MarkdownParagraph]
    let link: MarkdownColor
    let hasBlocks: Bool
    let trailing: CGFloat
    var minimumWidth: CGFloat = 40
    var sizes: [CGFloat: CGSize] = [:]
#if os(macOS)
    var codes: [MarkdownCodeBox] = []
    var quotes: [MarkdownQuoteBar] = []
    var tables: [MarkdownTextTable] = []
    private var fitted: CGFloat = 0
    private(set) var revision = 0

    @discardableResult
    func fit(_ width: CGFloat) -> Bool {
        guard !tables.isEmpty, abs(fitted - width) > 0.5 else { return false }
        fitted = width
        for table in tables {
            table.fit(width)
        }
        revision += 1
        return true
    }

    func correct(_ manager: NSLayoutManager) -> Bool {
        let changed = tables.map { $0.correct(manager) }.contains(true)
        if changed {
            revision += 1
        }
        return changed
    }

    var fittedWidth: CGFloat {
        fitted
    }
#endif

    init(string: NSAttributedString, paragraphs: [MarkdownParagraph], link: MarkdownColor, hasBlocks: Bool, trailing: CGFloat) {
        self.string = string
        self.paragraphs = paragraphs
        self.link = link
        self.hasBlocks = hasBlocks
        self.trailing = trailing
    }
}

enum MessageMarkdown {
    enum Role: String {
        case assistant, user, reasoning
    }

    static let markerGap: CGFloat = 8

    static let keptSpacing: (between: CGFloat, end: CGFloat) = {
        func layout(_ text: String, spacing: CGFloat) -> (second: CGFloat, used: CGFloat) {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = spacing
            let storage = NSTextStorage(string: text, attributes: [.font: MarkdownFont.systemFont(ofSize: 17), .paragraphStyle: style])
            let manager = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: 1000, height: 1000))
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
            manager.ensureLayout(for: container)
            let second = manager.numberOfGlyphs > 2 ? manager.lineFragmentRect(forGlyphAt: 2, effectiveRange: nil).minY : 0
            return (second, manager.usedRect(for: container).height)
        }
        let between = (layout("A\nB", spacing: 10).second - layout("A\nB", spacing: 0).second) / 10
        let end = (layout("A", spacing: 10).used - layout("A", spacing: 0).used) / 10
        return (min(1, max(0, between)), min(1, max(0, end)))
    }()

    private static let cache: NSCache<NSString, RenderedMarkdown> = {
        let cache = NSCache<NSString, RenderedMarkdown>()
        cache.countLimit = 400
        return cache
    }()

    static func supports(_ markdown: String) -> Bool {
        !markdown.contains("![")
    }

    static func render(_ markdown: String, role: Role, scale: CGFloat, dark: Bool, flat: Bool = false) -> RenderedMarkdown {
        let key = "\(role.rawValue)|\(scale)|\(dark)|\(flat)|\(markdown)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let builder = MarkdownBuilder(style: MarkdownStyle(role: role, scale: scale, dark: dark, flat: flat))
        let rendered = builder.build(MarkdownBlocks.parse(markdown))
        cache.setObject(rendered, forKey: key)
        return rendered
    }

    static func resolve(_ color: SwiftUI.Color, dark: Bool) -> MarkdownColor {
#if canImport(UIKit)
        return UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
#else
        let source = NSColor(color)
        var resolved = source
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = NSColor(cgColor: source.cgColor) ?? source
        }
        return resolved
#endif
    }
}

struct MarkdownStyle {
    let size: CGFloat
    let scale: CGFloat
    let flat: Bool
    let base: MarkdownColor
    let text: MarkdownColor
    let secondary: MarkdownColor
    let tertiary: MarkdownColor
    let link: MarkdownColor
    let inlineCode: MarkdownColor
    let codeBackground: MarkdownColor
    let border: MarkdownColor
    let quoteBar: MarkdownColor
    let tableHeader: MarkdownColor
    let tableRule: MarkdownColor
    let divider: MarkdownColor
    let codeTheme: Splash.Theme

    init(role: MessageMarkdown.Role, scale: CGFloat, dark: Bool, flat: Bool) {
        size = ((role == .user ? Metrics.userMessageSize : Metrics.messageSize) * scale).rounded()
        self.scale = scale
        self.flat = flat
        text = MessageMarkdown.resolve(MarkdownColours.text, dark: dark)
        secondary = MessageMarkdown.resolve(MarkdownColours.secondaryText, dark: dark)
        tertiary = MessageMarkdown.resolve(MarkdownColours.checkbox, dark: dark)
        link = MessageMarkdown.resolve(MarkdownColours.link, dark: dark)
        inlineCode = MessageMarkdown.resolve(Palette.inlineCode, dark: dark)
        codeBackground = MessageMarkdown.resolve(MarkdownColours.secondaryBackground, dark: dark)
        border = MessageMarkdown.resolve(MarkdownColours.border, dark: dark)
        quoteBar = MessageMarkdown.resolve(MarkdownColours.quoteBar, dark: dark)
        tableHeader = MessageMarkdown.resolve(MarkdownColours.tableHeader, dark: dark)
        tableRule = MessageMarkdown.resolve(MarkdownColours.tableRule, dark: dark)
        divider = MessageMarkdown.resolve(MarkdownColours.divider, dark: dark)
        base = role == .reasoning ? secondary : text
        codeTheme = dark ? .wwdc17(withFont: .init(size: 16)) : .sunset(withFont: .init(size: 16))
    }
}

private struct CodeColoring: OutputFormat {
    let theme: Splash.Theme

    func makeBuilder() -> Builder {
        Builder(theme: theme)
    }

    struct Builder: OutputBuilder {
        let theme: Splash.Theme
        var parts: [(text: String, color: MarkdownColor)] = []

        mutating func addToken(_ token: String, ofType type: TokenType) {
            parts.append((token, theme.tokenColors[type] ?? theme.plainTextColor))
        }

        mutating func addPlainText(_ text: String) {
            parts.append((text, theme.plainTextColor))
        }

        mutating func addWhitespace(_ whitespace: String) {
            parts.append((whitespace, theme.plainTextColor))
        }

        func build() -> [(text: String, color: MarkdownColor)] {
            parts
        }
    }
}

private final class MarkdownBuilder {
    struct Context {
        var color: MarkdownColor
        var indent: CGFloat = 0
        var tight = false
        var level = 0
#if os(macOS)
        var blocks: [NSTextBlock] = []
#endif
    }

    struct Marker {
        let text: String
        let font: MarkdownFont
        let color: MarkdownColor
        var center: CGFloat?
    }

    private static let inlineOptions = AttributedString.MarkdownParsingOptions(
        allowsExtendedAttributes: false,
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    let style: MarkdownStyle
    private let output = NSMutableAttributedString()
    private var paragraphs: [MarkdownParagraph] = []
    private var pending: CGFloat = 0
    private var trailing: CGFloat = 0
    private var marker: Marker?
    private var hasBlocks = false
    private var endsWithRule = false
    private var required: CGFloat = 40
#if os(macOS)
    private var codes: [MarkdownCodeBox] = []
    private var quotes: [MarkdownQuoteBar] = []
    private var tables: [MarkdownTextTable] = []
#endif

    init(style: MarkdownStyle) {
        self.style = style
    }

    private var size: CGFloat { style.size }
    private var lineSpacing: CGFloat { 0.34 * size }
    private var blockGap: CGFloat { (1.16 * size).rounded() }
    private var ruleGap: CGFloat { (1.8 * size).rounded() }
    private var itemGap: CGFloat { (0.61 * size).rounded() }
    private var afterList: CGFloat { (1.98 * size).rounded() }
    private var afterHeading: CGFloat { (0.89 * size).rounded() }
    private var markerColumn: CGFloat { 1.5 * size }

    private func headingTop(_ level: Int) -> CGFloat {
        ([2.39, 1.98, 1.7, 1.7, 1.7, 1.7][level - 1] * size).rounded()
    }

    private func headingSize(_ level: Int) -> CGFloat {
        [24, 22, 20, 17, 17, 15][level - 1] / 17 * size
    }

    private func headingSpacing(_ level: Int) -> CGFloat {
        [0.17, 0.23, 0.23, 0.23, 0.23, 0.23][level - 1] * headingSize(level)
    }

    func build(_ blocks: [MarkdownBlock]) -> RenderedMarkdown {
        sequence(blocks, Context(color: style.base))
        if !endsWithRule, output.length > 0, output.string.hasSuffix("\n") {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        let rendered = RenderedMarkdown(string: output, paragraphs: paragraphs, link: style.link, hasBlocks: hasBlocks, trailing: trailing)
        rendered.minimumWidth = ceil(required)
#if os(macOS)
        rendered.codes = codes
        rendered.quotes = quotes
        rendered.tables = tables
#endif
        return rendered
    }

    private func margins(_ block: MarkdownBlock) -> (top: CGFloat, bottom: CGFloat) {
        switch block {
        case .paragraph, .code:
            return (0, blockGap)
        case .heading(let level, _):
            return (headingTop(min(max(level, 1), 6)), afterHeading)
        case .table:
            return (0, ruleGap)
        case .rule:
            return (ruleGap, ruleGap)
        case .quote(let children):
            return children.reduce((top: 0, bottom: blockGap)) { result, child in
                let inner = margins(child)
                return (max(result.top, inner.top), max(result.bottom, inner.bottom))
            }
        case .list(let list):
            return list.items.reduce((top: itemGap, bottom: afterList)) { result, item in
                let inner = itemMargins(item)
                return (max(result.top, inner.top), max(result.bottom, inner.bottom))
            }
        }
    }

    private func itemMargins(_ item: MarkdownListItem) -> (top: CGFloat, bottom: CGFloat) {
        item.blocks.reduce((top: itemGap, bottom: 0)) { result, child in
            let inner = margins(child)
            return (max(result.top, inner.top), max(result.bottom, inner.bottom))
        }
    }

    private func sequence(_ blocks: [MarkdownBlock], _ context: Context) {
        for (index, block) in blocks.enumerated() {
            if index > 0 {
                pending += max(margins(block).top, context.tight ? 0 : margins(blocks[index - 1]).bottom)
            }
            emit(block, context)
        }
    }

    private func emit(_ block: MarkdownBlock, _ context: Context) {
        switch block {
        case .paragraph(let source):
            leaf(inline(source, size: size, weight: .regular, color: context.color), font: font(size: size), context: context, lineSpacing: lineSpacing)
        case .heading(let raw, let source):
            let level = min(max(raw, 1), 6)
            let color = level == 6 ? style.secondary : style.text
            leaf(inline(source, size: headingSize(level), weight: .semibold, color: color), font: font(size: headingSize(level), weight: .semibold),
                 context: context, lineSpacing: headingSpacing(level))
        case .list(let list):
            self.list(list, context)
        case .quote(let children):
            quote(children, context)
        case .code(let language, let text):
            code(language, text, context)
        case .table(let table):
            self.table(table, context)
        case .rule:
            rule(context)
        }
    }

    private var gap: CGFloat {
        output.length == 0 ? 0 : max(0, pending - trailing * MessageMarkdown.keptSpacing.between)
    }

    private func paragraphStyle(_ context: Context, lineSpacing: CGFloat, font: MarkdownFont? = nil) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        if let font {
            let height = font.ascender - font.descender + font.leading
            paragraph.minimumLineHeight = height
            paragraph.maximumLineHeight = height
        }
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.firstLineHeadIndent = context.indent
        paragraph.headIndent = context.indent
#if os(macOS)
        paragraph.textBlocks = context.blocks
#endif
        return paragraph
    }

    private func leaf(_ content: NSMutableAttributedString, font base: MarkdownFont, context: Context, lineSpacing: CGFloat,
                      alignment: NSTextAlignment = .natural, record: Bool = true, tabs: [NSTextTab]? = nil) {
        let paragraph = paragraphStyle(context, lineSpacing: lineSpacing, font: base)
        paragraph.paragraphSpacingBefore = gap
        paragraph.alignment = alignment
        if let tabs {
            paragraph.tabStops = tabs
        }
        var prefix: NSAttributedString?
        if let marker {
            self.marker = nil
            let width = measure(marker.text, font: marker.font)
            let lead = marker.center.map { max(MessageMarkdown.markerGap, ($0 - width / 2).rounded()) } ?? MessageMarkdown.markerGap
            paragraph.firstLineHeadIndent = max(0, context.indent - lead - width)
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: context.indent, options: [:])]
            prefix = NSAttributedString(string: marker.text + "\t", attributes: [.font: marker.font, .foregroundColor: marker.color])
        }
        required = max(required, context.indent + 40)
        let start = output.length
        if let prefix {
            output.append(prefix)
        }
        let textStart = output.length
        output.append(content)
        output.append(NSAttributedString(string: "\n", attributes: [.font: base, .foregroundColor: context.color]))
        output.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: start, length: output.length - start))
        if record {
            paragraphs.append(MarkdownParagraph(range: NSRange(location: textStart, length: content.length), text: content.string))
        }
        pending = 0
        trailing = lineSpacing
        endsWithRule = false
    }

    private func flushMarker(_ context: Context) {
        guard marker != nil else { return }
        leaf(NSMutableAttributedString(), font: font(size: size), context: context, lineSpacing: lineSpacing, record: false)
    }

    private func list(_ list: MarkdownList, _ context: Context) {
        let level = context.level + 1
        let numbers = list.items.indices.map { list.start + $0 }
        let digits = monospacedDigits(size)
        let widest = list.ordered ? (numbers.map { measure("\($0).", font: digits) }.max() ?? 0) : 0
        var inner = context
        inner.tight = list.tight
        inner.level = level
        inner.indent = context.indent + max(markerColumn, widest) + MessageMarkdown.markerGap
        for (index, item) in list.items.enumerated() {
            if index > 0 {
                pending += max(itemMargins(item).top, list.tight ? 0 : itemMargins(list.items[index - 1]).bottom)
            }
            if let task = item.task {
                marker = Marker(text: (task ? "☑" : "☐") + "\u{FE0E}", font: font(size: size), color: style.tertiary)
            } else if list.ordered {
                marker = Marker(text: "\(numbers[index]).", font: digits, color: context.color)
            } else {
                marker = Marker(text: ["•", "◦", "▪"][min(level, 3) - 1], font: font(size: size), color: context.color, center: 0.88 * size)
            }
            if item.blocks.isEmpty {
                leaf(NSMutableAttributedString(), font: font(size: size), context: inner, lineSpacing: lineSpacing, record: false)
            } else {
                sequence(item.blocks, inner)
            }
            marker = nil
        }
    }

    private func quote(_ children: [MarkdownBlock], _ context: Context) {
        var inner = context
        inner.color = style.secondary
        inner.indent = context.indent + 17
#if os(macOS)
        if !style.flat {
            flushMarker(context)
            required = max(required, context.indent + 17 + 40)
            let start = output.length
            sequence(children, inner)
            let bar = MarkdownQuoteBar()
            bar.range = NSRange(location: start, length: output.length - start)
            bar.indent = context.indent
            bar.color = style.quoteBar
            quotes.append(bar)
            return
        }
#endif
        sequence(children, inner)
    }

    private func code(_ language: String?, _ text: String, _ context: Context) {
        flushMarker(context)
        let codeSize = 13 / 17 * size
        let spacing = 0.31 * codeSize
        let codeFont = MarkdownFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)
        let content = highlighted(text, language: language, font: codeFont)
        let start = output.length
#if os(macOS)
        if !style.flat {
            required = max(required, context.indent + 28 + 60)
            let box = MarkdownCodeBox()
            box.code = text
            box.title = CodeLanguage.displayName(language)
            box.background = style.codeBackground
            box.border = style.border
            box.label = style.secondary
            box.scale = style.scale
            box.indent = context.indent
            if output.length == 0 {
                let header = paragraphStyle(context, lineSpacing: 0)
                header.minimumLineHeight = MarkdownCodeBox.header
                header.maximumLineHeight = MarkdownCodeBox.header
                output.append(NSAttributedString(string: "\n", attributes: [.font: codeFont, .foregroundColor: style.text, .paragraphStyle: header]))
            }
            let codeStart = output.length
            let first = paragraphStyle(context, lineSpacing: spacing, font: codeFont)
            first.firstLineHeadIndent = context.indent + 12
            first.headIndent = context.indent + 12
            first.tailIndent = -16
            first.paragraphSpacingBefore = codeStart == start ? gap + MarkdownCodeBox.header : 0
            let rest = first.mutableCopy() as! NSMutableParagraphStyle
            rest.paragraphSpacingBefore = 0
            output.append(content)
            output.append(NSAttributedString(string: "\n", attributes: [.font: codeFont, .foregroundColor: style.text]))
            let whole = output.string as NSString
            output.addAttribute(.paragraphStyle, value: rest, range: NSRange(location: codeStart, length: output.length - codeStart))
            output.addAttribute(.paragraphStyle, value: first, range: whole.paragraphRange(for: NSRange(location: codeStart, length: 0)))
            let lastLine = whole.paragraphRange(for: NSRange(location: output.length - 1, length: 0))
            if let current = output.attribute(.paragraphStyle, at: lastLine.location, effectiveRange: nil) as? NSParagraphStyle,
               let last = current.mutableCopy() as? NSMutableParagraphStyle {
                last.paragraphSpacing = MarkdownCodeBox.bottom
                output.addAttribute(.paragraphStyle, value: last, range: lastLine)
            }
            box.range = NSRange(location: codeStart, length: content.length)
            codes.append(box)
            hasBlocks = true
            paragraphs.append(MarkdownParagraph(range: NSRange(location: codeStart, length: content.length), text: content.string))
            pending = 0
            trailing = spacing
            endsWithRule = false
            return
        }
#endif
        let first = paragraphStyle(context, lineSpacing: spacing, font: codeFont)
        first.firstLineHeadIndent = context.indent + 12
        first.headIndent = context.indent + 12
        first.paragraphSpacingBefore = gap
        let rest = first.mutableCopy() as! NSMutableParagraphStyle
        rest.paragraphSpacingBefore = 0
        content.addAttribute(.backgroundColor, value: style.codeBackground, range: NSRange(location: 0, length: content.length))
        output.append(content)
        output.append(NSAttributedString(string: "\n", attributes: [.font: codeFont, .foregroundColor: style.text]))
        let total = NSRange(location: start, length: output.length - start)
        output.addAttribute(.paragraphStyle, value: rest, range: total)
        let firstLine = (output.string as NSString).paragraphRange(for: NSRange(location: start, length: 0))
        output.addAttribute(.paragraphStyle, value: first, range: firstLine)
        paragraphs.append(MarkdownParagraph(range: NSRange(location: start, length: content.length), text: content.string))
        pending = 0
        trailing = spacing
        endsWithRule = false
    }

    private func table(_ table: MarkdownTable, _ context: Context) {
        flushMarker(context)
        let cellSize = 15 / 17 * size
        let spacing = lineSpacing
        let rows = [table.header] + table.rows
#if os(macOS)
        if !style.flat {
            required = max(required, context.indent + CGFloat(max(1, table.header.count)) * 50 + 2)
            let grid = MarkdownTextTable()
            grid.numberOfColumns = max(1, table.header.count)
            grid.layoutAlgorithm = .fixedLayoutAlgorithm
            grid.indent = context.indent
            grid.natural = Array(repeating: 0, count: grid.numberOfColumns)
            grid.minimum = Array(repeating: 0, count: grid.numberOfColumns)
            grid.collapsesBorders = true
            grid.hidesEmptyCells = false
            grid.setWidth(gap, type: .absoluteValueType, for: .margin, edge: .minY)
            grid.setWidth(context.indent, type: .absoluteValueType, for: .margin, edge: .minX)
            grid.header = style.tableHeader
            grid.rule = style.tableRule
            grid.rows = rows.count
            let start = output.length
            for (row, cells) in rows.enumerated() {
                for (column, cell) in cells.enumerated() {
                    let block = MarkdownCellBlock(table: grid, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                    block.setWidth(12.5, type: .absoluteValueType, for: .padding, edge: .minX)
                    block.setWidth(12.5, type: .absoluteValueType, for: .padding, edge: .maxX)
                    block.setWidth(9.5, type: .absoluteValueType, for: .padding, edge: .minY)
                    block.setWidth(max(0, 9.5 - spacing * MessageMarkdown.keptSpacing.between), type: .absoluteValueType, for: .padding, edge: .maxY)
                    var inner = context
                    inner.blocks.append(block)
                    let weight: MarkdownWeight = row == 0 ? .semibold : .regular
                    let paragraph = paragraphStyle(inner, lineSpacing: spacing, font: font(size: cellSize, weight: weight))
                    paragraph.firstLineHeadIndent = 0
                    paragraph.headIndent = 0
                    paragraph.alignment = alignment(table.alignments[min(column, table.alignments.count - 1)])
                    let content = inline(cell, size: cellSize, weight: weight, color: context.color, codeBackground: false)
                    if column < grid.numberOfColumns {
                        grid.natural[column] = max(grid.natural[column], ceil(content.size().width))
                        grid.minimum[column] = max(grid.minimum[column], longestWord(content.string, size: cellSize))
                    }
                    let cellStart = output.length
                    output.append(content)
                    output.append(NSAttributedString(string: "\n", attributes: [.font: font(size: cellSize, weight: weight), .foregroundColor: context.color]))
                    output.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: cellStart, length: output.length - cellStart))
                    grid.cells.append(MarkdownTableCell(block: block, range: NSRange(location: cellStart, length: output.length - cellStart), row: row, column: column))
                    paragraphs.append(MarkdownParagraph(range: NSRange(location: cellStart, length: content.length), text: content.string))
                }
            }
            grid.range = NSRange(location: start, length: output.length - start)
            tables.append(grid)
            hasBlocks = true
            pending = 0
            trailing = 0
            endsWithRule = false
            return
        }
#endif
        let pieces = rows.enumerated().map { row, cells in
            cells.map { inline($0, size: cellSize, weight: row == 0 ? .semibold : .regular, color: context.color, codeBackground: false) }
        }
        var widths: [CGFloat] = []
        for cells in pieces {
            for (column, piece) in cells.enumerated() {
                let width = ceil(piece.size().width)
                if column < widths.count {
                    widths[column] = max(widths[column], width)
                } else {
                    widths.append(width)
                }
            }
        }
        var tabs: [NSTextTab] = []
        var location = context.indent
        for width in widths.dropLast() {
            location += width + 24
            tabs.append(NSTextTab(textAlignment: .left, location: location, options: [:]))
        }
        for (row, cells) in pieces.enumerated() {
            let content = NSMutableAttributedString()
            let weight: MarkdownWeight = row == 0 ? .semibold : .regular
            for (column, piece) in cells.enumerated() {
                if column > 0 {
                    content.append(NSAttributedString(string: "\t", attributes: [.font: font(size: cellSize)]))
                }
                content.append(piece)
            }
            leaf(content, font: font(size: cellSize, weight: weight), context: context, lineSpacing: spacing, tabs: tabs)
            if row < rows.count - 1 {
                pending = itemGap
            }
        }
    }

    private func rule(_ context: Context) {
        flushMarker(context)
        let paragraph = paragraphStyle(context, lineSpacing: 0)
        paragraph.paragraphSpacingBefore = gap
        paragraph.minimumLineHeight = 1
        paragraph.maximumLineHeight = 1
        var attributes: [NSAttributedString.Key: Any] = [.font: MarkdownFont.systemFont(ofSize: 1), .paragraphStyle: paragraph]
        if !style.flat {
            attributes[.markdownRule] = style.divider
        }
        output.append(NSAttributedString(string: "\n", attributes: attributes))
        pending = 0
        trailing = 0
        endsWithRule = true
    }

    private func alignment(_ value: MarkdownCellAlignment) -> NSTextAlignment {
        switch value {
        case .leading: return .natural
        case .center: return .center
        case .trailing: return .right
        }
    }

    private func highlighted(_ code: String, language: String?, font codeFont: MarkdownFont) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        guard language != nil else {
            result.append(NSAttributedString(string: code, attributes: [.font: codeFont, .foregroundColor: style.text]))
            return result
        }
        let parts = SyntaxHighlighter(format: CodeColoring(theme: style.codeTheme)).highlight(code)
        for part in parts {
            result.append(NSAttributedString(string: part.text, attributes: [.font: codeFont, .foregroundColor: part.color]))
        }
        if result.string != code {
            return NSMutableAttributedString(string: code, attributes: [.font: codeFont, .foregroundColor: style.text])
        }
        return result
    }

    private func inline(_ source: String, size: CGFloat, weight: MarkdownWeight, color: MarkdownColor, codeBackground: Bool = true) -> NSMutableAttributedString {
        let text = Self.joined(source)
        let result = NSMutableAttributedString()
        guard let parsed = try? AttributedString(markdown: text, options: Self.inlineOptions) else {
            result.append(NSAttributedString(string: text, attributes: [.font: font(size: size, weight: weight), .foregroundColor: color]))
            return result
        }
        for run in parsed.runs {
            let piece = String(parsed[run.range].characters)
            let intent = run.inlinePresentationIntent ?? []
            let code = intent.contains(.code)
            let strong = intent.contains(.stronglyEmphasized)
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(size: code ? size * 0.88 : size, weight: strong ? .semibold : weight, italic: intent.contains(.emphasized), code: code),
                .foregroundColor: color,
            ]
            if intent.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if code, codeBackground {
                attributes[style.flat ? .backgroundColor : .markdownInlineCode] = style.inlineCode
            }
            if let link = run.link {
                attributes[.link] = link
                attributes[.foregroundColor] = style.link
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: piece, attributes: attributes))
        }
        detectLinks(result)
        return result
    }

    private func detectLinks(_ string: NSMutableAttributedString) {
        let text = string.string
        guard let detector = Self.detector, text.contains("://") || text.contains("www.") || text.contains("@") else { return }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        for match in detector.matches(in: text, options: [], range: whole) {
            guard let url = match.url else { continue }
            let found = (text as NSString).substring(with: match.range).lowercased()
            guard found.hasPrefix("http://") || found.hasPrefix("https://") || found.hasPrefix("www.") || url.scheme == "mailto" else { continue }
            var taken = false
            string.enumerateAttributes(in: match.range, options: []) { attributes, _, stop in
                if attributes[.link] != nil || attributes[.markdownInlineCode] != nil || attributes[.backgroundColor] != nil {
                    taken = true
                    stop.pointee = true
                }
            }
            guard !taken else { continue }
            string.addAttributes([.link: url, .foregroundColor: style.link, .underlineStyle: NSUnderlineStyle.single.rawValue], range: match.range)
        }
    }

    private static func joined(_ source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var result = ""
        for (index, raw) in lines.enumerated() {
            var line = String(raw.drop { $0 == " " })
            if index == lines.count - 1 {
                result += trimmedEnd(line)
                break
            }
            if line.hasSuffix("\\") {
                line.removeLast()
                result += line + "\u{2028}"
            } else if line.hasSuffix("  ") {
                result += trimmedEnd(line) + "\u{2028}"
            } else {
                result += trimmedEnd(line) + " "
            }
        }
        return result
    }

    private static func trimmedEnd(_ line: String) -> String {
        var end = line.endIndex
        while end > line.startIndex, line[line.index(before: end)] == " " {
            end = line.index(before: end)
        }
        return String(line[..<end])
    }

    private func font(size: CGFloat, weight: MarkdownWeight = .regular, italic: Bool = false, code: Bool = false) -> MarkdownFont {
        let base = code ? MarkdownFont.monospacedSystemFont(ofSize: size, weight: weight) : MarkdownFont.systemFont(ofSize: size, weight: weight)
        guard italic else { return base }
#if canImport(UIKit)
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(.traitItalic) else { return base }
        return UIFont(descriptor: descriptor, size: size)
#else
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? base
#endif
    }

    private func monospacedDigits(_ size: CGFloat) -> MarkdownFont {
        MarkdownFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }

    private func longestWord(_ text: String, size: CGFloat) -> CGFloat {
        let fonts = [font(size: size, weight: .semibold), MarkdownFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular)]
        let widest = text.split(whereSeparator: \.isWhitespace).map { word in
            fonts.map { measure(String(word), font: $0) }.max() ?? 0
        }.max() ?? 0
        return min(widest + 1, 16 * self.size)
    }

    private func measure(_ text: String, font: MarkdownFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}
