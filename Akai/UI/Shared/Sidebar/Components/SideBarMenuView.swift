//
//  SideBarMenuView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

enum SidebarMotion {
    static let stiffness: CGFloat = 600
    static let flickVelocity: CGFloat = 400

    static var spring: Animation {
        spring(velocity: 0)
    }

    static func spring(velocity: CGFloat) -> Animation {
        .interpolatingSpring(mass: 1, stiffness: stiffness, damping: 2 * stiffness.squareRoot(), initialVelocity: velocity)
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

struct SideBarStack<SidebarContent: View, Content: View>: View {
    let sidebarContent: SidebarContent
    let mainContent: Content
    let fraction: CGFloat
    @Binding var showSidebar: Bool
    @State private var drag: CGFloat = 0

    init(fraction: CGFloat = 0.84, showSidebar: Binding<Bool>, @ViewBuilder sidebar: () -> SidebarContent, @ViewBuilder content: () -> Content) {
        self.mainContent = content()
        self.sidebarContent = sidebar()
        self.fraction = fraction
        self._showSidebar = showSidebar
    }

    var body: some View {
        GeometryReader { proxy in
            let width = (proxy.size.width * fraction).rounded()

            SideBarLayout(
                position: position(width: width),
                width: width,
                sidebar: sidebarContent,
                main: mainContent,
                onDimTap: close
            )
            .sidebarDrag(
                isOpen: showSidebar,
                onChanged: { translation in
                    drag = translation
                },
                onEnded: { translation, velocity in
                    settle(translation: translation, velocity: velocity, width: width)
                }
            )
        }
        .onChange(of: showSidebar) {
            Haptics.shared.lightTap()
        }
    }

    private func position(width: CGFloat) -> CGFloat {
        min(max((showSidebar ? width : 0) + drag, 0), width)
    }

    private func settle(translation: CGFloat, velocity: CGFloat, width: CGFloat) {
        let current = min(max((showSidebar ? width : 0) + translation, 0), width)
        let open = SidebarMotion.settlesOpen(at: current, width: width, velocity: velocity)
        let target = open ? width : 0
        withAnimation(SidebarMotion.spring(velocity: SidebarMotion.relativeVelocity(velocity, from: current, to: target))) {
            showSidebar = open
            drag = 0
        }
    }

    private func close() {
        withAnimation(SidebarMotion.spring) {
            showSidebar = false
            drag = 0
        }
    }
}

private struct SideBarLayout<SidebarContent: View, Content: View>: View, Animatable {
    var position: CGFloat
    let width: CGFloat
    let sidebar: SidebarContent
    let main: Content
    let onDimTap: () -> Void

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let offset = min(max(position, 0), width)
        let progress = width > 0 ? offset / width : 0
        let radius = 36 * progress

        ZStack(alignment: .leading) {
            sidebar
                .frame(width: width)
                .offset(x: offset - width)

            main
                .overlay {
                    if progress > 0 {
                        Palette.dynamic(0xD6D6D6, 0x262626)
                            .opacity(0.5 * progress)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture(perform: onDimTap)
                    }
                }
                .mask {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .ignoresSafeArea()
                }
                .overlay {
                    if progress > 0 {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(Palette.text.opacity(0.12 * progress), lineWidth: 1)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                }
                .offset(x: offset)
        }
    }
}

private extension View {
    @ViewBuilder
    func sidebarDrag(isOpen: Bool, onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void) -> some View {
#if os(iOS)
        if #available(iOS 18, *) {
            gesture(SidebarPan(isOpen: isOpen, onChanged: onChanged, onEnded: onEnded))
        } else {
            modifier(SidebarDragFallback(isOpen: isOpen, onChanged: onChanged, onEnded: onEnded))
        }
#else
        self
#endif
    }
}

#if os(iOS)
@available(iOS 18, *)
private struct SidebarPan: UIGestureRecognizerRepresentable {
    var isOpen: Bool
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidebarPanDelegate {
        SidebarPanDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.isOpen = isOpen
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let delegate = context.coordinator
        let translation = recognizer.translation(in: nil).x
        switch recognizer.state {
        case .began:
            delegate.origin = translation
            delegate.cancelScrolling(of: recognizer)
            onChanged(0)
        case .changed:
            onChanged(translation - delegate.origin)
        case .ended:
            onEnded(translation - delegate.origin, recognizer.velocity(in: nil).x)
        case .cancelled, .failed:
            onEnded(translation - delegate.origin, 0)
        default:
            break
        }
    }
}

private final class SidebarPanDelegate: NSObject, UIGestureRecognizerDelegate {
    var isOpen = false
    var origin: CGFloat = 0

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
        var movement = pan.translation(in: nil)
        if movement == .zero {
            movement = pan.velocity(in: nil)
        }
        guard abs(movement.x) > abs(movement.y) * 1.2 else { return false }
        guard isOpen ? movement.x < 0 : movement.x > 0 else { return false }

        let start = CGPoint(x: pan.location(in: nil).x - movement.x, y: pan.location(in: nil).y - movement.y)
        var view = window.hitTest(start, with: nil)
        while let current = view, current !== window {
            if current is UITextView || current is UITextField {
                return false
            }
            if let scroll = current as? UIScrollView, scroll.canScrollHorizontally(followingFinger: movement.x) {
                return false
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer
    }

    func cancelScrolling(of pan: UIPanGestureRecognizer) {
        guard let window = pan.view?.window else { return }
        var view = window.hitTest(pan.location(in: nil), with: nil)
        while let current = view, current !== window {
            if let scroll = current as? UIScrollView {
                let scrollPan = scroll.panGestureRecognizer
                if scrollPan.state == .began || scrollPan.state == .changed {
                    scrollPan.isEnabled = false
                    scrollPan.isEnabled = true
                }
            }
            view = current.superview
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

private struct SidebarDragFallback: ViewModifier {
    let isOpen: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void

    private enum Phase {
        case idle, tracking, ignored
    }

    @State private var phase = Phase.idle
    @State private var origin: CGFloat = 0
    @State private var last: CGFloat = 0
    @GestureState private var active = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($active) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        let movement = value.translation
                        if phase == .idle {
                            let horizontal = abs(movement.width) > abs(movement.height) * 1.2
                            let toward = isOpen ? movement.width < 0 : movement.width > 0
                            phase = horizontal && toward ? .tracking : .ignored
                            origin = movement.width
                        }
                        if phase == .tracking {
                            last = movement.width - origin
                            onChanged(last)
                        }
                    }
                    .onEnded { value in
                        if phase == .tracking {
                            onEnded(value.translation.width - origin, value.velocity.width)
                        }
                        phase = .idle
                    }
            )
            .onChange(of: active) { _, isActive in
                guard !isActive, phase != .idle else { return }
                if phase == .tracking {
                    onEnded(last, 0)
                }
                phase = .idle
            }
    }
}
#endif
