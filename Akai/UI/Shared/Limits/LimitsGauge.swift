import SwiftUI

@MainActor
@Observable
final class LimitsPanel {
    static let shared = LimitsPanel()

    var open = false
}

#if os(macOS)
struct LimitsGauge: View {
    var accountStore: AccountStore
    @State private var panel = LimitsPanel.shared
    @State private var hovering = false

    var body: some View {
        if let window = accountStore.mainLimit {
            Button(action: { panel.open.toggle() }) {
                LimitRing(window: window)
                    .scaledFrame(width: Metrics.type(30), height: Metrics.type(30))
                    .background(Circle().fill(hovering || panel.open ? Palette.selection : .clear))
                    .scaledFrame(width: Metrics.type(34), height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(Text(verbatim: UsageLimits.help(window)))
            .accessibilityLabel(Text("Limits"))
            .accessibilityValue(Text(verbatim: UsageLimits.left(window)))
            .accessibilityIdentifier("composer.limits")
            .popover(isPresented: $panel.open, arrowEdge: .top) {
                LimitsList(accountStore: accountStore)
            }
            .onChange(of: panel.open) { _, open in
                guard open else { return }
                Task {
                    await accountStore.refreshLimits(fresh: true)
                }
            }
            .task {
                guard SettingsDemo.opensLimitsPopover else { return }
                try? await Task.sleep(for: .seconds(3.5))
                panel.open = true
            }
            .transition(.opacity)
        }
    }
}
#endif
