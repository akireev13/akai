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
    var onConversationTap: (_ conversation: Conversation) -> ()
    @State var showSettings = false
    @State private var searchText = ""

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

    var body: some View {
        VStack {
#if os(iOS)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(.systemGray))
                TextField("Search", text: $searchText)
                    .appFont(size: 14)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color(.systemGray))
                }
                .buttonStyle(.plain)
                .showIf(!searchText.isEmpty)
            }
            .padding(.horizontal, 12)
            .scaledFrame(height: 36)
            .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.bottom, 8)
#endif

            ScrollView() {
                ConversationHistoryList(
                    selectedConversation: conversationStore.selectedConversation,
                    conversations: filtered,
                    isSearching: !searchText.isEmpty,
                    onTap: onConversationTap,
                    onDelete: { conversation in
                        Task {
                            await conversationStore.delete(conversation)
                        }
                    },
                    onRename: conversationStore.rename,
                    onTogglePin: conversationStore.togglePin
                )
            }
            .scrollIndicators(.never)
            .refreshable {
                await conversationStore.loadConversations()
            }

            Divider()

            SidebarButton(title: String(localized: "Settings"), image: "gearshape.fill", onClick: onSettingsTap)
        }
        .padding()
#if os(macOS)
        .searchable(text: $searchText, placement: .sidebar, prompt: Text("Search"))
        .focusedSceneValue(\.showSettings, $showSettings)
#endif
        .sheet(isPresented: $showSettings) {
            Settings()
        }
    }
}
