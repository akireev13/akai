import SwiftUI

enum BackgroundWorkText {
    static func title(_ tasks: [HubBackgroundTask]) -> String {
        guard tasks.count == 1, let task = tasks.first else {
            return String(localized: "Running \(tasks.count) commands")
        }
        return task.description.isEmpty ? String(localized: "Running a command") : String(localized: "Running · \(task.description)")
    }

    static func name(_ task: HubBackgroundTask) -> String {
        task.description.isEmpty ? String(localized: "Command") : task.description
    }
}

struct BackgroundWorkLine: View {
    var tasks: [HubBackgroundTask]
    var onStop: (HubBackgroundTask?) -> Void
    @State private var showsDetails = false

    private var spoken: String {
        ([BackgroundWorkText.title(tasks)] + (tasks.count > 1 ? tasks.map(BackgroundWorkText.name) : [])).joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: { showsDetails = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "terminal")
                        .appFont(size: Metrics.type(13))
                    Text(verbatim: BackgroundWorkText.title(tasks))
                        .appFont(size: Metrics.type(13), weight: .medium)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(Palette.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text(verbatim: spoken))
            .accessibilityIdentifier("background-line")

            Text(verbatim: "·")
                .appFont(size: Metrics.type(13))
                .foregroundStyle(Palette.secondaryText)
                .accessibilityHidden(true)

            Button(action: { onStop(nil) }) {
                Text("Stop")
                    .appFont(size: Metrics.type(13), weight: .medium)
                    .foregroundStyle(Palette.text)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .fixedSize()
            .layoutPriority(1)
            .help(Text("Stop background work"))
            .accessibilityLabel(Text("Stop background work"))
            .accessibilityIdentifier("background-stop")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
#if os(iOS)
        .sheet(isPresented: $showsDetails) {
            BackgroundWorkList(tasks: tasks, onStop: onStop)
                .presentationDetents([.medium, .large])
        }
#else
        .popover(isPresented: $showsDetails, arrowEdge: .top) {
            BackgroundWorkList(tasks: tasks, onStop: onStop)
        }
#endif
    }
}

struct BackgroundWorkList: View {
    var tasks: [HubBackgroundTask]
    var onStop: (HubBackgroundTask?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
#if os(iOS)
        NavigationStack {
            ScrollView {
                rows
                    .padding(.horizontal, 20)
            }
            .background(Palette.background)
            .navigationTitle("Background work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
#else
        VStack(alignment: .leading, spacing: 4) {
            Text("Background work")
                .appFont(size: Metrics.type(15), weight: .semibold)
                .foregroundStyle(Palette.text)
            rows
        }
        .padding(16)
        .frame(width: 380)
#endif
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(tasks) { task in
                row(task)
            }
        }
    }

    private func row(_ task: HubBackgroundTask) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "terminal")
                .appFont(size: Metrics.type(15))
                .foregroundStyle(Palette.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: BackgroundWorkText.name(task))
                    .appFont(size: Metrics.type(15), weight: .medium)
                    .foregroundStyle(Palette.text)
                    .lineLimit(3)
                caption(task)
                    .appFont(size: Metrics.type(13))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: { onStop(task) }) {
                Text("Stop")
                    .appFont(size: Metrics.type(15), weight: .medium)
                    .foregroundStyle(Palette.text)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .fixedSize()
            .accessibilityLabel(Text("Stop background work"))
            .accessibilityIdentifier("background-stop-\(task.id)")
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.border)
                .frame(height: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("background-task")
    }

    private func caption(_ task: HubBackgroundTask) -> Text {
        guard let started = task.startedAt else { return Text("Command") }
        return Text("Command") + Text(verbatim: " · ") + Text(started, style: .timer)
    }
}
