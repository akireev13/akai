import SwiftUI

@main
struct AkaiWatchApp: App {
    init() {
        WatchSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(WatchStore.shared)
                .tint(AkaiPalette.violet)
        }
    }
}
