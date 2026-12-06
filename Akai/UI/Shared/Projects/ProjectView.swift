import MarkdownUI
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import PhotosUI
#endif

struct ProjectScreen: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    var projectStore = ProjectStore.shared

    var body: some View {
        if let project = projectStore.project(conversationStore.draftProjectID) {
            ProjectView(project: project, conversationStore: conversationStore)
                .id(project.id)
        } else {
            EmptyConversaitonView(name: accountStore.displayName)
        }
    }
}

struct ProjectView: View {
    var project: HubProject
    var conversationStore: ConversationStore
    var projectStore = ProjectStore.shared

    @Environment(\.fileViewer) private var fileViewer
    @State private var width: CGFloat = 0
    @State private var action: ProjectAction?
    @State private var editingInstructions = false
    @State private var editingSkill: SkillTarget?
    @State private var importingSkill = false
    @State private var importingFiles = false
    @State private var pickingFolders = false
    @State private var busy: Set<String> = []
    @State private var failure: ConnectionsFailure?
    @State private var removingFile: HubProjectFile?
    @State private var removingSkill: HubProjectSkill?
#if os(iOS)
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
#endif

    private var wide: Bool {
        width >= ProjectLook.wideLayout
    }

    private var chats: [Conversation] {
        conversationStore.conversations.filter { $0.projectID == project.id }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var showsFolders: Bool {
#if DEBUG
        if DemoMode.isOn {
            return true
        }
#endif
        return SpeechCapabilities.shared.flag("hub_mac") == true || !project.folders.isEmpty
    }

    var body: some View {
        ScrollView {
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 40) {
                        VStack(alignment: .leading, spacing: 28) {
                            header
                            failureCard
                            chatsSection
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {
                            knowledge
                        }
                        .frame(width: ProjectLook.sideWidth)
                    }
                    .frame(maxWidth: 1100)
                } else {
                    VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {
                        header
                            .padding(.bottom, 4)
                        failureCard
                        chatsSection
                        knowledge
                    }
                    .frame(maxWidth: Metrics.column)
                }
            }
            .padding(.horizontal, wide ? 32 : 16)
            .padding(.top, wide ? 28 : 12)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { value in
            width = value
        }
        .accessibilityIdentifier("project.screen")
        .task(id: project.id) {
            await projectStore.refresh(project.id)
        }
        .projectDialogs($action)
        .sheet(isPresented: $editingInstructions) {
            ProjectTextSheet(
                title: Text("Instructions"),
                initial: project.instructions,
                prompt: Text("How Claude should answer in this project: tone, rules, what to keep in mind"),
                footer: Text("Claude follows these instructions in every chat of this project."),
                limit: 100_000,
                limitText: String(localized: "Up to 100,000 characters."),
                style: .editor,
                editorID: "project.instructions.editor",
                saveID: "project.instructions.save",
                onSave: { text in
                    try await projectStore.update(project, ["instructions": text])
                }
            )
        }
        .sheet(item: $editingSkill) { target in
            ProjectSkillEditor(project: project, target: target)
        }
#if os(iOS)
        .sheet(isPresented: $pickingFolders) {
            ProjectFolderPicker(project: project)
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            uploadPhotos(items)
        }
#endif
        .fileImporter(isPresented: $importingSkill, allowedContentTypes: Self.skillTypes, allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                perform("skills") {
                    try await projectStore.importSkill(project, from: url)
                }
            }
        }
        .background {
            Color.clear
                .fileImporter(isPresented: $importingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                    if case .success(let urls) = result, !urls.isEmpty {
                        perform("files") {
                            try await projectStore.addFiles(project, urls: urls)
                        }
                    }
                }
        }
        .confirmationDialog(
            removingFile.map { String(localized: "Delete \($0.name)?") } ?? "",
            isPresented: Binding(get: { removingFile != nil }, set: { if !$0 { removingFile = nil } }),
            titleVisibility: .visible,
            presenting: removingFile
        ) { file in
            Button("Delete", role: .destructive) {
                perform("file:" + file.id) {
                    try await projectStore.deleteFile(project, file)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Claude will no longer see this file in the project's chats.")
        }
        .confirmationDialog(
            removingSkill.map { String(localized: "Delete the skill \($0.name)?") } ?? "",
            isPresented: Binding(get: { removingSkill != nil }, set: { if !$0 { removingSkill = nil } }),
            titleVisibility: .visible,
            presenting: removingSkill
        ) { skill in
            Button("Delete", role: .destructive) {
                perform("skill:" + skill.name) {
                    try await projectStore.deleteSkill(project, name: skill.name)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Claude will no longer use it in this project's chats.")
        }
    }

    private static var skillTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let skill = UTType(filenameExtension: "skill") {
            types.append(skill)
        }
        return types
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("Project")
            } icon: {
                Image(systemName: "folder")
            }
            .appFont(size: Metrics.type(13), weight: .medium)
            .foregroundStyle(Palette.secondaryText)
            .labelStyle(ProjectCaptionLabelStyle())

            HStack(alignment: .top, spacing: 12) {
                Text(verbatim: project.displayName)
                    .appFont(size: Metrics.type(28), weight: .bold)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("project.title")

                menu
            }

            if !project.description.isEmpty {
                Text(verbatim: project.description)
                    .appFont(size: Metrics.type(16))
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button(action: { action = .rename(project) }) {
                Label("Rename", systemImage: "pencil")
            }
            .accessibilityIdentifier("project.rename")
            Button(action: { action = .describe(project) }) {
                Label("Edit Description", systemImage: "text.alignleft")
            }
            .accessibilityIdentifier("project.describe")
            Divider()
            Button(role: .destructive, action: { action = .delete(project) }) {
                Label("Delete Project", systemImage: "trash")
            }
            .accessibilityIdentifier("project.delete")
        } label: {
            ToolbarGlyph(systemImage: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
#if os(macOS)
        .menuIndicator(.hidden)
#endif
        .fixedSize()
        .chromeSurface(Circle())
        .help(Text("More"))
        .accessibilityLabel(Text("More"))
        .accessibilityIdentifier("project.menu")
    }

    @ViewBuilder
    private var failureCard: some View {
        if let failure {
            ProjectFailureCard(failure: failure) {
                withAnimation {
                    self.failure = nil
                }
            }
        }
    }

    private var chatsSection: some View {
        ConnectionsSection(title: Text("Chats"), card: ProjectLook.card) {
            if chats.isEmpty {
                ConnectionsRowFrame {
                    ConnectionsGlyph(systemImage: "bubble.left.and.bubble.right")
                    ConnectionsTexts(title: Text("No chats yet"), subtitle: Text("Write below to start the first one. Every chat here works with the project's instructions, skills, files and folders."))
                }
            } else {
                ForEach(Array(chats.enumerated()), id: \.element.id) { index, chat in
                    if index > 0 {
                        ConnectionsSeparator()
                    }
                    chatRow(chat)
                }
            }
        }
    }

    private func chatRow(_ chat: Conversation) -> some View {
        let state = conversationStore.activity(for: chat)
        return Button(action: {
            Task {
                await conversationStore.selectConversation(chat)
            }
        }) {
            ConnectionsRowFrame {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: chat.name)
                        .appFont(size: ConnectionsLook.titleSize, weight: chat.unread ? .semibold : .regular)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    let preview = ChatPreview.plain(chat.preview)
                    if !preview.isEmpty {
                        Text(verbatim: preview)
                            .appFont(size: ConnectionsLook.smallSize)
                            .foregroundStyle(Palette.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Group {
                    switch state {
                    case .working:
                        ProgressView()
                            .controlSize(.small)
                    case .waiting:
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(Palette.warning)
                    case .queued:
                        Image(systemName: "clock")
                            .foregroundStyle(Palette.secondaryText)
                    case .background:
                        Image(systemName: "terminal")
                            .foregroundStyle(Palette.secondaryText)
                            .help(Text("Running in the background"))
                    case .idle:
                        Text(verbatim: RecencyStamp.text(chat.updatedAt))
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondaryText)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .appFont(size: ConnectionsLook.smallSize)
                .padding(.leading, ConnectionsLook.trailingGap)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: chat.name))
        .accessibilityIdentifier("project.chat")
    }

    @ViewBuilder
    private var knowledge: some View {
        instructionsSection
        skillsSection
        if showsFolders {
            foldersSection
        }
        filesSection
    }

    private var instructionsSection: some View {
        ConnectionsSection(title: Text("Instructions"), footer: Text("Claude follows them in every chat of this project."), card: ProjectLook.card) {
            Button(action: { editingInstructions = true }) {
                ConnectionsRowFrame {
                    ConnectionsGlyph(systemImage: "text.alignleft")
                    if project.instructions.isEmpty {
                        ConnectionsTexts(title: Text("Add Instructions"), subtitle: Text("Tone, rules and context for Claude in this project."))
                    } else {
                        Text(verbatim: project.instructions)
                            .appFont(size: Metrics.type(15))
                            .foregroundStyle(Palette.text)
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ProjectChevron()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Instructions"))
            .accessibilityValue(Text(verbatim: String(project.instructions.prefix(200))))
            .accessibilityIdentifier("project.instructions")
        }
    }

    private var skillsSection: some View {
        ConnectionsSection(title: Text("Skills"), footer: Text("They work only in this project's chats, next to the skills of your Claude account."), card: ProjectLook.card) {
            ForEach(project.skills) { skill in
                Button(action: { editingSkill = .existing(skill.name) }) {
                    ConnectionsRowFrame {
                        ConnectionsGlyph(systemImage: "wand.and.stars")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: skill.name)
                                .appFont(size: ConnectionsLook.titleSize)
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                            if !skill.description.isEmpty {
                                Text(verbatim: skill.description)
                                    .appFont(size: ConnectionsLook.smallSize)
                                    .foregroundStyle(Palette.secondaryText)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if busy.contains("skill:" + skill.name) {
                            ConnectionsPending()
                                .padding(.leading, ConnectionsLook.trailingGap)
                        } else {
                            ProjectChevron()
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(action: { editingSkill = .existing(skill.name) }) {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive, action: { removingSkill = skill }) {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: skill.name))
                .accessibilityIdentifier("project.skill")
                ConnectionsSeparator()
            }

            ProjectActionRow(systemImage: "plus", title: Text("New Skill"), identifier: "project.skills.add") {
                editingSkill = .new
            }
            ConnectionsSeparator()
            ProjectActionRow(systemImage: "square.and.arrow.down", title: Text("Import from File…"), busy: busy.contains("skills"), identifier: "project.skills.import") {
                importingSkill = true
            }
        }
    }

    private var foldersSection: some View {
        ConnectionsSection(
            title: Text("Mac Folders"),
            footer: project.folders.isEmpty
                ? Text("Without folders, Claude in this project reaches every folder your Mac shares.")
                : Text("Claude in this project's chats reaches only these folders on the Mac, plus folders attached in a chat."),
            card: ProjectLook.card
        ) {
            ForEach(project.folders) { folder in
                folderRow(folder)
                ConnectionsSeparator()
            }

            ProjectActionRow(systemImage: "folder.badge.plus", title: Text("Add Folder…"), busy: busy.contains("folders"), identifier: "project.folders.add") {
                addFolder()
            }
        }
    }

    private func folderRow(_ folder: HubProjectFolder) -> some View {
        ConnectionsRowFrame {
            ConnectionsGlyph(systemImage: "folder")
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: folder.name)
                    .appFont(size: ConnectionsLook.titleSize)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                if !folder.path.isEmpty {
                    Text(verbatim: folder.path)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                ProjectMacState(online: folder.online, name: folder.macName ?? "Mac")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("project.folder")

            if busy.contains("folders") {
                ConnectionsPending()
                    .padding(.leading, ConnectionsLook.trailingGap)
            } else {
                ProjectRowMenu {
                    Button(role: .destructive, action: { removeFolder(folder) }) {
                        Label("Remove from Project", systemImage: "minus.circle")
                    }
                }
            }
        }
        .contextMenu {
            Button(role: .destructive, action: { removeFolder(folder) }) {
                Label("Remove from Project", systemImage: "minus.circle")
            }
        }
    }

    private var filesSection: some View {
        ConnectionsSection(title: Text("Files"), footer: Text("Claude sees these files in every chat of this project and can save new ones here."), card: ProjectLook.card) {
            ForEach(project.files) { file in
                fileRow(file)
                ConnectionsSeparator()
            }
            addFilesRow
        }
    }

    private func fileRow(_ file: HubProjectFile) -> some View {
        let attachment = file.attachment
        let meta = file.dir ? "" : attachment.cardMeta
        return ConnectionsRowFrame {
            Button(action: {
                if !file.dir {
                    fileViewer?.open(attachment)
                }
            }) {
                HStack(spacing: 0) {
                    Text(verbatim: file.dir ? "📁" : attachment.emoji)
                        .appFont(size: Metrics.type(22))
                        .scaledFrame(width: ConnectionsLook.glyphBox)
                        .padding(.trailing, ConnectionsLook.glyphGap)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: file.name)
                            .appFont(size: ConnectionsLook.titleSize)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !meta.isEmpty {
                            Text(verbatim: meta)
                                .appFont(size: ConnectionsLook.smallSize)
                                .foregroundStyle(Palette.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(file.dir || attachment.url == nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: file.name))
            .accessibilityValue(Text(verbatim: meta))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("project.file")

            if busy.contains("file:" + file.id) {
                ConnectionsPending()
                    .padding(.leading, ConnectionsLook.trailingGap)
            } else if !file.dir {
                ProjectRowMenu {
                    Button(role: .destructive, action: { removingFile = file }) {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .contextMenu {
            if !file.dir {
                Button(role: .destructive, action: { removingFile = file }) {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private var addFilesRow: some View {
#if os(iOS)
        Menu {
            Button(action: { showPhotos = true }) {
                Label("Photo Library", systemImage: "photo.on.rectangle")
            }
            Button(action: { importingFiles = true }) {
                Label("Files", systemImage: "folder")
            }
        } label: {
            ProjectActionLabel(systemImage: "plus", title: Text("Add Files"), busy: busy.contains("files"))
        }
        .buttonStyle(.plain)
        .disabled(busy.contains("files"))
        .accessibilityIdentifier("project.files.add")
#else
        ProjectActionRow(systemImage: "plus", title: Text("Add Files…"), busy: busy.contains("files"), identifier: "project.files.add") {
            importingFiles = true
        }
#endif
    }

    private func perform(_ key: String, _ body: @escaping () async throws -> Void) {
        guard !busy.contains(key) else { return }
        busy.insert(key)
        withAnimation {
            failure = nil
        }
        Task {
            do {
                try await body()
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
            }
            busy.remove(key)
        }
    }

    private func addFolder() {
#if os(macOS)
        let picked = MacAccess.shared.pickFolders()
        guard !picked.isEmpty else { return }
        perform("folders") {
            try await projectStore.addMacFolders(project, picked)
        }
#else
        pickingFolders = true
#endif
    }

    private func removeFolder(_ folder: HubProjectFolder) {
        perform("folders") {
            try await projectStore.removeFolder(project, folder)
        }
    }

#if os(iOS)
    private func uploadPhotos(_ items: [PhotosPickerItem]) {
        perform("files") {
            var uploads: [HubUploadItem] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) })
                let mime = type?.preferredMIMEType ?? "image/jpeg"
                let prepared = AttachmentLoader.prepared(data: data, name: FileTypes.photoName(mime: mime), mime: mime)
                uploads.append(HubUploadItem(data: prepared.data, filename: prepared.name, mime: prepared.mime))
            }
            try await projectStore.addFiles(project, items: uploads)
        }
    }
#endif
}

struct ProjectCaptionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}

struct ProjectChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .appFont(size: Metrics.type(13), weight: .semibold)
            .foregroundStyle(Palette.tertiaryText)
            .padding(.leading, ConnectionsLook.trailingGap)
            .accessibilityHidden(true)
    }
}

struct ProjectActionLabel: View {
    var systemImage: String
    var title: Text
    var busy = false

    var body: some View {
        ConnectionsRowFrame {
            ConnectionsGlyph(systemImage: systemImage, color: Palette.text)
            title
                .appFont(size: ConnectionsLook.titleSize)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            if busy {
                ConnectionsPending()
                    .padding(.leading, ConnectionsLook.trailingGap)
            }
        }
    }
}

struct ProjectActionRow: View {
    var systemImage: String
    var title: Text
    var busy = false
    var identifier: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ProjectActionLabel(systemImage: systemImage, title: title, busy: busy)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier(identifier)
    }
}

struct ProjectRowMenu<Items: View>: View {
    let items: Items

    init(@ViewBuilder items: () -> Items) {
        self.items = items()
    }

    var body: some View {
        Menu {
            items
        } label: {
            Image(systemName: "ellipsis")
                .appFont(size: Metrics.type(17), weight: .medium)
                .foregroundStyle(Palette.secondaryText)
                .scaledFrame(width: ConnectionsLook.menuBox, height: ConnectionsLook.menuBox)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
#if os(macOS)
        .menuIndicator(.hidden)
#endif
        .fixedSize()
        .padding(.leading, ConnectionsLook.trailingGap)
        .accessibilityLabel(Text("More"))
    }
}

enum ChatPreview {
    static func plain(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        return MarkdownContent(text).renderPlainText()
            .replacingOccurrences(of: "\\|?(\\s*:?-{3,}:?\\s*\\|)+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s*\\|\\s*", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
