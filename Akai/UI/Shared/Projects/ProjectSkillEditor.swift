import SwiftUI

enum SkillName {
    private static let cyrillic: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh", "з": "z", "и": "i",
        "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t",
        "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "",
        "э": "e", "ю": "yu", "я": "ya", "є": "ye", "і": "i", "ї": "yi", "ґ": "g", "ў": "u",
    ]

    static let limit = 64

    static func make(_ title: String) -> String {
        var latin = ""
        for character in title.lowercased() {
            if let mapped = cyrillic[character] {
                latin += mapped
            } else if character.isASCII, character.isLetter || character.isNumber {
                latin.append(character)
            } else if character.isLetter || character.isNumber {
                let converted = String(character)
                    .applyingTransform(.toLatin, reverse: false)?
                    .applyingTransform(.stripDiacritics, reverse: false)?
                    .lowercased() ?? ""
                let kept = converted.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
                latin += kept.isEmpty ? "-" : kept
            } else {
                latin += "-"
            }
        }
        var name = ""
        for character in latin {
            if character == "-" {
                if !name.isEmpty, name.last != "-" {
                    name.append("-")
                }
            } else {
                name.append(character)
            }
        }
        name = String(name.prefix(limit))
        while name.hasSuffix("-") {
            name.removeLast()
        }
        return name
    }
}

enum SkillTarget: Identifiable, Hashable {
    case new
    case existing(String)

    var id: String {
        switch self {
        case .new:
            return "new"
        case .existing(let name):
            return "skill:" + name
        }
    }
}

struct ProjectSkillEditor: View {
    @Environment(\.dismiss) private var dismiss
    var project: HubProject
    var target: SkillTarget
    var projectStore = ProjectStore.shared

    @State private var title = ""
    @State private var details = ""
    @State private var instructions = ""
    @State private var files: [String] = []
    @State private var loading = false
    @State private var submitting = false
    @State private var deleting = false
    @State private var confirmDelete = false
    @State private var failure: ConnectionsFailure?
    @State private var original: (String, String)?
    @FocusState private var focus: Field?
    @FocusState private var bodyFocused: Bool

    private enum Field: Hashable {
        case title
        case details
    }

    private var existingName: String? {
        if case .existing(let name) = target {
            return name
        }
        return nil
    }

    private var name: String {
        existingName ?? SkillName.make(title)
    }

    private var trimmedDetails: String {
        details.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var titleProblem: String? {
        guard existingName == nil, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if name.isEmpty {
            return String(localized: "Use letters or digits in the title.")
        }
        if project.skills.contains(where: { $0.name == name }) {
            return String(localized: "The project already has a skill with this name.")
        }
        return nil
    }

    private var detailsProblem: String? {
        trimmedDetails.unicodeScalars.count > 1024 ? String(localized: "Up to 1,024 characters.") : nil
    }

    private var bodyProblem: String? {
        instructions.unicodeScalars.count > 100_000 ? String(localized: "Up to 100,000 characters.") : nil
    }

    private var changed: Bool {
        guard let original else { return true }
        return original.0 != trimmedDetails || original.1 != instructions
    }

    private var canSubmit: Bool {
        !submitting && !loading && !deleting && (existingName == nil || original != nil) && !name.isEmpty && titleProblem == nil && !trimmedDetails.isEmpty && detailsProblem == nil && bodyProblem == nil && changed
    }

    var body: some View {
        VStack(spacing: 0) {
            ProjectSheetBar(
                title: existingName == nil ? Text("New Skill") : Text(verbatim: name),
                actionTitle: Text("Save"),
                canSubmit: canSubmit,
                submitting: submitting,
                actionID: "skill.save",
                onCancel: { dismiss() },
                onSubmit: submit
            )

            ProjectSheetPage {
                if let failure {
                    ProjectFailureCard(failure: failure, onClose: nil)
                }

                ConnectionsSection(title: Text("Title"), footer: nameFooter) {
                    ProjectFieldRow(error: titleProblem) {
                        TextField(text: $title, prompt: Text("For example, Weekly report")) {
                            Text("Title")
                        }
                        .focused($focus, equals: .title)
                        .disabled(existingName != nil)
                        .submitLabel(.next)
                        .onSubmit { focus = .details }
                        .accessibilityIdentifier("skill.title")
                    }
                }

                ConnectionsSection(title: Text("Description"), footer: Text("Claude reads it to decide when to use the skill.")) {
                    ProjectFieldRow(error: detailsProblem) {
                        TextField(text: $details, prompt: Text("When Claude should use this skill"), axis: .vertical) {
                            Text("Description")
                        }
                        .lineLimit(2...6)
                        .focused($focus, equals: .details)
                        .accessibilityIdentifier("skill.description")
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("Instructions")
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .padding(.horizontal, ConnectionsLook.headerInset)
                        .padding(.bottom, ConnectionsLook.headerGap)
                        .accessibilityAddTraits(.isHeader)

                    ProjectTextEditor(text: $instructions, prompt: Text("What Claude does when it uses the skill, step by step"), identifier: "skill.body", focused: $bodyFocused, minHeight: 240)

                    Group {
                        if let bodyProblem {
                            Text(verbatim: bodyProblem)
                                .foregroundStyle(Palette.danger)
                        } else if !files.isEmpty {
                            Text("Other files of the skill stay as they are: \(files.joined(separator: ", "))")
                                .foregroundStyle(Palette.tertiaryText)
                        }
                    }
                    .appFont(size: ConnectionsLook.smallSize)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ConnectionsLook.headerInset)
                    .padding(.top, ConnectionsLook.footerGap)
                }

                if existingName != nil {
                    ConnectionsSection {
                        Button(action: { confirmDelete = true }) {
                            ConnectionsRowFrame {
                                ConnectionsGlyph(systemImage: "trash", color: Palette.danger)
                                ConnectionsTexts(title: Text("Delete Skill"), titleColor: Palette.danger)
                                if deleting {
                                    ConnectionsPending()
                                        .padding(.leading, ConnectionsLook.trailingGap)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(deleting || submitting || loading)
                        .accessibilityIdentifier("skill.delete")
                    }
                }
            }
            .overlay {
                if loading {
                    ProgressView()
                }
            }
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .confirmationDialog(String(localized: "Delete this skill?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                delete()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Claude will no longer use it in this project's chats.")
        }
        .task {
            await load()
        }
#if os(iOS)
        .interactiveDismissDisabled(submitting || (changed && original != nil) || (existingName == nil && !title.isEmpty))
#endif
#if os(macOS)
        .frame(minWidth: 520, idealWidth: 640, minHeight: 560, idealHeight: 720)
#endif
    }

    private var nameFooter: Text {
        if name.isEmpty {
            return Text("Claude knows the skill by a name made from the title.")
        }
        return Text("Skill name: \(name)")
    }

    private func load() async {
        guard let existingName else {
            focus = .title
            return
        }
        title = existingName
        details = project.skills.first(where: { $0.name == existingName })?.description ?? ""
        loading = true
        defer { loading = false }
        do {
            let skill = try await projectStore.skill(project, name: existingName)
            details = skill.description
            instructions = skill.body
            files = skill.files
            original = (skill.description.trimmingCharacters(in: .whitespacesAndNewlines), skill.body)
        } catch {
            withAnimation {
                failure = ProjectFailure.describe(error)
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        Haptics.shared.mediumTap()
        focus = nil
        bodyFocused = false
        submitting = true
        withAnimation {
            failure = nil
        }
        let name = self.name
        let details = trimmedDetails
        let instructions = self.instructions
        Task {
            do {
                try await projectStore.saveSkill(project, name: name, description: details, body: instructions)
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

    private func delete() {
        guard let existingName else { return }
        Haptics.shared.mediumTap()
        deleting = true
        Task {
            do {
                try await projectStore.deleteSkill(project, name: existingName)
                deleting = false
                dismiss()
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
                deleting = false
            }
        }
    }
}
