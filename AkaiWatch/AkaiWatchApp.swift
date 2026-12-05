import SwiftUI

@main
struct AkaiWatchApp: App {
    init() {
        AppLanguage.start()
        WatchSession.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .appLanguage()
                .environment(WatchStore.shared)
                .tint(AkaiPalette.violet)
        }
    }
}
