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
    static let mainWindow = "main"
    @State private var appStore = AppStore.shared
#if os(macOS)
    @State private var macAccess = MacAccess.shared
#endif

    init() {
        AppLanguage.start()
        UserDefaults.standard.register(defaults: ["vibrations": true])
        WatchLink.shared.activate()
#if DEBUG
        DemoMode.apply()
        HubHook.apply()
#if os(macOS)
        MacAccess.shared.applyE2E()
#endif
#endif
    }

    var body: some Scene {
        WindowGroup(id: Self.mainWindow) {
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
#if os(macOS)

        Window(Text("Access to this Mac"), id: MacAccessWindow.id) {
            MacAccessView(standalone: true)
                .appLanguage()
                .appTextScale()
                .frame(minWidth: 480, idealWidth: 560, minHeight: 480, idealHeight: 720)
        }
        .defaultSize(width: 560, height: 720)
        .windowResizability(.contentMinSize)

        WindowGroup(id: BrowserWindow.id, for: BrowserTarget.self) { $target in
            BrowserWindow(target: target)
                .appLanguage()
                .appTextScale()
        }
        .defaultSize(width: 1100, height: 780)
        .windowToolbarStyle(.unified(showsTitle: false))

        MenuBarExtra(isInserted: Binding(get: { macAccess.showsMenuBarItem }, set: { inserted in
            if !inserted && macAccess.showsMenuBarItem {
                macAccess.setMenuBar(false)
            }
        })) {
            MacMenuBarContent()
                .appLanguage()
        } label: {
            MacMenuBarLabel()
        }
        .menuBarExtraStyle(.menu)
#endif
    }
}
