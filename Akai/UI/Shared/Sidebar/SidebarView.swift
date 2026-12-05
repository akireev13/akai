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

    private var initial: String {
        let name = accountStore.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.first.map { String($0).uppercased() } ?? "A"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
#if os(iOS)
            Text(verbatim: "AK.AI")
                .appFont(size: 24, weight: .semibold, design: .serif)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 14)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .appFont(size: 14)
                    .foregroundStyle(Palette.tertiaryText)
                TextField("Search", text: $searchText)
                    .appFont(size: 15)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.tertiaryText)
                }
                .buttonStyle(.plain)
                .showIf(!searchText.isEmpty)
            }
            .padding(.horizontal, 12)
            .scaledFrame(height: 40)
            .background(Palette.control, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.bottom, 10)
#endif

            Button(action: onNewConversationTap) {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .appFont(size: 13, weight: .bold)
                        .foregroundStyle(Palette.accentText)
                        .scaledFrame(width: 26, height: 26)
                        .background(Circle().fill(Palette.accent))
                    Text("New chat")
                        .appFont(size: 15, weight: .medium)
                        .foregroundStyle(Palette.text)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)

            ScrollView {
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

            Button(action: onSettingsTap) {
                HStack(spacing: 10) {
                    Text(verbatim: initial)
                        .appFont(size: 14, weight: .semibold)
                        .foregroundStyle(Palette.background)
                        .scaledFrame(width: 32, height: 32)
                        .background(Circle().fill(Palette.text))
                    Text(verbatim: accountStore.displayName.isEmpty ? String(localized: "Settings") : accountStore.displayName)
                        .appFont(size: 15, weight: .medium)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "gearshape")
                        .appFont(size: 16)
                        .foregroundStyle(Palette.secondaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityLabel(Text("Settings"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar.ignoresSafeArea())
#if os(macOS)
        .searchable(text: $searchText, placement: .sidebar, prompt: Text("Search"))
        .focusedSceneValue(\.showSettings, $showSettings)
#endif
        .sheet(isPresented: $showSettings) {
            Settings()
        }
    }
}
