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
        UserDefaults.standard.register(defaults: ["vibrations": true])
        WatchLink.shared.activate()
#if DEBUG
        DemoMode.apply()
#endif
    }

    var body: some Scene {
        WindowGroup {
            ApplicationEntry()
                .appTextScale()
#if os(macOS)
                .onAppear {
                    NSWindow.allowsAutomaticWindowTabbing = false
                }
#endif
        }
#if os(macOS)
        .commands {
            Menus()
        }
#endif
    }
}
