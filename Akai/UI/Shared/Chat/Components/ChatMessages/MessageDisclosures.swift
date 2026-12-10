import SwiftUI

@MainActor
@Observable
final class MessageDisclosures {
    static let shared = MessageDisclosures()

    private var open: Set<String> = []

    func isOpen(_ key: String) -> Bool {
        open.contains(key)
    }

    func set(_ key: String, open value: Bool) {
        if value {
            open.insert(key)
        } else {
            open.remove(key)
        }
    }
}
