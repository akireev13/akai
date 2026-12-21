import SwiftUI

struct StartScreen: View {
    var name: String
    var conversationStore: ConversationStore
    var projectStore = ProjectStore.shared
    @State private var appeared = false

    private static let limit = 4
    private static let width: CGFloat = 480

    private var projects: [HubProject] {
        guard projectStore.enabled else { return [] }
        let sorted = projectStore.projects.sorted { ($0.lastActive ?? .distantPast) > ($1.lastActive ?? .distantPast) }
        return Array(sorted.prefix(Self.limit))
    }

    var body: some View {
        let list = projects
        GeometryReader { proxy in
            let height = max(proxy.size.height, 0)
            ViewThatFits(in: .vertical) {
                ForEach(Array(list.indices.reversed()), id: \.self) { last in
                    content(Array(list.prefix(last + 1)))
                        .padding(.bottom, height * 0.08)
                }
                EmptyConversaitonView(name: name)
            }
            .frame(width: proxy.size.width, height: height)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.26)) {
                appeared = true
            }
        }
    }

    private func content(_ projects: [HubProject]) -> some View {
        VStack(spacing: 28) {
            StartGreeting(name: name)
                .fixedSize(horizontal: false, vertical: true)

            ConnectionsSection(title: Text("Projects"), card: ProjectLook.card) {
                ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                    if index > 0 {
                        ConnectionsSeparator()
                    }
                    StartProjectRow(project: project) {
                        conversationStore.openProject(project.id)
                    }
                }
            }
        }
        .frame(maxWidth: Self.width)
        .padding(16)
        .frame(maxWidth: .infinity)
        .opacity(appeared ? 1 : 0)
    }
}

struct StartProjectRow: View {
    var project: HubProject
    var action: () -> Void

    private var meta: String {
        let count = String(localized: "\(project.chats) chats")
        guard let date = project.lastActive else { return count }
        return count + " · " + RecencyStamp.text(date).lowercased(with: AppLanguage.locale)
    }

    var body: some View {
        Button(action: action) {
            ConnectionsRowFrame {
                ConnectionsGlyph(systemImage: "folder")
                ConnectionsTexts(title: Text(verbatim: project.displayName), subtitle: Text(verbatim: meta))
                    .lineLimit(1)
                ProjectChevron()
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: project.displayName))
        .accessibilityValue(Text(verbatim: meta))
        .accessibilityIdentifier("start.project")
    }
}
