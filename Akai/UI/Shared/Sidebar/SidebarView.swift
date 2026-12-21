//
//  SidebarView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct SidebarView: View {
    var conversationStore: ConversationStore
    var accountStore: AccountStore
    var onConversationTap: (_ conversation: Conversation) -> ()
    var onNewConversationTap: () -> ()
    var onProjectTap: (_ project: HubProject) -> () = { _ in }
    var projectStore = ProjectStore.shared
    @State var showSettings = SettingsDemo.opensSettings
    @State private var searchText = ""
    @State private var searching = false
    @State private var showNewProject = false
    @State private var moving: Conversation?
    @State private var projectAction: ProjectAction?
    @FocusState private var searchFocused: Bool

    private func onSettingsTap() {
        showSettings.toggle()
        Haptics.shared.mediumTap()
    }

    private var filtered: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return conversationStore.conversations }
        return conversationStore.conversations.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.preview.localizedCaseInsensitiveContains(query)
        }
    }

    private var sidebarProjects: SidebarProjects {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = projectStore.projects
        return SidebarProjects(
            enabled: projectStore.enabled,
            projects: query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.description.localizedCaseInsensitiveContains(query) },
            openID: conversationStore.showsProject ? conversationStore.draftProjectID : nil,
            onOpen: onProjectTap,
            onNew: { showNewProject = true },
            onAction: { projectAction = $0 },
            onMove: { moving = $0 }
        )
    }

    private var initial: String {
        let name = accountStore.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.first.map { String($0).uppercased() } ?? "A"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)

            ScrollView {
                ConversationHistoryList(
                    selectedConversation: conversationStore.selectedConversation,
                    conversations: filtered,
                    isSearching: !searchText.isEmpty,
                    projects: sidebarProjects,
                    onTap: onConversationTap,
                    onDelete: { conversation in
                        Task {
                            await conversationStore.delete(conversation)
                        }
                    },
                    onRename: conversationStore.rename,
                    onTogglePin: conversationStore.togglePin,
                    activity: conversationStore.activity(for:)
                )
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            .refreshable {
                await conversationStore.loadConversations()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar.ignoresSafeArea())
#if os(macOS)
        .focusedSceneValue(\.showSettings, $showSettings)
#endif
        .sheet(isPresented: $showSettings) {
            Settings()
        }
        .sheet(isPresented: $showNewProject) {
            NewProjectView { project in
                onProjectTap(project)
            }
        }
        .sheet(item: $moving) { conversation in
            MoveToProjectView(conversation: conversation)
        }
        .projectDialogs($projectAction)
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 8) {
            if searching {
                HStack(spacing: 0) {
                    Image(systemName: "magnifyingglass")
                        .appFont(size: Metrics.type(16))
                        .foregroundStyle(Palette.secondaryText)
                        .padding(.trailing, 9)
                    TextField("", text: $searchText, prompt: Text("Search").foregroundStyle(Palette.secondaryText.opacity(0.5)))
                        .appFont(size: Metrics.type(16))
                        .foregroundStyle(Palette.text)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear"))
                    .showIf(!searchText.isEmpty)
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .scaledFrame(height: Metrics.control)
                .chromeSurface(Capsule())

                Button(action: {
                    withAnimation(.easeOut(duration: 0.2)) {
                        searching = false
                        searchText = ""
                    }
                }) {
                    ToolbarGlyph(systemImage: "xmark")
                }
                .buttonStyle(.plain)
                .chromeSurface(Circle())
                .accessibilityLabel(Text("Close"))
            } else {
                Button(action: onSettingsTap) {
                    Text(verbatim: initial)
                        .appFont(size: Metrics.type(36 * 0.4), weight: .semibold)
                        .foregroundStyle(.white)
                        .scaledFrame(width: Metrics.type(36), height: Metrics.type(36))
                        .background(Circle().fill(LinearGradient(colors: [Palette.monogramTop, Palette.monogramBottom], startPoint: .top, endPoint: .bottom)))
                        .scaledFrame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .chromeSurface(Circle())
                .accessibilityLabel(Text("Settings"))

                Spacer(minLength: 8)

                if #available(iOS 26, macOS 26, *) {
                    HStack(spacing: 0) {
                        searchButton
                        newChatButton
                    }
                    .chromeSurface(Capsule())
                } else {
                    searchButton
                        .chromeSurface(Circle())
                    newChatButton
                        .chromeSurface(Circle())
                }
            }
        }
    }

    private var searchButton: some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.2)) {
                searching = true
            }
            searchFocused = true
        }) {
            ToolbarGlyph(systemImage: "magnifyingglass")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Search"))
    }

    private var newChatButton: some View {
        Button(action: onNewConversationTap) {
            ToolbarGlyph(systemImage: "square.and.pencil")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("New chat"))
        .accessibilityIdentifier("sidebar.new-chat")
    }
}
