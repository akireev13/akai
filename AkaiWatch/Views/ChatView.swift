import SwiftUI

struct ChatView: View {
    let chat: WatchChat

    private static let bottomID = "chat-bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if chat.messages.isEmpty {
                        if chat.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else if let error = chat.loadError {
                            Label(error, systemImage: "wifi.exclamationmark")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(chat.messages) { message in
                        MessageRow(message: message, showsListen: message.id == listenID)
                            .id(message.id)
                    }
                    if chat.phase != .idle {
                        ThinkingRow(reconnecting: chat.phase == .reconnecting)
                            .transition(.opacity)
                    }
                    ForEach(chat.prompts) { prompt in
                        PromptCard(prompt: prompt) { value in
                            chat.answer(prompt, with: value)
                        }
                        .id(prompt.id)
                    }
                    if chat.phase == .idle {
                        footer
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomID)
                }
                .animation(.easeInOut(duration: 0.25), value: chat.phase)
                .animation(.easeInOut(duration: 0.25), value: chat.prompts)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.messages.last?.id) { _, _ in
                scroll(proxy, animated: true)
            }
            .onChange(of: chat.phase) { _, _ in
                scroll(proxy, animated: true)
            }
            .onChange(of: chat.prompts.count) { _, _ in
                withAnimation(.easeOut(duration: 0.3)) {
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            }
            .onAppear {
                Task { @MainActor in
                    scroll(proxy, animated: false)
                }
            }
        }
        .navigationTitle(chat.title)
        .containerBackground(AkaiPalette.chatBackground, for: .navigation)
        .task {
            await chat.load()
        }
    }

    private var listenID: String? {
        guard chat.phase == .idle, let last = chat.messages.last, last.role == .assistant, !last.failed else { return nil }
        return last.id
    }

    @ViewBuilder
    private var footer: some View {
        if chat.retryInput != nil {
            Button {
                chat.retry()
            } label: {
                Label("Try Again", systemImage: "arrow.clockwise")
            }
        }
        TextFieldLink(prompt: Text("Reply"), label: {
            ReplyButtonLabel()
        }, onSubmit: { text in
            chat.send(text)
        })
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        let target: String
        let anchor: UnitPoint
        if chat.phase == .idle, let last = chat.messages.last, last.role == .assistant {
            target = last.id
            anchor = .top
        } else {
            target = Self.bottomID
            anchor = .bottom
        }
        if animated {
            withAnimation(.easeOut(duration: 0.3)) {
                proxy.scrollTo(target, anchor: anchor)
            }
        } else {
            proxy.scrollTo(target, anchor: anchor)
        }
    }
}

struct ReplyButtonLabel: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "mic.fill")
            Text("Reply")
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Capsule().fill(AkaiPalette.diagonal))
        .contentShape(Capsule())
    }
}
