import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct FileViewerAction {
    let open: @MainActor (ChatAttachment) -> Void

    @MainActor
    func callAsFunction(_ file: ChatAttachment) {
        open(file)
    }
}

private struct FileViewerKey: EnvironmentKey {
    static let defaultValue: FileViewerAction? = nil
}

extension EnvironmentValues {
    var fileViewer: FileViewerAction? {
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
    @State private var file: ChatAttachment?
#if os(macOS)
    @AppStorage("fileViewerWidth") private var storedWidth: Double = FileViewerLayout.defaultPanel
    @State private var liveWidth: CGFloat?
    @State private var dragStart: CGFloat?
    @State private var totalWidth: CGFloat = 0
#else
    @State private var dragOffset: CGFloat = 0
#endif

    func body(content: Content) -> some View {
        host(content.environment(\.fileViewer, FileViewerAction(open: show)))
            .onChange(of: resetKey) { _, _ in
                file = nil
            }
    }

    private func show(_ attachment: ChatAttachment) {
        guard attachment.isAvailable else { return }
#if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        dragOffset = 0
        withAnimation(.spring(response: 0.38, dampingFraction: 0.92)) {
            file = attachment
        }
#else
        withAnimation(.easeOut(duration: 0.22)) {
            file = attachment
        }
#endif
    }

    private func close() {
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

            if let file {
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

                FileViewerView(file: file, onClose: close)
                    .id(file.id)
                    .frame(width: panelWidth)
                    .frame(maxHeight: .infinity)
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
            if let file {
                FileViewerDrawer(file: file, offset: $dragOffset, onClose: close)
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
            .fill(Palette.border)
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
    @Binding var offset: CGFloat
    var onClose: () -> Void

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
                    .fill(Palette.background)
                    .ignoresSafeArea()
            }
            .offset(y: offset)
        }
        .ignoresSafeArea(.keyboard)
    }
}
#endif
