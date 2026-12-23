#if os(iOS)
import SwiftUI
import UIKit

struct NativeMessageTable: UIViewControllerRepresentable {
    let rows: [NativeListRow]
    let savedMark: ChatScrollMark?
    let insets: EdgeInsets
    let model: NativeListModel

    func makeUIViewController(context: Context) -> NativeListCoordinator {
        let controller = NativeListCoordinator(model: model, mark: savedMark)
        model.coordinator = controller
        return controller
    }

    func updateUIViewController(_ controller: NativeListCoordinator, context: Context) {
        controller.update(rows: rows, environment: context.environment, insets: insets)
    }
}

private struct NativeListStyle: Equatable {
    let colorScheme: ColorScheme
    let contrast: ColorSchemeContrast
    let typeSize: DynamicTypeSize
    let textScale: CGFloat
    let displayScale: CGFloat
    let direction: LayoutDirection
    let locale: Locale
    let weight: LegibilityWeight?
    let reduceMotion: Bool
    let accessible: Bool
    let viewer: ObjectIdentifier?

    init(_ environment: EnvironmentValues) {
        colorScheme = environment.colorScheme
        contrast = environment.colorSchemeContrast
        typeSize = environment.dynamicTypeSize
        textScale = environment.textScale
        displayScale = environment.displayScale
        direction = environment.layoutDirection
        locale = environment.locale
        weight = environment.legibilityWeight
        reduceMotion = environment.accessibilityReduceMotion
        accessible = environment.accessibilityEnabled
        viewer = environment.fileViewer.map { ObjectIdentifier($0) }
    }
}

private struct NativeRowLayout: Layout {
    static let open: CGFloat = 100_000

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fitted = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        let width = proposal.width ?? fitted.width
        guard let height = proposal.height, height < Self.open else { return CGSize(width: width, height: fitted.height) }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

final class NativeListCoordinator: UIViewController, UIScrollViewDelegate {
    private final class Host {
        let controller: UIHostingController<AnyView>
        var state: NativeRowState

        init(_ content: AnyView, state: NativeRowState) {
            self.state = state
            controller = UIHostingController(rootView: content)
            controller.sizingOptions = []
            controller.safeAreaRegions = []
            controller.view.backgroundColor = .clear
        }
    }

    private struct Anchor {
        let id: String
        let offset: CGFloat
        var share: CGFloat?
    }

    private static let topPadding: CGFloat = 16

    private let scroll = NativeChatScrollView()
    private let model: NativeListModel
    private let mark: ChatScrollMark?
    private var environment = EnvironmentValues()
    private var style: NativeListStyle?
    private var rows: [NativeListRow] = []
    private var indexes: [String: Int] = [:]
    private var tops: [CGFloat] = []
    private var stale = true
    private var heights: [String: CGFloat] = [:]
    private var measured: [String: NativeRowState] = [:]
    private var pending: [String: CGFloat] = [:]
    private var hosts: [String: Host] = [:]
    private var insets = EdgeInsets()
    private var size = CGSize.zero
    private var settled: CGFloat = 0
    private var positioned = false
    private var opened = Date.distantPast
    private var following = true
    private var arranging = false
    private var keyboard: (at: Date, duration: Double, curve: UInt)?

    private var interacting: Bool {
        scroll.isTracking || scroll.isDragging || scroll.isDecelerating
    }

    private var contentHeight: CGFloat {
        tops.last ?? 0
    }

    private var end: CGFloat {
        max(-insets.top, contentHeight + insets.bottom - size.height)
    }

    private var distanceToEnd: CGFloat {
        contentHeight + insets.bottom - size.height - scroll.contentOffset.y
    }

    init(model: NativeListModel, mark: ChatScrollMark?) {
        self.model = model
        self.mark = mark
        super.init(nibName: nil, bundle: nil)
        scroll.delegate = self
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.automaticallyAdjustsScrollIndicatorInsets = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        if #available(iOS 26, *) {
            scroll.topEdgeEffect.isHidden = true
            scroll.bottomEdgeEffect.isHidden = true
        }
        scroll.onLayout = { [weak self] in
            self?.laidOut()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func loadView() {
        view = scroll
    }

    func update(rows new: [NativeListRow], environment: EnvironmentValues, insets edges: EdgeInsets) {
        let anchors = visibleAnchors()
        let old = rows
        let look = NativeListStyle(environment)
        let restyled = style != look
        self.environment = environment
        style = look
        indexes.removeAll(keepingCapacity: true)
        rows = new.filter { indexes.updateValue(0, forKey: $0.id) == nil }
        for (index, row) in rows.enumerated() {
            indexes[row.id] = index
        }
        stale = true
        if restyled {
            measured.removeAll()
        }
        for (id, host) in hosts {
            guard let index = indexes[id] else {
                unmount(id, host)
                continue
            }
            guard restyled || host.state != rows[index].state else { continue }
            show(rows[index], in: host)
        }
        let moved = edges.top != insets.top || edges.bottom != insets.bottom
        insets = edges
        guard positioned else {
            position()
            return
        }
        if rows.count > old.count, rows[old.count...].contains(where: { $0.state.message.isUser && $0.id.hasPrefix("local-") }) {
            follow()
        }
        if rows.count < old.count {
            follow()
        }
        let asked = rows.last?.state.message.prompts.count ?? 0
        if rows.count == old.count, asked > old.last?.state.message.prompts.count ?? 0, distanceToEnd < 120 {
            follow()
        }
        if moved, let keyboard, Date.now.timeIntervalSince(keyboard.at) < 0.3, keyboard.duration > 0 {
            UIView.animate(withDuration: keyboard.duration, delay: 0, options: [UIView.AnimationOptions(rawValue: keyboard.curve << 16), .beginFromCurrentState, .allowUserInteraction]) {
                self.arrange(anchors)
            }
        } else {
            arrange(anchors)
        }
        report()
    }

    func jump() {
        Haptics.shared.selection()
        follow()
        arrange([])
        report()
    }

    private func follow() {
        if !following {
            scroll.setContentOffset(scroll.contentOffset, animated: false)
        }
        following = true
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        following = false
        report()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        rest()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        rest()
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        guard positioned, let first = rows.first else { return false }
        let start = min(scroll.contentOffset.y + insets.top, size.height * 0.6)
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        following = false
        arrange([Anchor(id: first.id, offset: start - Self.topPadding)])
        guard scroll.contentOffset.y > -insets.top + 1 else {
            rest()
            return false
        }
        scroll.setContentOffset(CGPoint(x: 0, y: -insets.top), animated: true)
        return false
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        rest()
    }

    private func rest() {
        following = distanceToEnd < 4
#if DEBUG
        ScrollLog.note("native rest following \(following) distance \(distanceToEnd)")
#endif
        arrange(visibleAnchors())
        report()
    }

    @objc private func keyboardMoves(_ note: Notification) {
        let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
        let curve = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
        keyboard = (.now, duration, curve)
    }

    private func laidOut() {
        guard !arranging, scroll.bounds.width > 1, scroll.bounds.height > 1 else { return }
        let now = scroll.bounds.size
        if abs(now.width - size.width) > 0.5 || abs(now.height - size.height) > 0.5 {
            let turned = abs(now.width - size.width) > 0.5
            let anchors = visibleAnchors(shared: turned)
            if turned {
                measured.removeAll()
            }
            size = now
            guard positioned else {
                position()
                return
            }
            if turned {
                UIView.performWithoutAnimation {
                    arrange(anchors)
                    for host in hosts.values {
                        host.controller.view.layoutIfNeeded()
                    }
                }
            } else {
                arrange(anchors)
            }
            report()
            return
        }
        guard positioned else { return }
        if abs(scroll.contentOffset.y - settled) > 0.5 {
            following = !scroll.isTracking && distanceToEnd < 4
        }
        arrange(visibleAnchors())
        report()
    }

    private func position() {
        guard size.width > 1, size.height > 1, !rows.isEmpty else { return }
        positioned = true
        opened = .now
        if let mark, indexes[mark.id] != nil {
            following = false
            arrange([Anchor(id: mark.id, offset: mark.offset)])
            following = distanceToEnd < 4
        } else {
            following = true
            arrange([])
        }
#if DEBUG
        ScrollLog.note("native position mark \(mark.map { "\($0)" } ?? "none") offset \(scroll.contentOffset.y) content \(contentHeight) size \(size) insets \(insets.top)/\(insets.bottom)")
#endif
        report()
    }

    private func visibleAnchors(shared: Bool = false) -> [Anchor] {
        guard positioned, !following, !tops.isEmpty else { return [] }
        let top = scroll.contentOffset.y + insets.top
        let shown = span(from: top, to: scroll.contentOffset.y + size.height - insets.bottom).filter { $0 < rows.count }
        let known = shown.filter { measured[rows[$0].id] != nil }
        let rest = shown.filter { measured[rows[$0].id] == nil }
        return (known + rest).map { index in
            let offset = top - tops[index]
            let height = tops[index + 1] - tops[index]
            return Anchor(id: rows[index].id, offset: offset, share: shared && offset > 0 && height > 0 ? offset / height : nil)
        }
    }

    private func arrange(_ anchors: [Anchor], animated: Bool = false) {
        guard positioned, !arranging, !rows.isEmpty else { return }
        arranging = true
        defer { arranging = false }
        let anchor = following ? nil : anchors.first { indexes[$0.id] != nil }
        let present = Set(hosts.keys)
        var offset = scroll.contentOffset.y
        UIView.performWithoutAnimation {
            for _ in 0..<20 {
                restack()
                offset = place(for: anchor)
                guard mount(span(from: offset - size.height * 0.75, to: offset + size.height * 1.75)) else { break }
            }
            let content = CGSize(width: size.width, height: contentHeight)
            if scroll.contentSize != content {
                scroll.contentSize = content
            }
        }
        let edges = UIEdgeInsets(top: insets.top, left: 0, bottom: insets.bottom, right: 0)
        if scroll.contentInset != edges {
            scroll.contentInset = edges
            scroll.verticalScrollIndicatorInsets = edges
        }
        let kept = span(from: offset - size.height * 1.5, to: offset + size.height * 2.5)
        for (id, host) in hosts {
            guard let index = indexes[id], kept.contains(index) || host.state.unfinished else {
                unmount(id, host)
                continue
            }
            let frame = CGRect(x: 0, y: tops[index], width: size.width, height: tops[index + 1] - tops[index])
            guard host.controller.view.frame != frame else { continue }
            if animated, present.contains(id) {
                host.controller.view.frame = frame
            } else {
                UIView.performWithoutAnimation {
                    host.controller.view.frame = frame
                }
            }
        }
        if abs(scroll.contentOffset.y - offset) > 0.1 {
            scroll.contentOffset = CGPoint(x: 0, y: offset)
        }
        settled = scroll.contentOffset.y
    }

    private func place(for anchor: Anchor?) -> CGFloat {
        let current = scroll.contentOffset.y
        if following {
            return interacting && current > end ? current : end
        }
        guard let anchor, let index = indexes[anchor.id] else {
            return interacting ? current : min(max(current, -insets.top), end)
        }
        let offset = anchor.share.map { $0 * (tops[index + 1] - tops[index]) } ?? anchor.offset
        let target = tops[index] + offset - insets.top
        return interacting ? target : min(max(target, -insets.top), end)
    }

    private func restack() {
        guard stale else { return }
        stale = false
        tops.removeAll(keepingCapacity: true)
        tops.reserveCapacity(rows.count + 1)
        var y = Self.topPadding
        for row in rows {
            tops.append(y)
            if let known = heights[row.id] {
                y += known
            } else {
                let guess = row.estimate(width: size.width).rounded()
                heights[row.id] = guess
                y += guess
            }
        }
        tops.append(y)
    }

    private func span(from low: CGFloat, to high: CGFloat) -> Range<Int> {
        let count = tops.count - 1
        guard count > 0 else { return 0..<0 }
        var left = 0
        var right = count
        while left < right {
            let middle = (left + right) / 2
            if tops[middle + 1] <= low {
                left = middle + 1
            } else {
                right = middle
            }
        }
        var last = left
        while last < count, tops[last] < high {
            last += 1
        }
        return left..<last
    }

    private func mount(_ range: Range<Int>) -> Bool {
        var changed = false
        for index in range {
            let row = rows[index]
            if let host = hosts[row.id] {
                if host.state != row.state {
                    show(row, in: host)
                }
            } else {
                let host = Host(content(row), state: row.state)
                addChild(host.controller)
                host.controller.view.frame = CGRect(x: 0, y: tops[index], width: size.width, height: tops[index + 1] - tops[index])
                scroll.addSubview(host.controller.view)
                host.controller.didMove(toParent: self)
                hosts[row.id] = host
            }
            guard measured[row.id] != row.state, let host = hosts[row.id] else { continue }
            measured[row.id] = row.state
            let height = rounded(host.controller.sizeThatFits(in: CGSize(width: size.width, height: NativeRowLayout.open)).height)
            if abs(height - (heights[row.id] ?? 0)) > 0.25 {
                heights[row.id] = height
                stale = true
                changed = true
            }
        }
        return changed
    }

    private func show(_ row: NativeListRow, in host: Host) {
        host.state = row.state
        host.controller.rootView = content(row)
    }

    private func unmount(_ id: String, _ host: Host) {
        host.controller.willMove(toParent: nil)
        host.controller.view.removeFromSuperview()
        host.controller.removeFromParent()
        hosts[id] = nil
    }

    private func rounded(_ value: CGFloat) -> CGFloat {
        let scale = max(1, scroll.traitCollection.displayScale)
        return max(1, (value * scale).rounded(.up) / scale)
    }

    private func reported(_ id: String, _ value: CGFloat) {
        let height = rounded(value)
        guard measured[id] != nil, let known = heights[id], abs(known - height) > 0.5 else {
            pending[id] = nil
            return
        }
        let first = pending.isEmpty
        pending[id] = height
        guard first else { return }
        DispatchQueue.main.async { [weak self] in
            self?.flush()
        }
    }

    private func flush() {
        let values = pending.filter { hosts[$0.key] != nil && measured[$0.key] != nil }
        pending.removeAll()
        guard !values.isEmpty else { return }
        let anchors = visibleAnchors()
        var largest: CGFloat = 0
        for (id, height) in values {
#if DEBUG
            ScrollLog.note("native reported \(id) \(heights[id] ?? -1) -> \(height)")
#endif
            largest = max(largest, abs(height - (heights[id] ?? 0)))
            heights[id] = height
        }
        stale = true
        if largest > 30, !interacting, Date.now.timeIntervalSince(opened) > 1 {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.arrange(anchors, animated: true)
            }
        } else {
            arrange(anchors)
        }
        report()
    }

    private func report() {
        guard positioned, !tops.isEmpty else { return }
        let top = scroll.contentOffset.y + insets.top
        if let index = span(from: top, to: top + size.height).first, index < rows.count {
            model.mark = ChatScrollMark(id: rows[index].id, offset: top - tops[index])
        }
        let following = following
        let near = distanceToEnd < 120
        guard model.following != following || model.near != near else { return }
        DispatchQueue.main.async { [model] in
            if model.following != following {
                model.following = following
            }
            if model.near != near {
                model.near = near
            }
        }
    }

    private func content(_ row: NativeListRow) -> AnyView {
        let id = row.id
        return AnyView(
            NativeRowLayout {
                row.view
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { [weak self] value in
                        self?.reported(id, value)
                    }
            }
            .environment(\.self, environment)
        )
    }
}

final class NativeChatScrollView: UIScrollView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}
#endif
