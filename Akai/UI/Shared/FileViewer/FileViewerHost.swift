import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
@Observable
final class FileViewerPresenter {
    private(set) var file: ChatAttachment?

    func open(_ attachment: ChatAttachment) {
        guard attachment.isAvailable else { return }
#if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.92)) {
            file = attachment
        }
#else
        withAnimation(.easeOut(duration: 0.22)) {
            file = attachment
        }
#endif
    }

    func close() {
#if os(iOS)
        withAnimation(.easeOut(duration: 0.25)) {
            file = nil
        }
#else
        withAnimation(.easeOut(duration: 0.2)) {
            file = nil
        }
#endif
    }

    func reset() {
        file = nil
    }
}

private struct FileViewerKey: EnvironmentKey {
    static let defaultValue: FileViewerPresenter? = nil
}

extension EnvironmentValues {
    var fileViewer: FileViewerPresenter? {
        get { self[FileViewerKey.self] }
        set { self[FileViewerKey.self] = newValue }
    }
}

enum FileViewerLayout {
    static let minPanel: CGFloat = 320
    static let minChat: CGFloat = 360
    static let defaultPanel: Double = 440
    static let dismissDistance: CGFloat = 120
    static let dismissVelocity: CGFloat = 900
}

extension View {
    func fileViewerHost(resetOn key: String?) -> some View {
        modifier(FileViewerHost(resetKey: key))
    }
}

struct FileViewerHost: ViewModifier {
    var resetKey: String?
    @State private var presenter = FileViewerPresenter()
#if os(macOS)
    @AppStorage("fileViewerWidth") private var storedWidth: Double = FileViewerLayout.defaultPanel
    @State private var liveWidth: CGFloat?
    @State private var dragStart: CGFloat?
    @State private var totalWidth: CGFloat = 0
#endif

    func body(content: Content) -> some View {
        host(content.environment(\.fileViewer, presenter))
            .onChange(of: resetKey) { _, _ in
                presenter.reset()
            }
    }

#if os(macOS)
    private var upperWidth: CGFloat {
        max(FileViewerLayout.minPanel, totalWidth - FileViewerLayout.minChat - 1)
    }

    private func clamped(_ width: CGFloat) -> CGFloat {
        min(max(width, FileViewerLayout.minPanel), upperWidth)
    }

    private var panelWidth: CGFloat {
        clamped(liveWidth ?? CGFloat(storedWidth))
    }

    private func host(_ chat: some View) -> some View {
        HStack(spacing: 0) {
            chat
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let file = presenter.file {
                FileViewerDivider()
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStart ?? panelWidth
                                dragStart = start
                                liveWidth = clamped(start - value.translation.width)
                            }
                            .onEnded { _ in
                                if let liveWidth {
                                    storedWidth = Double(liveWidth)
                                }
                                liveWidth = nil
                                dragStart = nil
                            }
                    )
                    .zIndex(1)

                FileViewerView(file: file, onClose: presenter.close)
                    .id(file.id)
                    .frame(width: panelWidth)
                    .frame(maxHeight: .infinity)
                    .sidePanel()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            totalWidth = width
        }
    }
#else
    private func host(_ chat: some View) -> some View {
        chat.overlay {
            if let file = presenter.file {
                FileViewerDrawer(file: file, onClose: presenter.close)
                    .id(file.id)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
    }
#endif
}

#if os(macOS)
struct FileViewerDivider: View {
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(Palette.background)
            .frame(width: 1)
            .frame(maxHeight: .infinity)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        guard inside != hovering else { return }
                        hovering = inside
                        if inside {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
            }
            .onDisappear {
                if hovering {
                    NSCursor.pop()
                    hovering = false
                }
            }
            .accessibilityHidden(true)
    }
}
#endif

#if os(iOS)
struct FileViewerDrawer: View {
    let file: ChatAttachment
    var onClose: () -> Void
    @State private var offset: CGFloat = 0

    private var progress: CGFloat {
        min(1, max(0, offset) / 400)
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(0.3 * (1 - progress))
                .ignoresSafeArea()
                .allowsHitTesting(false)

            FileViewerView(
                file: file,
                onClose: onClose,
                onHeaderDrag: { translation in
                    offset = translation > 0 ? translation : translation / 6
                },
                onHeaderDragEnd: { translation, velocity in
                    if translation > FileViewerLayout.dismissDistance || velocity > FileViewerLayout.dismissVelocity {
                        onClose()
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                            offset = 0
                        }
                    }
                }
            )
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
                    .fill(Palette.sidebar)
                    .ignoresSafeArea()
            }
            .offset(y: offset)
        }
        .ignoresSafeArea(.keyboard)
    }
}
#endif
