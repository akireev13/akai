import SwiftUI

struct RootView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.credentials == nil {
                SignedOutView()
            } else {
                HomeView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.becameActive()
            }
        }
    }
}

struct SignedOutView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    AkaiMark(size: 44)
                        .padding(.top, 4)
                    Text("Open AK.AI on your iPhone to connect the watch")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        store.connect()
                    } label: {
                        if store.isRequestingKey {
                            ProgressView()
                        } else {
                            Label("Retry", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isRequestingKey)
                }
                .frame(maxWidth: .infinity)
            }
            .containerBackground(AkaiPalette.homeBackground, for: .navigation)
        }
    }
}
