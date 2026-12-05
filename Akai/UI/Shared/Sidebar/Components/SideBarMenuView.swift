//
//  SideBarMenuView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

#if os(iOS)
import SwiftUI
import UIKit

enum SidebarMotion {
    static let stiffness: CGFloat = 600
    static let damping: CGFloat = 44
    static let flickVelocity: CGFloat = 300

#if DEBUG
    static let slowMotion = max(1, CGFloat(UserDefaults.standard.double(forKey: "AkaiSlowMotion")))
#else
    static let slowMotion: CGFloat = 1
#endif

    static func spring(velocity: CGFloat) -> UISpringTimingParameters {
        UISpringTimingParameters(
            mass: 1,
            stiffness: stiffness / (slowMotion * slowMotion),
            damping: damping / slowMotion,
            initialVelocity: CGVector(dx: velocity / slowMotion, dy: 0)
        )
    }

    static func settlesOpen(at position: CGFloat, width: CGFloat, velocity: CGFloat) -> Bool {
        if abs(velocity) >= flickVelocity {
            return velocity > 0
        }
        return position > width / 2
    }

    static func relativeVelocity(_ velocity: CGFloat, from position: CGFloat, to target: CGFloat) -> CGFloat {
        let distance = target - position
        guard abs(distance) >= 1 else { return 0 }
        return min(velocity / distance, stiffness.squareRoot())
    }
}

struct SideBarStack<SidebarContent: View, Content: View>: UIViewControllerRepresentable {
    let sidebarContent: SidebarContent
    let mainContent: Content
    let fraction: CGFloat
    @Binding var showSidebar: Bool

    init(fraction: CGFloat = 0.84, showSidebar: Binding<Bool>, @ViewBuilder sidebar: () -> SidebarContent, @ViewBuilder content: () -> Content) {
        self.mainContent = content()
        self.sidebarContent = sidebar()
        self.fraction = fraction
        self._showSidebar = showSidebar
    }

    func makeUIViewController(context: Context) -> SideBarController {
        let controller = SideBarController(
            fraction: fraction,
            sidebar: pane(sidebarContent, context.environment),
            main: pane(mainContent, context.environment),
            open: showSidebar
        )
        controller.onSettle = { open in
            showSidebar = open
        }
        return controller
    }

    func updateUIViewController(_ controller: SideBarController, context: Context) {
        controller.sidebarHost.rootView = pane(sidebarContent, context.environment)
        controller.mainHost.rootView = pane(mainContent, context.environment)
        controller.onSettle = { open in
            showSidebar = open
        }
        controller.show(showSidebar)
    }

    private func pane(_ content: some View, _ environment: EnvironmentValues) -> AnyView {
        AnyView(
            content
                .environment(\.textScale, environment.textScale)
                .environment(\.windowWidth, environment.windowWidth)
                .environment(\.locale, environment.locale)
                .font(environment.font)
        )
    }
}

final class SideBarController: UIViewController, UIGestureRecognizerDelegate {
    let sidebarHost: UIHostingController<AnyView>
    let mainHost: UIHostingController<AnyView>
    var onSettle: (Bool) -> Void = { _ in }

    private let fraction: CGFloat
    private let chat = UIView()
    private let dim = UIView()
    private let edge = UIView()
    private var isOpen: Bool
    private var position: CGFloat = 0
    private var animator: UIViewPropertyAnimator?
    private var dragging = false
    private var dragStart: CGFloat = 0
    private var dragOrigin: CGFloat = 0

    init(fraction: CGFloat, sidebar: AnyView, main: AnyView, open: Bool) {
        self.fraction = fraction
        self.isOpen = open
        sidebarHost = UIHostingController(rootView: sidebar)
        mainHost = UIHostingController(rootView: main)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    private var width: CGFloat {
        (view.bounds.width * fraction).rounded()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Palette.sidebar)

        addChild(sidebarHost)
        view.addSubview(sidebarHost.view)
        sidebarHost.didMove(toParent: self)

        chat.clipsToBounds = true
        chat.layer.cornerCurve = .continuous
        view.addSubview(chat)

        addChild(mainHost)
        mainHost.view.frame = chat.bounds
        mainHost.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        chat.addSubview(mainHost.view)
        mainHost.didMove(toParent: self)

        dim.backgroundColor = UIColor(Palette.dynamic(0xD6D6D6, 0x262626))
        dim.frame = chat.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.isUserInteractionEnabled = isOpen
        dim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dimTapped)))
        chat.addSubview(dim)

        edge.frame = chat.bounds
        edge.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        edge.isUserInteractionEnabled = false
        edge.layer.borderWidth = 1
        edge.layer.cornerCurve = .continuous
        chat.addSubview(edge)
        updateEdgeColor()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: SideBarController, _: UITraitCollection) in
            controller.updateEdgeColor()
        }

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        let width = width
        sidebarHost.view.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        sidebarHost.view.center = CGPoint(x: width / 2, y: bounds.midY)
        chat.bounds = CGRect(origin: .zero, size: bounds.size)
        chat.center = CGPoint(x: bounds.midX, y: bounds.midY)
        guard animator == nil, !dragging else { return }
        position = isOpen ? width : 0
        apply(position)
        sidebarHost.view.isHidden = !isOpen
    }

    func show(_ open: Bool) {
        guard open != isOpen, !dragging else { return }
        settle(open: open, velocity: 0, notify: false)
    }

    private func updateEdgeColor() {
        edge.layer.borderColor = UIColor(Palette.text).withAlphaComponent(0.12).resolvedColor(with: traitCollection).cgColor
    }

    private func apply(_ position: CGFloat) {
        let width = width
        let progress = width > 0 ? min(max(position / width, 0), 1) : 0
        let radius = 36 * progress
        chat.transform = CGAffineTransform(translationX: position, y: 0)
        chat.layer.cornerRadius = radius
        edge.layer.cornerRadius = radius
        dim.alpha = 0.5 * progress
        edge.alpha = progress
    }

    private func stopAnimation() {
        guard let animator else { return }
        let current = chat.layer.presentation()?.affineTransform().tx ?? position
        animator.stopAnimation(true)
        self.animator = nil
        position = current
        apply(current)
    }

    private func settle(open: Bool, velocity: CGFloat, notify: Bool) {
        stopAnimation()
        let changed = open != isOpen
        isOpen = open
        dim.isUserInteractionEnabled = open
        if changed {
            if open {
                view.window?.endEditing(true)
            }
            Haptics.shared.lightTap()
            if notify {
                onSettle(open)
            }
        }
        let width = width
        guard width > 0 else { return }
        let target = open ? width : 0
        sidebarHost.view.isHidden = false
        guard abs(target - position) >= 0.5 else {
            position = target
            apply(target)
            sidebarHost.view.isHidden = !open
            return
        }
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: SidebarMotion.spring(velocity: SidebarMotion.relativeVelocity(velocity, from: position, to: target)))
        animator.addAnimations { [weak self] in
            self?.apply(target)
        }
        animator.addCompletion { [weak self, weak animator] _ in
            guard let self, let animator, self.animator === animator else { return }
            self.animator = nil
            self.sidebarHost.view.isHidden = !self.isOpen
        }
        self.animator = animator
        position = target
        animator.startAnimation()
    }

    @objc private func dimTapped() {
        settle(open: false, velocity: 0, notify: true)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let translation = pan.translation(in: view).x
        switch pan.state {
        case .began:
            stopAnimation()
            dragging = true
            dragStart = position
            dragOrigin = translation
            sidebarHost.view.isHidden = false
            if !isOpen {
                view.window?.endEditing(true)
            }
            cancelScrolling(at: pan.location(in: view))
        case .changed:
            position = min(max(dragStart + translation - dragOrigin, 0), width)
            apply(position)
        case .ended, .cancelled, .failed:
            guard dragging else { return }
            dragging = false
            let velocity = pan.state == .ended ? pan.velocity(in: view).x : 0
            settle(open: SidebarMotion.settlesOpen(at: position, width: width, velocity: velocity), velocity: velocity, notify: true)
        default:
            break
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        var movement = pan.translation(in: view)
        if movement == .zero {
            movement = pan.velocity(in: view)
        }
        guard abs(movement.x) > abs(movement.y) * 1.2 else { return false }
        guard isOpen ? movement.x < 0 : movement.x > 0 else { return false }

        let location = pan.location(in: view)
        var hit = view.hitTest(CGPoint(x: location.x - movement.x, y: location.y - movement.y), with: nil)
        while let current = hit, current !== view {
            if current is UITextView || current is UITextField {
                return false
            }
            if let scroll = current as? UIScrollView, scroll.canScrollHorizontally(followingFinger: movement.x) {
                return false
            }
            hit = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer is UIPanGestureRecognizer, let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    private func cancelScrolling(at location: CGPoint) {
        var hit = view.hitTest(location, with: nil)
        while let current = hit, current !== view {
            if let scroll = current as? UIScrollView {
                let scrollPan = scroll.panGestureRecognizer
                if scrollPan.state == .began || scrollPan.state == .changed {
                    scrollPan.isEnabled = false
                    scrollPan.isEnabled = true
                }
            }
            hit = current.superview
        }
    }
}

private extension UIScrollView {
    func canScrollHorizontally(followingFinger dx: CGFloat) -> Bool {
        let inset = adjustedContentInset
        let minX = -inset.left
        let maxX = contentSize.width + inset.right - bounds.width
        guard maxX > minX + 1 else { return false }
        return dx > 0 ? contentOffset.x > minX + 0.5 : contentOffset.x < maxX - 0.5
    }
}
#endif
