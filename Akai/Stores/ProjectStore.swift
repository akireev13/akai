import Foundation
import SwiftUI

@MainActor
@Observable
final class ProjectStore {
    static let shared = ProjectStore()

    private static let enabledKey = "projects.enabled"

    var projects: [HubProject] = []
    private(set) var macs: [HubMac] = []
    private(set) var pendingGroups: [String: [HubProjectGroup]] = [:]
    var groupFailure: ProjectGroupFailure?

    @ObservationIgnored private var loading = false
    @ObservationIgnored private var changes = 0

    init() {
        projects = ChatCache.loadProjects()
    }

    private var client: HubClient? {
        AccountStore.shared.client
    }

    var enabled: Bool {
#if DEBUG
        if DemoMode.isOn {
            return true
        }
#endif
        if let flag = SpeechCapabilities.shared.flag("hub_projects") {
            return flag
        }
        return UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    var groupsEnabled: Bool {
        guard enabled else { return false }
#if DEBUG
        if DemoMode.isOn {
            return true
        }
#endif
        return SpeechCapabilities.shared.flag("hub_groups") == true
    }

    func project(_ id: String?) -> HubProject? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    func groups(of project: HubProject) -> [HubProjectGroup] {
        let pending = (pendingGroups[project.id] ?? []).filter { item in !project.groups.contains { $0.id == item.id } }
        return project.groups + pending
    }

    func isPending(_ group: HubProjectGroup) -> Bool {
        pendingGroups.values.contains { $0.contains { $0.id == group.id } }
    }

    func reset() {
        changes += 1
        projects = []
        macs = []
        pendingGroups = [:]
        groupFailure = nil
        UserDefaults.standard.removeObject(forKey: Self.enabledKey)
    }

    func load() async {
        guard let client, !loading else { return }
        loading = true
        defer { loading = false }
        await SpeechCapabilities.shared.refresh(client)
        guard let flag = SpeechCapabilities.shared.flag("hub_projects") else { return }
        UserDefaults.standard.set(flag, forKey: Self.enabledKey)
        guard flag else {
            if !projects.isEmpty {
                projects = []
                ChatCache.saveProjects([])
            }
            return
        }
        let start = changes
        do {
            let list = try await client.projects()
            guard changes == start else { return }
            let vanished = Set(projects.map(\.id)).subtracting(list.map(\.id))
            withAnimation {
                projects = list
            }
            ChatCache.saveProjects(list)
            for id in vanished {
                ConversationStore.shared.removeProjectChats(id)
            }
        } catch {
            AccountStore.shared.handle(error)
        }
    }

    func refresh(_ id: String) async {
        guard let client else { return }
        let start = changes
        do {
            let project = try await client.project(id)
            guard changes == start else { return }
            store(project)
        } catch {
            if case HubError.server(let status, _, _) = error, status == 404 {
                forget(id)
                return
            }
            AccountStore.shared.handle(error)
        }
    }

    private func require() throws -> HubClient {
        guard let client else { throw HubError.notSignedIn }
        return client
    }

    private func store(_ project: HubProject?) {
        guard let project else { return }
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index] = project
        } else {
            withAnimation {
                projects.insert(project, at: 0)
            }
        }
        ChatCache.saveProjects(projects)
    }

    private func forget(_ id: String) {
        changes += 1
        withAnimation {
            projects.removeAll { $0.id == id }
        }
        ChatCache.saveProjects(projects)
        ConversationStore.shared.removeProjectChats(id)
    }

    private func run(_ id: String, _ body: (HubClient) async throws -> HubProject?) async throws {
        changes += 1
        do {
            if let updated = try await body(try require()) {
                changes += 1
                store(updated)
            } else {
                await refresh(id)
            }
        } catch {
            AccountStore.shared.handle(error)
            if case HubError.server(_, let code, _) = error, code == "not_found" || code == "project_not_found" {
                await refresh(id)
            }
            throw error
        }
    }

    func create(name: String, description: String) async throws -> HubProject {
        changes += 1
        do {
            let project = try await require().createProject(name: name, description: description)
            changes += 1
            store(project)
            return project
        } catch {
            AccountStore.shared.handle(error)
            throw error
        }
    }

    func update(_ project: HubProject, _ fields: [String: Any]) async throws {
        try await run(project.id) { client in
            try await client.updateProject(project.id, fields: fields)
        }
    }

    func rename(_ project: HubProject, to name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != project.name else { return }
        try await update(project, ["name": trimmed])
    }

    func describe(_ project: HubProject, as description: String) async throws {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != project.description else { return }
        try await update(project, ["description": trimmed])
    }

    func delete(_ project: HubProject) async throws {
        changes += 1
        do {
            try await require().deleteProject(project.id)
        } catch {
            AccountStore.shared.handle(error)
            if case HubError.server(let status, _, _) = error, status == 404 {
                forget(project.id)
                return
            }
            throw error
        }
        forget(project.id)
    }

    func skill(_ project: HubProject, name: String) async throws -> HubSkillDetail {
        do {
            return try await require().projectSkill(project.id, name: name)
        } catch {
            AccountStore.shared.handle(error)
            if case HubError.server(_, let code, _) = error, code == "not_found" {
                await refresh(project.id)
            }
            throw error
        }
    }

    func saveSkill(_ project: HubProject, name: String, description: String, body: String) async throws {
        try await run(project.id) { client in
            try await client.saveProjectSkill(project.id, name: name, description: description, body: body)
        }
    }

    func deleteSkill(_ project: HubProject, name: String) async throws {
        try await run(project.id) { client in
            try await client.deleteProjectSkill(project.id, name: name)
        }
    }

    func importSkill(_ project: HubProject, from url: URL) async throws {
        guard let item = Self.uploadItem(url) else { throw HubError.invalidResponse }
        try await run(project.id) { client in
            try await client.importProjectSkill(project.id, item: item)
        }
    }

    func addFiles(_ project: HubProject, urls: [URL]) async throws {
        let items = urls.compactMap(Self.uploadItem)
        guard !items.isEmpty else { return }
        try await addFiles(project, items: items)
    }

    func addFiles(_ project: HubProject, items: [HubUploadItem]) async throws {
        guard !items.isEmpty else { return }
        try await run(project.id) { client in
            try await client.uploadProjectFiles(project.id, items: items)
        }
    }

    func deleteFile(_ project: HubProject, _ file: HubProjectFile) async throws {
        try await run(project.id) { client in
            try await client.deleteProjectFile(project.id, name: file.name)
        }
    }

    func setFolders(_ project: HubProject, _ folders: [HubProjectFolder]) async throws {
        try await update(project, ["folders": folders.map(\.patchItem)])
    }

    func removeFolder(_ project: HubProject, _ folder: HubProjectFolder) async throws {
        let current = self.project(project.id) ?? project
        try await setFolders(current, current.folders.filter { $0.id != folder.id })
    }

    func addFolder(_ project: HubProject, mac: HubMac, folder: HubMacFolder) async throws {
        let current = self.project(project.id) ?? project
        guard !current.folders.contains(where: { $0.mac == mac.id && $0.folder == folder.id }) else { return }
        let added = HubProjectFolder(mac: mac.id, folder: folder.id, name: folder.name, path: folder.path, macName: mac.name, online: mac.online)
        try await setFolders(current, current.folders + [added])
    }

#if os(macOS)
    func addMacFolders(_ project: HubProject, _ picked: [ChatAttachment]) async throws {
        guard !picked.isEmpty else { return }
        await MacAccess.shared.waitUntilOnline(seconds: 8)
        let current = self.project(project.id) ?? project
        let mac = MacAccess.shared.serverID
        var folders = current.folders
        for item in picked {
            guard let id = item.folder else { continue }
            if folders.contains(where: { $0.folder == id && ($0.mac == nil || $0.mac == mac) }) {
                continue
            }
            folders.append(HubProjectFolder(mac: mac, folder: id, name: item.name, path: item.path ?? "", macName: item.macName, online: MacAccess.shared.isOnline))
        }
        guard folders != current.folders else { return }
        try await setFolders(current, folders)
    }
#endif

    func setGroup(_ chat: Conversation, to groupID: String?) {
        let chats = ConversationStore.shared
        let current = chats.conversation(chat.id) ?? chat
        guard let projectID = current.projectID, current.groupID != groupID else { return }
        let before = (current.groupID, current.groupBy)
        Haptics.shared.selection()
        clearGroupFailure(projectID)
        changes += 1
        chats.regroup([chat.id]) { $0.groupID = groupID; $0.groupBy = groupID == nil ? nil : "person" }
        Task {
            do {
                try await require().setSessionGroup(chat.id, to: groupID)
                changes += 1
                await refresh(projectID)
            } catch {
                chats.regroup([chat.id]) { $0.groupID = before.0; $0.groupBy = before.1 }
                groupFailed(projectID, error)
            }
        }
    }

    func createGroup(named name: String, for chat: Conversation) {
        let chats = ConversationStore.shared
        let current = chats.conversation(chat.id) ?? chat
        let cleaned = HubProjectGroup.clean(name)
        guard let projectID = current.projectID, let project = project(projectID), HubProjectGroup.fits(cleaned) else { return }
        let before = (current.groupID, current.groupBy)
        Haptics.shared.selection()
        clearGroupFailure(projectID)
        changes += 1
        let existing = groups(of: project).first { HubProjectGroup.same($0.name, cleaned) }
        let pending = existing == nil ? HubProjectGroup(id: "pending-" + UUID().uuidString, name: cleaned, createdAt: .now) : nil
        let target = existing?.id ?? pending?.id ?? ""
        if let pending {
            withAnimation(.easeOut(duration: 0.25)) {
                pendingGroups[projectID, default: []].append(pending)
            }
        }
        chats.regroup([chat.id]) { $0.groupID = target; $0.groupBy = "person" }
        Task {
            do {
                let change = try await require().createGroup(projectID, name: cleaned, sessionID: chat.id)
                changes += 1
                withAnimation(.easeOut(duration: 0.25)) {
                    store(change.project)
                    dropPending(pending, in: projectID)
                    if let session = change.session {
                        chats.regroup([chat.id]) { $0.groupID = session.groupID; $0.groupBy = session.groupBy }
                    } else if let group = change.group {
                        chats.regroup([chat.id]) { $0.groupID = group.id; $0.groupBy = "person" }
                    }
                }
                if change.project == nil {
                    await refresh(projectID)
                }
            } catch {
                withAnimation(.easeOut(duration: 0.25)) {
                    dropPending(pending, in: projectID)
                }
                chats.regroup([chat.id]) { $0.groupID = before.0; $0.groupBy = before.1 }
                groupFailed(projectID, error)
            }
        }
    }

    func renameGroup(_ group: HubProjectGroup, in project: HubProject, to name: String) {
        let cleaned = HubProjectGroup.clean(name)
        guard HubProjectGroup.fits(cleaned), cleaned != group.name, !isPending(group) else { return }
        let projectID = project.id
        clearGroupFailure(projectID)
        changes += 1
        editGroups(projectID) { groups in
            if let index = groups.firstIndex(where: { $0.id == group.id }) {
                groups[index].name = cleaned
            }
        }
        Task {
            do {
                let change = try await require().renameGroup(projectID, group: group.id, to: cleaned)
                changes += 1
                if let updated = change.project {
                    store(updated)
                } else {
                    await refresh(projectID)
                }
            } catch {
                editGroups(projectID) { groups in
                    if let index = groups.firstIndex(where: { $0.id == group.id }) {
                        groups[index].name = group.name
                    }
                }
                groupFailed(projectID, error)
            }
        }
    }

    func deleteGroup(_ group: HubProjectGroup, in project: HubProject) {
        guard !isPending(group) else { return }
        let projectID = project.id
        let chats = ConversationStore.shared
        let members = chats.conversations.filter { $0.projectID == projectID && $0.groupID == group.id }
        let restore = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.groupBy) })
        let position = self.project(projectID)?.groups.firstIndex { $0.id == group.id }
        Haptics.shared.mediumTap()
        clearGroupFailure(projectID)
        changes += 1
        editGroups(projectID) { groups in
            groups.removeAll { $0.id == group.id }
        }
        chats.regroup(members.map(\.id)) { $0.groupID = nil; $0.groupBy = nil }
        Task {
            do {
                let change = try await require().deleteGroup(projectID, group: group.id)
                changes += 1
                if let updated = change.project {
                    store(updated)
                } else {
                    await refresh(projectID)
                }
            } catch {
                if case HubError.server(let status, _, _) = error, status == 404 {
                    await refresh(projectID)
                    return
                }
                editGroups(projectID) { groups in
                    if !groups.contains(where: { $0.id == group.id }) {
                        groups.insert(group, at: min(position ?? groups.count, groups.count))
                    }
                }
                chats.regroup(Array(restore.keys)) { conversation in
                    if conversation.groupID == nil {
                        conversation.groupID = group.id
                        conversation.groupBy = restore[conversation.id] ?? nil
                    }
                }
                groupFailed(projectID, error)
            }
        }
    }

    func clearGroupFailure(_ projectID: String? = nil) {
        guard let failure = groupFailure, projectID == nil || failure.projectID == projectID else { return }
        withAnimation {
            groupFailure = nil
        }
    }

    private func editGroups(_ projectID: String, _ change: (inout [HubProjectGroup]) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            change(&projects[index].groups)
        }
        ChatCache.saveProjects(projects)
    }

    private func dropPending(_ group: HubProjectGroup?, in projectID: String) {
        guard let group else { return }
        pendingGroups[projectID]?.removeAll { $0.id == group.id }
        if pendingGroups[projectID]?.isEmpty == true {
            pendingGroups[projectID] = nil
        }
    }

    private func groupFailed(_ projectID: String, _ error: Error) {
        AccountStore.shared.handle(error)
        withAnimation {
            groupFailure = ProjectGroupFailure(projectID: projectID, failure: ProjectFailure.describe(error))
        }
        if case HubError.server(let status, _, _) = error, status == 404 || status == 409 {
            Task {
                await refresh(projectID)
            }
        }
    }

    func loadMacs() async throws {
        do {
            let list = try await require().macs()
            withAnimation {
                macs = list
            }
        } catch {
            AccountStore.shared.handle(error)
            throw error
        }
    }

    private static func uploadItem(_ url: URL) -> HubUploadItem? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return HubUploadItem(data: data, filename: url.lastPathComponent, mime: FileTypes.mime(for: url))
    }
}

struct ProjectGroupFailure: Equatable {
    var projectID: String
    var failure: ConnectionsFailure
}

enum ProjectFailure {
    static func describe(_ error: Error) -> ConnectionsFailure {
        if error is URLError {
            return ConnectionsFailure(error, while: .load)
        }
        guard let hub = error as? HubError, case .server(_, let code, let message) = hub else {
            return ConnectionsFailure(message: error.localizedDescription)
        }
        let reason = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = (reason ?? "").isEmpty ? nil : reason
        switch code ?? "" {
        case "too_many_projects":
            return ConnectionsFailure(message: String(localized: "You already have 100 projects. Delete one to make a new one."))
        case "chat_busy":
            return ConnectionsFailure(message: String(localized: "Claude is still working in this chat. Move it when the answer is finished."))
        case "project_not_found":
            return ConnectionsFailure(message: String(localized: "This project no longer exists."))
        case "group_exists":
            return ConnectionsFailure(message: String(localized: "This project already has a group with this name."))
        case "group_not_found":
            return ConnectionsFailure(message: String(localized: "This group no longer exists. The list is up to date now."))
        case "session_not_found":
            return ConnectionsFailure(message: String(localized: "This chat is no longer in the project. The list is up to date now."))
        case "not_found":
            return ConnectionsFailure(message: String(localized: "It's already gone. The list is up to date now."))
        case "invalid_skill":
            return ConnectionsFailure(message: String(localized: "This file is not a skill."), detail: detail)
        case "timeout":
            return ConnectionsFailure(message: String(localized: "The server took too long to answer. Try again."))
        case "invalid_params":
            return ConnectionsFailure(message: detail ?? hub.errorDescription ?? String(localized: "Something went wrong."))
        default:
            return ConnectionsFailure(message: hub.errorDescription ?? String(localized: "Something went wrong."))
        }
    }
}
