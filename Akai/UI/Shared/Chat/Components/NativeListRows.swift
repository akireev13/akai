#if os(macOS) || os(iOS)
import SwiftUI

struct NativeRowState: Equatable {
    let message: ChatMessage
    let queued: Bool
    let joining: Bool
    let canRegenerate: Bool
    let editing: Bool
    let locked: Bool
    let width: CGFloat

    var unfinished: Bool {
        !message.done || !message.openPrompts.isEmpty
    }
}

struct NativeListRow {
    let id: String
    let state: NativeRowState
    let view: AnyView

    func estimate(width: CGFloat) -> CGFloat {
        let message = state.message
        let text = message.isUser ? message.content : message.visibleContent
        let perLine = max(30, min(max(width, 320), 740) / 8.2)
        let breaks = CGFloat(text.reduce(0) { $1 == "\n" ? $0 + 1 : $0 })
        let lines = ceil(CGFloat(text.count) / perLine) + breaks * 0.5
        let media = CGFloat((message.isUser ? message.attachments : message.allAttachments).count) * 240
        return (message.isUser ? 72 : 80) + lines * 24 + media
    }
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
#if os(macOS)
    @State private var insets = EdgeInsets()
#endif

    private var showsJump: Bool {
        !model.following && !model.near
    }

    private var list: some View {
#if os(macOS)
        ZStack {
            NativeMessageTable(rows: rows, savedMark: savedMark, insets: insets, model: model)
                .ignoresSafeArea(edges: .vertical)
                .onGeometryChange(for: EdgeInsets.self) { proxy in
                    proxy.safeAreaInsets
                } action: { value in
                    insets = value
                }
        }
#else
        GeometryReader { proxy in
            NativeMessageTable(rows: rows, savedMark: savedMark, insets: proxy.safeAreaInsets, model: model)
                .ignoresSafeArea(edges: .vertical)
        }
#endif
    }

    var body: some View {
        list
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
#endif
