#if os(macOS)
import SwiftUI
import AppKit

struct MessageText: NSViewRepresentable {
    static let defaultsKey = "AkaiNativeText"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) == nil || UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static func handles(_ markdown: String) -> Bool {
        enabled && MessageMarkdown.supports(markdown)
    }

    let markdown: String
    var role: MessageMarkdown.Role = .assistant

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MessageTextView {
        let view = MessageTextView.make()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: MessageTextView, context: Context) {
        context.coordinator.openURL = context.environment.openURL
        view.show(rendered(context.environment))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MessageTextView, context: Context) -> CGSize? {
        MessageLayout.size(of: rendered(context.environment), width: proposal.width)
    }

    private func rendered(_ environment: EnvironmentValues) -> RenderedMarkdown {
        MessageMarkdown.render(markdown, role: role, scale: environment.textScale, dark: environment.colorScheme == .dark)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var openURL: OpenURLAction?

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = (link as? URL) ?? (link as? String).flatMap({ URL(string: $0) }) else { return false }
            if let openURL {
                openURL(url)
            } else {
                NSWorkspace.shared.open(url)
            }
            return true
        }
    }
}

enum MessageLayout {
    private static let storage = NSTextStorage()
    private static let manager = NSLayoutManager()
    private static let container: NSTextContainer = {
        let container = NSTextContainer(size: CGSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.backgroundLayoutEnabled = false
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        return container
    }()

    static func size(of rendered: RenderedMarkdown, width proposed: CGFloat?) -> CGSize {
        let width = max(rendered.minimumWidth, proposed.flatMap { $0.isFinite ? $0 : nil } ?? 100_000)
        if let size = rendered.sizes[width] {
            return size
        }
        let container = self.container
        let previous = rendered.fittedWidth
        rendered.fit(width)
        container.size = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        storage.setAttributedString(rendered.string)
        manager.ensureLayout(for: container)
        var passes = 0
        while passes < 2, rendered.correct(manager) {
            manager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
            manager.ensureLayout(for: container)
            passes += 1
        }
        let used = manager.usedRect(for: container)
        let height = bottom(of: rendered, manager: manager, used: used)
        storage.setAttributedString(NSAttributedString())
        if previous > 0 {
            rendered.fit(previous)
        }
        let size = CGSize(width: rendered.hasBlocks ? width : min(width, ceil(used.maxX) + 1), height: max(1, ceil(height)))
        rendered.sizes[width] = size
        return size
    }

    static func bottom(of rendered: RenderedMarkdown, manager: NSLayoutManager, used: NSRect) -> CGFloat {
        var height = used.maxY - rendered.trailing * MessageMarkdown.keptSpacing.end
        for code in rendered.codes {
            height = max(height, manager.box(of: code).maxY)
        }
        for table in rendered.tables {
            height = max(height, manager.frame(of: table).maxY)
        }
        return height
    }
}

final class MarkdownCodeBox {
    static let header: CGFloat = 46
    static let bottom: CGFloat = 10

    var range = NSRange(location: 0, length: 0)
    var indent: CGFloat = 0
    var code = ""
    var title = ""
    var background = NSColor.clear
    var border = NSColor.clear
    var label = NSColor.secondaryLabelColor
    var scale: CGFloat = 1
}

final class MarkdownQuoteBar {
    var range = NSRange(location: 0, length: 0)
    var indent: CGFloat = 0
    var color = NSColor.clear
}

struct MarkdownTableCell {
    let block: NSTextTableBlock
    let range: NSRange
    let row: Int
    let column: Int
}

final class MarkdownTextTable: NSTextTable {
    var range = NSRange(location: 0, length: 0)
    var header = NSColor.clear
    var rule = NSColor.clear
    var rows = 0
    var cells: [MarkdownTableCell] = []
    var indent: CGFloat = 0
    var natural: [CGFloat] = []
    var minimum: [CGFloat] = []

    private var targets: [CGFloat] = []
    private var adjust: [CGFloat] = []
    private static let padding: CGFloat = 25

    func fit(_ available: CGFloat) {
        guard !natural.isEmpty else { return }
        let padding = Self.padding
        let room = max(CGFloat(natural.count) * (padding + 8), floor(available - indent - width(for: .margin, edge: .minY) - 4))
        let full = natural.map { $0 + padding + 1 }
        let least = zip(minimum, full).map { min($0 + padding, $1) }
        var widths: [CGFloat]
        if full.reduce(0, +) <= room {
            widths = full
        } else if least.reduce(0, +) <= room {
            let spare = room - least.reduce(0, +)
            let wants = zip(full, least).map { $0 - $1 }
            let total = wants.reduce(0, +)
            widths = zip(least, wants).map { $0 + (total > 0 ? floor(spare * $1 / total) : 0) }
        } else {
            var cap = room / CGFloat(least.count)
            var used: CGFloat = 0
            for (index, value) in least.sorted().enumerated() {
                let share = (room - used) / CGFloat(least.count - index)
                if value > share {
                    cap = share
                    break
                }
                used += value
            }
            widths = least.map { max(padding + 8, floor(min($0, cap))) }
        }
        targets = widths
        if adjust.count != widths.count {
            adjust = Array(repeating: 0, count: widths.count)
        }
        apply()
    }

    func correct(_ manager: NSLayoutManager) -> Bool {
        guard !targets.isEmpty else { return false }
        var changed = false
        for cell in cells where cell.row == 0 && cell.column < targets.count {
            let actual = manager.box(of: cell.block, range: cell.range).width
            let delta = targets[cell.column] - actual
            guard actual > 0, abs(delta) > 0.5 else { continue }
            adjust[cell.column] = min(80, max(-80, adjust[cell.column] + delta))
            changed = true
        }
        if changed {
            apply()
        }
        return changed
    }

    private func apply() {
        setContentWidth(zip(targets, adjust).map { $0 + $1 }.reduce(0, +), type: .absoluteValueType)
        for cell in cells where cell.column < targets.count {
            cell.block.setContentWidth(max(1, targets[cell.column] + adjust[cell.column] - Self.padding), type: .absoluteValueType)
        }
    }

    override func copy(with zone: NSZone? = nil) -> Any {
        self
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as AnyObject?) === self
    }

    override var hash: Int {
        ObjectIdentifier(self).hashValue
    }
}

final class MarkdownCellBlock: NSTextTableBlock {
    override func copy(with zone: NSZone? = nil) -> Any {
        self
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as AnyObject?) === self
    }

    override var hash: Int {
        ObjectIdentifier(self).hashValue
    }
}

extension NSLayoutManager {
    func box(of block: NSTextBlock, range: NSRange) -> NSRect {
        guard range.length > 0 else { return .zero }
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let bounds = boundsRect(for: block, glyphRange: glyphs)
        let left = block.width(for: .margin, edge: .minX)
        let top = block.width(for: .margin, edge: .minY)
        let right = block.width(for: .margin, edge: .maxX)
        let bottom = block.width(for: .margin, edge: .maxY)
        return NSRect(x: bounds.minX + left, y: bounds.minY + top, width: max(0, bounds.width - left - right), height: max(0, bounds.height - top - bottom))
    }

    func lineBox(at character: Int) -> NSRect? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let index = min(max(0, character), storage.length - 1)
        let glyph = glyphIndexForCharacter(at: index)
        guard glyph < numberOfGlyphs else { return nil }
        let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let baseline = fragment.minY + location(forGlyphAt: glyph).y
        let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont ?? NSFont.systemFont(ofSize: 13)
        return NSRect(x: fragment.minX, y: baseline - font.ascender, width: fragment.width, height: font.ascender - font.descender)
    }

    func box(of code: MarkdownCodeBox) -> NSRect {
        guard let container = textContainers.first,
              let first = lineBox(at: code.range.location),
              let last = lineBox(at: max(code.range.location, NSMaxRange(code.range) - 1)) else { return .zero }
        let top = first.minY - MarkdownCodeBox.header
        let bottom = last.maxY + MarkdownCodeBox.bottom
        return NSRect(x: code.indent, y: top, width: max(0, container.size.width - code.indent), height: max(0, bottom - top))
    }

    func bar(of quote: MarkdownQuoteBar) -> NSRect {
        guard quote.range.length > 0,
              let first = lineBox(at: quote.range.location),
              let last = lineBox(at: NSMaxRange(quote.range) - 1) else { return .zero }
        return NSRect(x: quote.indent, y: first.minY, width: 3, height: max(0, last.maxY - first.minY))
    }

    func frame(of table: MarkdownTextTable) -> NSRect {
        let union = table.cells.reduce(NSRect.null) { $0.union(box(of: $1.block, range: $1.range)) }
        return union.isNull ? .zero : union
    }
}

final class MessageLayoutManager: NSLayoutManager {
    weak var owner: MessageTextView?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        if let owner, let rendered = owner.rendered {
            decorate(rendered, glyphs: glyphsToShow, origin: origin, copied: owner.copied)
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    private func decorate(_ rendered: RenderedMarkdown, glyphs: NSRange, origin: NSPoint, copied: MarkdownCodeBox?) {
        guard let storage = textStorage else { return }
        for quote in rendered.quotes {
            drawQuote(quote, origin: origin)
        }
        for code in rendered.codes {
            drawCode(code, origin: origin, copied: code === copied)
        }
        for table in rendered.tables {
            drawTable(table, origin: origin)
        }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        storage.enumerateAttribute(.markdownInlineCode, in: characters, options: []) { value, range, _ in
            guard let color = value as? NSColor else { return }
            drawInlineCode(range, color: color, origin: origin)
        }
        storage.enumerateAttribute(.markdownRule, in: characters, options: []) { value, range, _ in
            guard let color = value as? NSColor, range.length > 0 else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            color.setFill()
            NSRect(x: line.minX + origin.x, y: line.maxY - 1 + origin.y, width: line.width, height: 1).fill()
        }
    }

    private func drawQuote(_ quote: MarkdownQuoteBar, origin: NSPoint) {
        let bar = bar(of: quote).offsetBy(dx: origin.x, dy: origin.y)
        guard bar.height > 0 else { return }
        quote.color.setFill()
        NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
    }

    private func drawCode(_ code: MarkdownCodeBox, origin: NSPoint, copied: Bool) {
        let box = box(of: code).offsetBy(dx: origin.x, dy: origin.y)
        guard box.width > 0, box.height > 0 else { return }
        let shape = NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12)
        code.background.setFill()
        shape.fill()
        code.border.setFill()
        NSRect(x: box.minX, y: box.minY + 35.5, width: box.width, height: 0.5).fill()
        code.border.setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
        let font = NSFont.systemFont(ofSize: MessageTextView.appSize(Metrics.type(13), code.scale))
        let title = NSAttributedString(string: code.title, attributes: [.font: font, .foregroundColor: code.label])
        let titleSize = title.size()
        title.draw(at: NSPoint(x: box.minX + 12, y: box.minY + (36 - titleSize.height) / 2))
        let button = MessageTextView.button(in: box, block: code, copied: copied)
        var x = button.frame.midX - button.content / 2
        if let text = button.text {
            let size = text.size()
            text.draw(at: NSPoint(x: x, y: box.minY + (36 - size.height) / 2))
            x += size.width + 6
        }
        if let icon = button.icon {
            let size = icon.size
            icon.draw(in: NSRect(x: x, y: box.minY + (36 - size.height) / 2, width: size.width, height: size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private func drawTable(_ table: MarkdownTextTable, origin: NSPoint) {
        let cells = table.cells.map { (cell: $0, rect: box(of: $0.block, range: $0.range).offsetBy(dx: origin.x, dy: origin.y)) }
        let frame = cells.reduce(NSRect.null) { $0.union($1.rect) }
        guard !frame.isNull, frame.width > 0, frame.height > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).addClip()
        let header = cells.filter { $0.cell.row == 0 }.reduce(NSRect.null) { $0.union($1.rect) }
        if !header.isNull {
            table.header.setFill()
            NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: header.maxY - frame.minY).fill()
        }
        table.rule.setFill()
        let rows = Dictionary(grouping: cells, by: { $0.cell.row })
        for row in rows.keys.sorted().dropLast() {
            let bottom = rows[row]?.map(\.rect.maxY).max() ?? frame.minY
            NSRect(x: frame.minX, y: bottom - 0.5, width: frame.width, height: 1).fill()
        }
        let columns = Dictionary(grouping: cells, by: { $0.cell.column })
        for column in columns.keys.sorted().dropLast() {
            let right = columns[column]?.map(\.rect.maxX).max() ?? frame.minX
            NSRect(x: right - 0.5, y: frame.minY, width: 1, height: frame.height).fill()
        }
        table.rule.setStroke()
        let outline = NSBezierPath(rect: frame.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawInlineCode(_ range: NSRange, color: NSColor, origin: NSPoint) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? NSFont.systemFont(ofSize: 13)
        color.setFill()
        enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, lineGlyphs, _ in
            let part = NSIntersectionRange(glyphs, lineGlyphs)
            guard part.length > 0 else { return }
            let bounds = self.boundingRect(forGlyphRange: part, in: container)
            let baseline = line.minY + self.location(forGlyphAt: part.location).y
            let rect = NSRect(x: bounds.minX + origin.x, y: baseline - font.ascender + origin.y, width: bounds.width, height: font.ascender - font.descender + font.leading)
            rect.fill()
        }
    }
}

final class MessageTextView: NSTextView {
    private(set) var rendered: RenderedMarkdown?
    private var revision = -1
    fileprivate(set) var copied: MarkdownCodeBox?
    private var elements: [NSAccessibilityElement] = []

    static func make() -> MessageTextView {
        let storage = NSTextStorage()
        let manager = MessageLayoutManager()
        storage.addLayoutManager(manager)
        manager.backgroundLayoutEnabled = false
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        let view = MessageTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 20), textContainer: container)
        manager.owner = view
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = false
        view.drawsBackground = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.autoresizingMask = []
        view.usesFindBar = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.focusRingType = .none
        return view
    }

    static func appSize(_ size: CGFloat, _ scale: CGFloat) -> CGFloat {
        (size * scale * 2).rounded() / 2
    }

    static func button(in box: NSRect, block: MarkdownCodeBox, copied: Bool) -> (frame: NSRect, content: CGFloat, text: NSAttributedString?, icon: NSImage?) {
        let label = NSFont.systemFont(ofSize: appSize(Metrics.type(13), block.scale))
        let configuration = NSImage.SymbolConfiguration(pointSize: appSize(Metrics.type(14), block.scale), weight: .regular)
        let color = block.label
        let icon = NSImage(systemSymbolName: copied ? "checkmark" : "square.on.square", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration.applying(NSImage.SymbolConfiguration(paletteColors: [color])))
        let text = copied ? NSAttributedString(string: String(localized: "Copied"), attributes: [.font: label, .foregroundColor: color]) : nil
        var content = icon?.size.width ?? 0
        if let text {
            content += text.size().width + 6
        }
        let width = max(44, content + 24)
        return (NSRect(x: box.maxX - width, y: box.minY, width: width, height: 36), content, text, icon)
    }

    func show(_ next: RenderedMarkdown) {
        guard next !== rendered else { return }
        rendered = next
        revision = -1
        copied = nil
        linkTextAttributes = [
            .foregroundColor: next.link,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        fitContainer()
        textStorage?.setAttributedString(next.string)
        refit()
        elements = next.paragraphs.map { MessageParagraphElement(view: self, paragraph: $0) }
            + next.codes.map { CodeCopyElement(view: self, block: $0) }
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitContainer()
    }

    private func fitContainer() {
        guard let container = textContainer else { return }
        let width = max(bounds.width, rendered?.minimumWidth ?? 40)
        if abs(container.size.width - width) > 0.01 {
            container.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        }
        refit()
    }

    private func refit() {
        guard let rendered, !rendered.tables.isEmpty, let container = textContainer,
              let manager = layoutManager, let storage = textStorage, storage.length > 0 else { return }
        rendered.fit(container.size.width)
        guard rendered.revision != revision else { return }
        let whole = NSRange(location: 0, length: storage.length)
        manager.invalidateLayout(forCharacterRange: whole, actualCharacterRange: nil)
        manager.ensureLayout(for: container)
        var passes = 0
        while passes < 2, rendered.correct(manager) {
            manager.invalidateLayout(forCharacterRange: whole, actualCharacterRange: nil)
            manager.ensureLayout(for: container)
            passes += 1
        }
        revision = rendered.revision
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        refit()
        super.draw(dirtyRect)
    }

    func buttonRect(for block: MarkdownCodeBox) -> NSRect? {
        guard let manager = layoutManager else { return nil }
        let box = manager.box(of: block)
        guard box.width > 0 else { return nil }
        let origin = textContainerOrigin
        return Self.button(in: box, block: block, copied: block === copied).frame.offsetBy(dx: origin.x, dy: origin.y)
    }

    func copyCode(_ block: MarkdownCodeBox) {
        Clipboard.shared.setString(block.code)
        copied = block
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.copied === block else { return }
            self.copied = nil
            self.needsDisplay = true
        }
    }

    func screenRect(for range: NSRange) -> NSRect {
        guard let manager = layoutManager, let container = textContainer, let window, range.length > 0 else { return .zero }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let origin = textContainerOrigin
        let rect = manager.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
        return window.convertToScreen(convert(rect, to: nil))
    }

    func screenRect(of local: NSRect) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(local, to: nil))
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let block = rendered?.codes.first(where: { buttonRect(for: $0)?.contains(point) == true }) {
            copyCode(block)
            return
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        let selection = selectedRange()
        if selection.length > 0, index >= selection.location, index <= NSMaxRange(selection) {
            super.rightMouseDown(with: event)
        } else if let next = nextResponder {
            next.rightMouseDown(with: event)
        } else {
            super.rightMouseDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned, selectedRange().length > 0 {
            setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        }
        return resigned
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .group
    }

    override func accessibilityValue() -> String? {
        nil
    }

    override func accessibilityChildren() -> [Any]? {
        elements
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        elements.first { $0.accessibilityFrame().contains(point) } ?? self
    }
}

private final class MessageParagraphElement: NSAccessibilityElement {
    weak var view: MessageTextView?
    let paragraph: MarkdownParagraph

    init(view: MessageTextView, paragraph: MarkdownParagraph) {
        self.view = view
        self.paragraph = paragraph
        super.init()
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .staticText
    }

    override func accessibilityValue() -> Any? {
        paragraph.text
    }

    override func accessibilityFrame() -> NSRect {
        view?.screenRect(for: paragraph.range) ?? .zero
    }

    override func accessibilityParent() -> Any? {
        view
    }
}

private final class CodeCopyElement: NSAccessibilityElement {
    weak var view: MessageTextView?
    let block: MarkdownCodeBox

    init(view: MessageTextView, block: MarkdownCodeBox) {
        self.view = view
        self.block = block
        super.init()
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        String(localized: "Copy")
    }

    override func accessibilityFrame() -> NSRect {
        guard let view, let rect = view.buttonRect(for: block) else { return .zero }
        return view.screenRect(of: rect)
    }

    override func accessibilityParent() -> Any? {
        view
    }

    override func accessibilityPerformPress() -> Bool {
        view?.copyCode(block)
        return view != nil
    }
}
#endif
