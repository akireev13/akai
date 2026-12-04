//
//  AppStore.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 11/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import SwiftUI

enum AppState {
    case chat
    case voice
}

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var isReachable: Bool = true
    var appState: AppState = .chat
    private var timer: Timer?
    private let interval: TimeInterval = 20

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in
                AppStore.shared.checkNow()
            }
        }
    }

    func checkNow() {
        guard let client = AccountStore.shared.client else {
            isReachable = true
            return
        }
        Task {
            let status = await client.health()
            if status != isReachable {
                withAnimation {
                    isReachable = status
                }
            }
        }
    }
}
