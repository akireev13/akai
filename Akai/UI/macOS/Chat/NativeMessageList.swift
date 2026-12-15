#if os(macOS)
import AppKit
import SwiftUI

struct NativeRowState: Equatable {
    let message: ChatMessage
    let queued: Bool
    let joining: Bool
    let canRegenerate: Bool
    let editing: Bool
    let width: CGFloat
}

struct NativeListRow {
    let id: String
    let state: NativeRowState
    let view: AnyView
}

@Observable
final class NativeListModel {
    var following = true
    var near = true
    @ObservationIgnored weak var coordinator: NativeListCoordinator?
    @ObservationIgnored var mark: ChatScrollMark?
}

struct NativeMessageList: View {
    static let enabled = UserDefaults.standard.object(forKey: "AkaiNativeList") == nil || UserDefaults.standard.bool(forKey: "AkaiNativeList")

    let chatKey: String
    let savedMark: ChatScrollMark?
    let onLeave: (ChatScrollMark?, String) -> Void
    let rows: [NativeListRow]
    @State private var model = NativeListModel()
    @State private var insets = EdgeInsets()

    private var showsJump: Bool {
        !model.following && !model.near
    }

    var body: some View {
        ZStack {
            NativeMessageTable(rows: rows, savedMark: savedMark, insets: insets, model: model)
                .ignoresSafeArea(edges: .vertical)
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { value in
                    insets = value
                }
        }
        .overlay(alignment: .bottom) {
            ZStack {
                if showsJump {
                    ScrollToLatestButton {
                        model.coordinator?.jump()
                    }
                    .transition(.opacity.combined(with: .offset(y: 10)))
                }
            }
            .offset(y: 20)
            .animation(.interpolatingSpring(mass: 1, stiffness: 380, damping: 39), value: showsJump)
        }
        .onDisappear {
#if DEBUG
            ScrollLog.note("native leave \(chatKey) following \(model.following) mark \(model.mark.map { "\($0)" } ?? "none")")
#endif
            onLeave(model.following ? nil : model.mark, chatKey)
        }
    }
}

private struct NativeMessageTable: NSViewRepresentable {
    let rows: [NativeListRow]
    let savedMark: ChatScrollMark?
    let insets: EdgeInsets
    let model: NativeListModel

    func makeCoordinator() -> NativeListCoordinator {
        NativeListCoordinator(model: model, mark: savedMark)
    }

    func makeNSView(context: Context) -> NSScrollView {
        model.coordinator = context.coordinator
        return context.coordinator.scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.update(rows: rows, environment: context.environment, insets: insets)
    }
}

@MainActor
final class NativeListCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private static let cellID = NSUserInterfaceItemIdentifier("message")

    let scroll = NativeChatScrollView()
    private let table = NativeChatTable()
    private let sizer = NSHostingController(rootView: AnyView(EmptyView()))
    private let model: NativeListModel
    private var mark: ChatScrollMark?
    private var rows: [NativeListRow] = []
    private var heights: [String: CGFloat] = [:]
    private var measured: [String: NativeRowState] = [:]
    private var pending: [String: CGFloat] = [:]
    private var flushing = false
    private var environment = EnvironmentValues()
    private var insets = NSEdgeInsets()
    private var width: CGFloat = 0
    private var bounds = NSRect.zero
    private var positioned = false
    private var following = true
    private var adjusting = false
    private var jumping = false
    private var attached = false
    private var userMoved = false
    private var generation = 0

    private var clip: NSClipView {
        scroll.contentView
    }

    private var contentHeight: CGFloat {
        rows.isEmpty ? 0 : table.rect(ofRow: rows.count - 1).maxY
    }

    private var distanceToEnd: CGFloat {
        contentHeight + insets.bottom - clip.bounds.maxY
    }

    init(model: NativeListModel, mark: ChatScrollMark?) {
        self.model = model
        self.mark = mark
        super.init()
        sizer.sizingOptions = []
        sizer.safeAreaRegions = []
        let column = NSTableColumn(identifier: Self.cellID)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.usesAutomaticRowHeights = false
        table.refusesFirstResponder = true
        table.focusRingType = .none
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.alphaValue = 0
        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.onLayout = { [weak self] in
            self?.resized()
        }
        scroll.onWindow = { [weak self] window in
            self?.attached = window != nil
        }
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    func update(rows new: [NativeListRow], environment: EnvironmentValues, insets edges: EdgeInsets) {
        self.environment = environment
        generation &+= 1
        let inset = NSEdgeInsets(top: edges.top + 16, left: 0, bottom: edges.bottom, right: 0)
        let old = rows
        rows = new
        quietly {
            if inset.top != insets.top || inset.bottom != insets.bottom {
                insets = inset
                scroll.contentInsets = inset
            }
        }
        guard positioned else {
            resized()
            return
        }
        apply(old: old)
    }

    func jump() {
        Haptics.shared.selection()
        following = true
        jumping = true
        quietly {
            noteHeights(measureTail())
        }
        let target = max(-insets.top, contentHeight + insets.bottom - clip.bounds.height)
        let view = clip
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.animator().setBoundsOrigin(NSPoint(x: view.bounds.minX, y: target))
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.jumping = false
                self.scroll.reflectScrolledClipView(self.clip)
                if self.following {
                    self.scrollToEnd()
                }
                self.report()
            }
        }
        report()
    }

    private func quietly(_ work: () -> Void) {
        let previous = adjusting
        adjusting = true
        work()
        adjusting = previous
        bounds = clip.bounds
    }

    private func apply(old: [NativeListRow]) {
        let anchor = following ? nil : topAnchor()
        let oldIDs = old.map(\.id)
        let newIDs = rows.map(\.id)
        quietly {
            if newIDs.count >= oldIDs.count, Array(newIDs.prefix(oldIDs.count)) == oldIDs {
                if newIDs.count > oldIDs.count {
                    if rows[oldIDs.count...].contains(where: { $0.state.message.isUser && $0.id.hasPrefix("local-") }) {
                        following = true
                    }
                    table.insertRows(at: IndexSet(integersIn: oldIDs.count..<newIDs.count), withAnimation: [])
                }
                if old.last?.state.message.prompts.count != rows.last?.state.message.prompts.count, newIDs.count == oldIDs.count {
                    following = true
                }
                refreshCells()
            } else {
                if newIDs.count < oldIDs.count {
                    following = true
                }
                table.reloadData()
            }
            noteHeights(measureAround())
            settle(anchor)
        }
    }

    private func position() {
        quietly {
            table.reloadData()
            if let mark, let index = rows.firstIndex(where: { $0.id == mark.id }) {
                following = false
                var touched = IndexSet()
                var filled: CGFloat = 0
                var cursor = max(0, index - 2)
                while cursor < rows.count, filled < clip.bounds.height * 2 {
                    if measure(cursor) {
                        touched.insert(cursor)
                    }
                    filled += height(cursor)
                    cursor += 1
                }
                noteHeights(touched)
                move(to: table.rect(ofRow: index).minY + mark.offset - insets.top)
                noteHeights(measureAround())
                move(to: table.rect(ofRow: index).minY + mark.offset - insets.top)
#if DEBUG
                ScrollLog.note("native position \(mark.id) offset \(mark.offset) row \(index) minY \(table.rect(ofRow: index).minY) clip \(clip.bounds.minY) height \(clip.bounds.height) table \(table.frame.height) content \(contentHeight)")
#endif
                restore(mark)
            } else {
                following = true
                scrollToEnd()
                noteHeights(measureAround())
                scrollToEnd()
            }
        }
        scroll.alphaValue = 1
        report()
    }

    private func restore(_ mark: ChatScrollMark) {
        Task { @MainActor [weak self] in
            for delay in [50, 150, 300] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !self.userMoved, !self.following, let index = self.rows.firstIndex(where: { $0.id == mark.id }) else { return }
                self.quietly {
                    self.noteHeights(self.measureAround())
                    self.move(to: self.table.rect(ofRow: index).minY + mark.offset - self.insets.top)
                }
#if DEBUG
                ScrollLog.note("native restore pass \(delay) clip \(self.clip.bounds.minY) minY \(self.table.rect(ofRow: index).minY)")
#endif
                self.report()
            }
        }
    }

    private func resized() {
        let size = clip.bounds.size
        guard size.width > 1, size.height > 1 else { return }
        if abs(size.width - width) > 0.5 {
            let first = width == 0
            width = size.width
            if !first {
                let anchor = following ? nil : topAnchor()
                measured.removeAll()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.quietly {
                        self.noteHeights(self.measureAround())
                        self.settle(anchor)
                    }
                }
                return
            }
        }
        guard positioned else {
            guard !rows.isEmpty else { return }
            positioned = true
            Task { @MainActor [weak self] in
                self?.position()
            }
            return
        }
        if abs(size.height - bounds.height) > 0.5, following {
            Task { @MainActor [weak self] in
                guard let self, self.following else { return }
                self.quietly {
                    self.scrollToEnd()
                }
                self.report()
            }
        }
    }

    @objc private func scrolled() {
        guard positioned, !adjusting, attached else { return }
        let now = clip.bounds
        guard now.height > 40, now.width > 40 else { return }
        let moved = abs(now.minY - bounds.minY) > 0.25 && abs(now.height - bounds.height) < 0.5
        bounds = now
        if moved {
            userMoved = true
        }
        if jumping {
            report()
            return
        }
        if moved {
            following = distanceToEnd < 4
        }
        report()
    }

    private func reported(_ id: String, _ value: CGFloat) {
        pending[id] = max(1, ceil(value))
        guard !flushing else { return }
        flushing = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            self?.flush()
        }
    }

    private func flush() {
        flushing = false
        let values = pending
        pending.removeAll()
        var indexes = IndexSet()
        for (index, row) in rows.enumerated() {
            guard let value = values[row.id] else { continue }
            if let known = heights[row.id], abs(known - value) <= 0.5 {
                continue
            }
            indexes.insert(index)
        }
        guard !indexes.isEmpty else { return }
        let anchor = following ? nil : steadyAnchor(avoiding: indexes)
        for index in indexes {
            let row = rows[index]
#if DEBUG
            ScrollLog.note("native reported \(row.id) \(heights[row.id] ?? -1) -> \(values[row.id] ?? -1)")
#endif
            heights[row.id] = values[row.id]
        }
        quietly {
            noteHeights(indexes)
            if !jumping {
                settle(anchor)
            }
        }
        report()
    }

    private func settle(_ anchor: (id: String, offset: CGFloat)?) {
        if following {
            scrollToEnd()
        } else if let anchor, let index = rows.firstIndex(where: { $0.id == anchor.id }) {
            move(to: table.rect(ofRow: index).minY + anchor.offset - insets.top)
        }
#if DEBUG
        ScrollLog.note("native settle following \(following) clip \(clip.bounds.minY) height \(clip.bounds.height) content \(contentHeight) table \(table.frame.height) insets \(insets.top)/\(insets.bottom) distance \(distanceToEnd)")
#endif
        report()
    }

    private func scrollToEnd() {
        noteHeights(measureTail())
        move(to: contentHeight + insets.bottom - clip.bounds.height)
    }

    private func move(to y: CGFloat) {
        if table.frame.height + 0.5 < contentHeight {
            table.tile()
        }
        let lowest = -insets.top
        let highest = max(lowest, contentHeight + insets.bottom - clip.bounds.height)
        let target = min(max(y, lowest), highest)
        guard abs(clip.bounds.minY - target) > 0.25 else { return }
        let previous = adjusting
        adjusting = true
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: target))
        scroll.reflectScrolledClipView(clip)
        adjusting = previous
        bounds = clip.bounds
    }

    private func topAnchor() -> (id: String, offset: CGFloat)? {
        let top = clip.bounds.minY + insets.top
        let index = table.row(at: NSPoint(x: 1, y: max(0, top)))
        guard index >= 0, index < rows.count else { return nil }
        return (rows[index].id, top - table.rect(ofRow: index).minY)
    }

    private func steadyAnchor(avoiding changed: IndexSet) -> (id: String, offset: CGFloat)? {
        let top = clip.bounds.minY + insets.top
        let middle = clip.bounds.midY
        let visible = table.rows(in: clip.bounds)
        var best: (index: Int, distance: CGFloat)?
        for index in visible.location..<(visible.location + visible.length) where index < rows.count && !changed.contains(index) {
            let distance = abs(table.rect(ofRow: index).midY - middle)
            if let current = best, current.distance <= distance {
                continue
            }
            best = (index, distance)
        }
        guard let index = best?.index else { return topAnchor() }
        return (rows[index].id, top - table.rect(ofRow: index).minY)
    }

    private func report() {
        guard attached, clip.bounds.height > 40 else { return }
        let distance = distanceToEnd
        let near = distance < 120
        if scroll.alphaValue > 0, let anchor = topAnchor() {
            model.mark = ChatScrollMark(id: anchor.id, offset: anchor.offset)
        }
        let following = following
        guard model.following != following || model.near != near else { return }
        let model = model
        Task { @MainActor in
            if model.following != following {
                model.following = following
            }
            if model.near != near {
                model.near = near
            }
        }
    }

    private func refreshCells() {
        table.enumerateAvailableRowViews { rowView, index in
            guard index < rows.count, let cell = rowView.view(atColumn: 0) as? NativeHostedCell else { return }
            cell.show(rows[index], generation: generation, host(rows[index]))
        }
    }

    private func measureAround() -> IndexSet {
        guard width > 0, !rows.isEmpty else { return IndexSet() }
        let visible = clip.bounds
        let range = table.rows(in: visible.insetBy(dx: 0, dy: -visible.height))
        var touched = IndexSet()
        let start = max(0, range.location)
        let end = min(rows.count, range.location + range.length)
        if start < end {
            for index in start..<end where measure(index) {
                touched.insert(index)
            }
        }
        if following {
            touched.formUnion(measureTail())
        }
        return touched
    }

    private func measureTail() -> IndexSet {
        guard width > 0, !rows.isEmpty else { return IndexSet() }
        var touched = IndexSet()
        var filled: CGFloat = 0
        var index = rows.count - 1
        while index >= 0, filled < clip.bounds.height * 1.5 {
            if measure(index) {
                touched.insert(index)
            }
            filled += height(index)
            index -= 1
        }
        return touched
    }

    @discardableResult
    private func measure(_ index: Int) -> Bool {
        let row = rows[index]
        guard measured[row.id] != row.state else { return false }
        if row.state.message.done, heights[row.id] != nil, index < table.numberOfRows, table.view(atColumn: 0, row: index, makeIfNecessary: false) != nil {
            measured[row.id] = row.state
            return false
        }
        let before = height(index)
        sizer.rootView = content(row)
        let fitted = sizer.sizeThatFits(in: CGSize(width: width, height: 100_000)).height
        let value = max(1, ceil(fitted))
        measured[row.id] = row.state
        heights[row.id] = value
#if DEBUG
        if index == rows.count - 1 {
            ScrollLog.note("native measure last \(row.id) \(before) -> \(value) width \(width)")
        }
#endif
        return abs(value - before) > 0.5
    }

    private func noteHeights(_ indexes: IndexSet) {
        guard !indexes.isEmpty else { return }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        table.noteHeightOfRows(withIndexesChanged: indexes)
        NSAnimationContext.endGrouping()
    }

    private func height(_ index: Int) -> CGFloat {
        let row = rows[index]
        return heights[row.id] ?? estimate(row)
    }

    private func estimate(_ row: NativeListRow) -> CGFloat {
        let message = row.state.message
        let text = message.isUser ? message.content : message.visibleContent
        let perLine = max(30, min(max(width, 320), 740) / 8.2)
        let breaks = CGFloat(text.reduce(0) { $1 == "\n" ? $0 + 1 : $0 })
        let lines = ceil(CGFloat(text.count) / perLine) + breaks * 0.5
        let media = CGFloat((message.isUser ? message.attachments : message.allAttachments).count) * 240
        return (message.isUser ? 72 : 80) + lines * 24 + media
    }

    private func content(_ row: NativeListRow) -> AnyView {
        AnyView(
            row.view
                .fixedSize(horizontal: false, vertical: true)
                .ignoresSafeArea()
                .environment(\.self, environment)
        )
    }

    private func host(_ row: NativeListRow) -> AnyView {
        let id = row.id
        return AnyView(
            row.view
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { [weak self] value in
                    Task { @MainActor in
                        self?.reported(id, value)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
                .environment(\.self, environment)
        )
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < rows.count else { return 1 }
        return height(row)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        let cell = tableView.makeView(withIdentifier: Self.cellID, owner: nil) as? NativeHostedCell ?? NativeHostedCell(identifier: Self.cellID)
        let item = rows[row]
        if !cell.shows(item, generation: generation) {
            cell.show(item, generation: generation, host(item))
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        false
    }
}

final class NativeChatTable: NSTableView {
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        true
    }
}

final class NativeHostedCell: NSTableCellView {
    private let controller = NSHostingController(rootView: AnyView(EmptyView()))
    private var shownID: String?
    private var shownState: NativeRowState?
    private var shownGeneration = -1

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        controller.sizingOptions = []
        controller.safeAreaRegions = []
        let view = controller.view
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func shows(_ row: NativeListRow, generation: Int) -> Bool {
        shownID == row.id && shownGeneration == generation && shownState == row.state
    }

    func show(_ row: NativeListRow, generation: Int, _ content: AnyView) {
        shownID = row.id
        shownState = row.state
        shownGeneration = generation
        controller.rootView = content
    }
}

final class NativeChatScrollView: NSScrollView {
    var onLayout: (() -> Void)?
    var onWindow: ((NSWindow?) -> Void)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        onWindow?(newWindow)
    }

    override func tile() {
        super.tile()
        onLayout?()
    }
}
#endif
