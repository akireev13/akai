import SwiftUI

struct HomeView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        @Bindable var bindable = store
        NavigationStack(path: $bindable.path) {
            List {
                HomeHeader()
                    .listRowBackground(Color.clear)
                Section {
                    recent
                } header: {
                    Text("Recent")
                }
            }
            .navigationDestination(for: ChatRoute.self) { route in
                ChatView(chat: store.chat(for: route))
            }
            .containerBackground(AkaiPalette.homeBackground, for: .navigation)
            .task {
                await store.refresh()
            }
        }
    }

    @ViewBuilder
    private var recent: some View {
        if store.sessions.isEmpty {
            if store.isLoadingSessions {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            } else if let error = store.sessionsError {
                VStack(alignment: .leading, spacing: 6) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        Task {
                            await store.refresh()
                        }
                    } label: {
                        Label("Try Again", systemImage: "arrow.clockwise")
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                Text("No chats yet")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        } else {
            ForEach(store.sessions) { session in
                NavigationLink(value: ChatRoute(key: session.id)) {
                    SessionRow(session: session)
                }
            }
        }
    }
}

struct HomeHeader: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        VStack(spacing: 6) {
            Text(verbatim: "AK.AI")
                .font(.system(.title, design: .default, weight: .thin))
                .akaiGradient()
            TextFieldLink(prompt: Text("Ask AK.AI"), label: {
                AskButtonLabel()
            }, onSubmit: { text in
                store.startNewChat(text)
            })
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Ask"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

struct AskButtonLabel: View {
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(AkaiPalette.diagonal)
                Circle()
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                Image(systemName: "mic.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 66, height: 66)
            .shadow(color: AkaiPalette.violet.opacity(0.55), radius: 10)
            Text("Ask")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

struct SessionRow: View {
    let session: HubSession

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(session.watchTitle)
                .font(.body)
                .lineLimit(2)
            HStack(spacing: 5) {
                if session.unread {
                    Circle()
                        .fill(AkaiPalette.diagonal)
                        .frame(width: 7, height: 7)
                }
                if session.updatedAt > Date.distantPast {
                    Text(session.updatedAt, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
