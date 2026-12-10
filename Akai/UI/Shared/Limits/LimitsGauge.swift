import SwiftUI

#if os(macOS)
struct LimitsGauge: View {
    var accountStore: AccountStore
    @State private var showsLimits = false
    @State private var hovering = false

    var body: some View {
        if let window = accountStore.mainLimit {
            Button(action: { showsLimits.toggle() }) {
                LimitRing(window: window)
                    .scaledFrame(width: Metrics.type(30), height: Metrics.type(30))
                    .background(Circle().fill(hovering || showsLimits ? Palette.selection : .clear))
                    .scaledFrame(width: Metrics.control, height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(Text(verbatim: UsageLimits.help(window)))
            .accessibilityLabel(Text("Limits"))
            .accessibilityValue(Text(verbatim: UsageLimits.left(window)))
            .accessibilityIdentifier("composer.limits")
            .popover(isPresented: $showsLimits, arrowEdge: .top) {
                LimitsList(accountStore: accountStore)
            }
            .onChange(of: showsLimits) { _, open in
                guard open else { return }
                Task {
                    await accountStore.refreshLimits(fresh: true)
                }
            }
            .task {
                guard SettingsDemo.opensLimitsPopover else { return }
                try? await Task.sleep(for: .seconds(3.5))
                showsLimits = true
            }
            .transition(.opacity)
        }
    }
}
#endif
