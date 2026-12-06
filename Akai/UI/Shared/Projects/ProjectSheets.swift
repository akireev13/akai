import SwiftUI

enum ProjectLook {
    static let card = Palette.containerHighest
    static let sideWidth: CGFloat = 340
    static let wideLayout: CGFloat = 860
}

enum ProjectAction: Identifiable, Equatable {
    case rename(HubProject)
    case describe(HubProject)
    case delete(HubProject)

    var id: String {
        switch self {
        case .rename(let project):
            return "rename:" + project.id
        case .describe(let project):
            return "describe:" + project.id
        case .delete(let project):
            return "delete:" + project.id
        }
    }

    var project: HubProject {
        switch self {
        case .rename(let project), .describe(let project), .delete(let project):
            return project
        }
    }
}

struct ProjectSheetBar: View {
    var title: Text
    var actionTitle: Text?
    var canSubmit = true
    var submitting = false
    var actionID: String?
    var onCancel: () -> Void
    var onSubmit: () -> Void = {}

    var body: some View {
        ZStack {
            HStack {
                Button(action: onCancel) {
                    Text("Cancel")
                        .appFont(size: 16)
                        .foregroundStyle(Palette.text)
                }
                .buttonStyle(.plain)
                .disabled(submitting)
                .keyboardShortcut(.cancelAction)

                Spacer()

                if submitting {
                    ConnectionsPending()
                } else if let actionTitle {
                    Button(action: onSubmit) {
                        actionTitle
                            .appFont(size: 16, weight: .semibold)
                            .foregroundStyle(canSubmit ? Palette.primary : Palette.tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier(actionID ?? "")
                }
            }

            title
                .appFont(size: 16)
                .fontWeight(.medium)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .padding(.horizontal, 96)
                .accessibilityAddTraits(.isHeader)
        }
        .padding()
    }
}

struct ProjectFieldRow<Content: View>: View {
    var error: String?
    let content: Content

    init(error: String? = nil, @ViewBuilder content: () -> Content) {
        self.error = error
        self.content = content()
    }

    var body: some View {
        ConnectionsRowFrame {
            VStack(alignment: .leading, spacing: 4) {
                content
                    .appFont(size: ConnectionsLook.titleSize)
                    .foregroundStyle(Palette.text)
                    .textFieldStyle(.plain)

                if let error {
                    Text(verbatim: error)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ProjectFailureCard: View {
    var failure: ConnectionsFailure
    var onClose: (() -> Void)?

    var body: some View {
        ConnectionsMessageCard(tone: .failure, message: failure.message, detail: failure.detail) {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .appFont(size: Metrics.type(13), weight: .semibold)
                        .foregroundStyle(Palette.secondaryText)
                        .scaledFrame(width: Metrics.type(24), height: Metrics.type(24))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
            }
        }
        .transition(.opacity)
    }
}

struct ProjectSheetPage<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {
                content
            }
            .frame(maxWidth: ConnectionsLook.maxWidth)
            .padding(.horizontal, ConnectionsLook.pageInset)
            .padding(.top, ConnectionsLook.pageTop)
            .padding(.bottom, ConnectionsLook.pageBottom)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

struct NewProjectView: View {
    @Environment(\.dismiss) private var dismiss
    var onCreated: (HubProject) -> Void

    @State private var name = ""
    @State private var details = ""
    @State private var submitting = false
    @State private var failure: ConnectionsFailure?
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case name
        case details
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedDetails: String {
        details.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameProblem: String? {
        trimmedName.unicodeScalars.count > 100 ? String(localized: "Up to 100 characters.") : nil
    }

    private var detailsProblem: String? {
        trimmedDetails.unicodeScalars.count > 500 ? String(localized: "Up to 500 characters.") : nil
    }

    private var canSubmit: Bool {
        !submitting && !trimmedName.isEmpty && nameProblem == nil && detailsProblem == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ProjectSheetBar(
                title: Text("New Project"),
                actionTitle: Text("Create"),
                canSubmit: canSubmit,
                submitting: submitting,
                actionID: "project.create.save",
                onCancel: { dismiss() },
                onSubmit: submit
            )

            ProjectSheetPage {
                if let failure {
                    ProjectFailureCard(failure: failure, onClose: nil)
                }

                ConnectionsSection(footer: Text("A project keeps its own instructions, skills, files and Mac folders. Every chat you start in it works with them.")) {
                    ProjectFieldRow(error: nameProblem) {
                        TextField(text: $name, prompt: Text("Project name")) {
                            Text("Project name")
                        }
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .details }
                        .accessibilityIdentifier("project.create.name")
                    }

                    ConnectionsSeparator()

                    ProjectFieldRow(error: detailsProblem) {
                        TextField(text: $details, prompt: Text("Description (optional)"), axis: .vertical) {
                            Text("Description")
                        }
                        .lineLimit(2...6)
                        .focused($focus, equals: .details)
                        .accessibilityIdentifier("project.create.description")
                    }
                }
            }
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .onAppear {
            focus = .name
        }
#if os(iOS)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(submitting)
#endif
#if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 320, idealHeight: 340)
#endif
    }

    private func submit() {
        guard canSubmit else { return }
        Haptics.shared.mediumTap()
        focus = nil
        submitting = true
        withAnimation {
            failure = nil
        }
        let name = trimmedName
        let details = trimmedDetails
        Task {
            do {
                let project = try await ProjectStore.shared.create(name: name, description: details)
                submitting = false
                dismiss()
                onCreated(project)
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
                submitting = false
            }
        }
    }
}

struct ProjectTextSheet: View {
    enum Style {
        case field
        case editor
    }

    @Environment(\.dismiss) private var dismiss
    var title: Text
    var initial: String
    var prompt: Text
    var footer: Text?
    var limit: Int
    var limitText: String
    var style: Style
    var editorID: String?
    var saveID: String?
    var onSave: (String) async throws -> Void

    @State private var text = ""
    @State private var submitting = false
    @State private var failure: ConnectionsFailure?
    @FocusState private var focused: Bool

    private var problem: String? {
        text.unicodeScalars.count > limit ? limitText : nil
    }

    private var canSubmit: Bool {
        !submitting && problem == nil && text != initial
    }

    var body: some View {
        VStack(spacing: 0) {
            ProjectSheetBar(
                title: title,
                actionTitle: Text("Save"),
                canSubmit: canSubmit,
                submitting: submitting,
                actionID: saveID,
                onCancel: { dismiss() },
                onSubmit: submit
            )

            switch style {
            case .field:
                ProjectSheetPage {
                    failureCard
                    ConnectionsSection(footer: footer) {
                        ProjectFieldRow(error: problem) {
                            TextField(text: $text, prompt: prompt, axis: .vertical) {
                                title
                            }
                            .lineLimit(3...10)
                            .focused($focused)
                            .accessibilityIdentifier(editorID ?? "")
                        }
                    }
                }
            case .editor:
                VStack(alignment: .leading, spacing: 8) {
                    failureCard
                    ProjectTextEditor(text: $text, prompt: prompt, identifier: editorID, focused: $focused)
                        .frame(maxHeight: .infinity)
                    Group {
                        if let problem {
                            Text(verbatim: problem)
                                .foregroundStyle(Palette.danger)
                        } else if let footer {
                            footer
                                .foregroundStyle(Palette.tertiaryText)
                        }
                    }
                    .appFont(size: ConnectionsLook.smallSize)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ConnectionsLook.headerInset)
                }
                .frame(maxWidth: ConnectionsLook.maxWidth, maxHeight: .infinity)
                .padding(.horizontal, ConnectionsLook.pageInset)
                .padding(.bottom, ConnectionsLook.pageBottom)
                .frame(maxWidth: .infinity)
            }
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .onAppear {
            text = initial
            focused = true
        }
#if os(iOS)
        .interactiveDismissDisabled(submitting || text != initial)
#endif
#if os(macOS)
        .frame(minWidth: 480, idealWidth: style == .editor ? 640 : 480, minHeight: style == .editor ? 420 : 280, idealHeight: style == .editor ? 560 : 320)
#endif
    }

    @ViewBuilder
    private var failureCard: some View {
        if let failure {
            ProjectFailureCard(failure: failure, onClose: nil)
        }
    }

    private func submit() {
        guard canSubmit else { return }
        Haptics.shared.mediumTap()
        submitting = true
        withAnimation {
            failure = nil
        }
        let value = text
        Task {
            do {
                try await onSave(value)
                submitting = false
                dismiss()
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
                submitting = false
            }
        }
    }
}

struct ProjectTextEditor: View {
    @Binding var text: String
    var prompt: Text
    var identifier: String?
    var focused: FocusState<Bool>.Binding
    var minHeight: CGFloat = 160

    var body: some View {
        TextEditor(text: $text)
            .focused(focused)
            .appFont(size: ConnectionsLook.titleSize)
            .foregroundStyle(Palette.text)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, ConnectionsLook.rowInset - 5)
            .padding(.vertical, ConnectionsLook.rowVertical + 2)
            .frame(minHeight: minHeight)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    prompt
                        .appFont(size: ConnectionsLook.titleSize)
                        .foregroundStyle(Palette.tertiaryText)
                        .padding(.horizontal, ConnectionsLook.rowInset)
                        .padding(.vertical, ConnectionsLook.rowVertical + 2)
#if os(iOS)
                        .padding(.top, 8)
#endif
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(ConnectionsLook.card, in: ConnectionsLook.shape)
            .clipShape(ConnectionsLook.shape)
            .accessibilityIdentifier(identifier ?? "")
    }
}

struct MoveToProjectView: View {
    @Environment(\.dismiss) private var dismiss
    var conversation: Conversation
    var conversationStore = ConversationStore.shared
    var projectStore = ProjectStore.shared

    @State private var moving: String?
    @State private var failure: ConnectionsFailure?

    private static let none = "none"

    private var currentProject: String? {
        conversationStore.conversations.first(where: { $0.id == conversation.id })?.projectID ?? conversation.projectID
    }

    var body: some View {
        VStack(spacing: 0) {
            ProjectSheetBar(title: Text("Move to Project"), onCancel: { dismiss() })

            ProjectSheetPage {
                if let failure {
                    ProjectFailureCard(failure: failure, onClose: nil)
                }

                if projectStore.projects.isEmpty {
                    ConnectionsSection {
                        ConnectionsRowFrame {
                            ConnectionsGlyph(systemImage: "folder")
                            ConnectionsTexts(title: Text("No projects yet"), subtitle: Text("Make one with + next to Projects in the sidebar."))
                        }
                    }
                } else {
                    ConnectionsSection(title: Text(verbatim: conversation.name)) {
                        ForEach(Array(projectStore.projects.enumerated()), id: \.element.id) { index, project in
                            if index > 0 {
                                ConnectionsSeparator()
                            }
                            Button(action: { move(to: project.id) }) {
                                ConnectionsRowFrame {
                                    ConnectionsGlyph(systemImage: "folder")
                                    ConnectionsTexts(title: Text(verbatim: project.displayName), subtitle: project.description.isEmpty ? nil : Text(verbatim: project.description))
                                    trailing(for: project.id)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(moving != nil || currentProject == project.id)
                            .accessibilityLabel(Text(verbatim: project.displayName))
                            .accessibilityValue(currentProject == project.id ? Text("Selected") : Text(verbatim: ""))
                            .accessibilityIdentifier("move.project")
                        }
                    }
                }

                if currentProject != nil {
                    ConnectionsSection(footer: Text("The chat keeps its messages and works without the project's settings from the next message.")) {
                        Button(action: { move(to: nil) }) {
                            ConnectionsRowFrame {
                                ConnectionsGlyph(systemImage: "folder.badge.minus")
                                ConnectionsTexts(title: Text("Remove from Project"))
                                trailing(for: Self.none)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(moving != nil)
                        .accessibilityIdentifier("move.none")
                    }
                }
            }
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
#if os(iOS)
        .presentationDetents([.medium, .large])
#endif
#if os(macOS)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 360, idealHeight: 440)
#endif
    }

    @ViewBuilder
    private func trailing(for id: String) -> some View {
        if moving == id {
            ConnectionsPending()
                .padding(.leading, ConnectionsLook.trailingGap)
        } else if currentProject == id {
            Image(systemName: "checkmark")
                .appFont(size: Metrics.type(15), weight: .semibold)
                .foregroundStyle(Palette.text)
                .padding(.leading, ConnectionsLook.trailingGap)
                .accessibilityHidden(true)
        }
    }

    private func move(to projectID: String?) {
        guard moving == nil else { return }
        Haptics.shared.selection()
        moving = projectID ?? Self.none
        withAnimation {
            failure = nil
        }
        Task {
            do {
                try await conversationStore.move(conversation, to: projectID)
                moving = nil
                dismiss()
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
                moving = nil
            }
        }
    }
}

struct ProjectDialogs: ViewModifier {
    @Binding var action: ProjectAction?
    var projectStore = ProjectStore.shared

    @State private var name = ""
    @State private var failure: String?
    @State private var renaming: HubProject?
    @State private var describing: HubProject?
    @State private var deleting: HubProject?

    private var nameFits: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.unicodeScalars.count <= 100
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: action) { _, action in
                guard let action else { return }
                switch action {
                case .rename(let project):
                    name = project.name
                    renaming = project
                case .describe(let project):
                    describing = project
                case .delete(let project):
                    deleting = project
                }
                self.action = nil
            }
            .alert(String(localized: "Rename project"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(String(localized: "Project name"), text: $name)
                Button("Cancel", role: .cancel) {
                    renaming = nil
                }
                Button("Save") {
                    if let renaming {
                        perform { try await projectStore.rename(renaming, to: name) }
                    }
                    renaming = nil
                }
                .disabled(!nameFits)
            } message: {
                Text("Up to 100 characters.")
            }
            .sheet(item: $describing) { project in
                ProjectTextSheet(
                    title: Text("Description"),
                    initial: project.description,
                    prompt: Text("What this project is about"),
                    footer: Text("Claude knows the project's name and description in every chat of it."),
                    limit: 500,
                    limitText: String(localized: "Up to 500 characters."),
                    style: .field,
                    editorID: "project.description.editor",
                    saveID: "project.description.save",
                    onSave: { text in
                        try await projectStore.describe(project, as: text)
                    }
                )
            }
            .confirmationDialog(
                deleting.map { String(localized: "Delete the project \($0.displayName)?") } ?? "",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible,
                presenting: deleting
            ) { project in
                Button("Delete Project", role: .destructive) {
                    Haptics.shared.mediumTap()
                    perform { try await projectStore.delete(project) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("All chats of the project, its instructions, skills and files will be deleted on all your devices. Folders on your Mac stay as they are.")
            }
            .alert(String(localized: "Couldn't change the project"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: failure ?? "")
            }
    }

    private func perform(_ body: @escaping () async throws -> Void) {
        Task {
            do {
                try await body()
            } catch {
                failure = ProjectFailure.describe(error).message
            }
        }
    }
}

extension View {
    func projectDialogs(_ action: Binding<ProjectAction?>) -> some View {
        modifier(ProjectDialogs(action: action))
    }
}

struct ProjectBreadcrumb: View {
    var project: HubProject
    var action: () -> Void

    private var height: CGFloat {
#if os(iOS)
        Metrics.control
#else
        Metrics.type(30)
#endif
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .appFont(size: Metrics.type(14))
                    .foregroundStyle(Palette.secondaryText)
                Text(verbatim: project.displayName)
                    .appFont(size: Metrics.type(15), weight: .medium)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .scaledFrame(minHeight: height)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .chromeSurface(Capsule())
        .help(Text("Open the project"))
        .accessibilityLabel(Text(verbatim: project.displayName))
        .accessibilityHint(Text("Open the project"))
        .accessibilityIdentifier("chat.project")
    }
}
