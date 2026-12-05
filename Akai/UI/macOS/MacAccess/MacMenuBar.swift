#if os(macOS)
import SwiftUI

struct MacMenuBarLabel: View {
    @State private var access = MacAccess.shared

    var body: some View {
        Image(systemName: Self.symbol(access.state, busy: access.running.contains { $0.finished == nil }))
            .accessibilityLabel(Text("AK.AI access to this Mac"))
            .task {
                access.start()
            }
    }

    static func symbol(_ state: MacLinkState, busy: Bool) -> String {
        switch state {
        case .online:
            return busy ? "laptopcomputer.and.arrow.down" : "laptopcomputer"
        case .off:
            return "laptopcomputer.slash"
        default:
            return "laptopcomputer.trianglebadge.exclamationmark"
        }
    }
}

struct MacMenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @State private var access = MacAccess.shared

    var body: some View {
        Text(MacAccessStatusRow.title(access.state))

        let jobs = access.running.filter { $0.finished == nil }
        if !jobs.isEmpty {
            Divider()
            ForEach(jobs) { job in
                Text("Running: \(String(job.command.prefix(48)))")
            }
        }

        Divider()

        Toggle(isOn: Binding(get: { access.enabled }, set: { access.setEnabled($0) })) {
            Text("Allow Claude to use this Mac")
        }

        Button("Access Settings…") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: MacAccessWindow.id)
        }

        Button("Open AK.AI") {
            NSApp.activate(ignoringOtherApps: true)
            if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
                openWindow(id: AkaiApp.mainWindow)
            }
        }
    }
}

enum MacAccessWindow {
    static let id = "mac-access"
}
#endif
