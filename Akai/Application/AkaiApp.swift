//
//  EnchantedApp.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

@main
struct AkaiApp: App {
    @State private var appStore = AppStore.shared

    init() {
        AppLanguage.start()
        UserDefaults.standard.register(defaults: ["vibrations": true])
        WatchLink.shared.activate()
#if DEBUG
        DemoMode.apply()
#endif
    }

    var body: some Scene {
        WindowGroup {
            ApplicationEntry()
                .appLanguage()
                .appTextScale()
                .tracksWindowWidth()
#if os(macOS)
                .frame(minWidth: 700, maxWidth: .infinity, minHeight: 440, maxHeight: .infinity)
                .onAppear {
                    NSWindow.allowsAutomaticWindowTabbing = false
                }
#endif
        }
#if os(macOS)
        .defaultSize(width: 1100, height: 760)
        .commands {
            Menus()
        }
#endif
    }
}
