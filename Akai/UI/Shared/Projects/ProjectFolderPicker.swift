import SwiftUI

struct ProjectFolderPicker: View {
    @Environment(\.dismiss) private var dismiss
    var project: HubProject
    var projectStore = ProjectStore.shared

    @State private var loading = true
    @State private var adding: String?
    @State private var failure: ConnectionsFailure?

    private var current: HubProject {
        projectStore.project(project.id) ?? project
    }

    private var macs: [HubMac] {
        projectStore.macs.filter { !$0.folders.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            ProjectSheetBar(title: Text("Mac Folders"), onCancel: { dismiss() })

            ProjectSheetPage {
                if let failure {
                    ProjectFailureCard(failure: failure, onClose: nil)
                }

                if loading && projectStore.macs.isEmpty {
                    ConnectionsSection {
                        ConnectionsRowFrame {
                            ConnectionsTexts(title: Text("Loading your Macs…"))
                            ConnectionsPending()
                                .padding(.leading, ConnectionsLook.trailingGap)
                        }
                    }
                } else if macs.isEmpty {
                    ConnectionsSection {
                        ConnectionsRowFrame {
                            ConnectionsGlyph(systemImage: "laptopcomputer")
                            ConnectionsTexts(title: Text("No shared folders yet"), subtitle: Text("Open AK.AI on your Mac and add a folder there: in this project, or with the folder button in the message field. Then it shows up here."))
                        }
                    }
                } else {
                    ForEach(macs) { mac in
                        ConnectionsSection(title: Text(verbatim: mac.name), footer: mac.online ? nil : Text("This Mac is offline. Claude reaches its folders when AK.AI runs there with access turned on.")) {
                            ProjectMacState(online: mac.online)
                        } content: {
                            ForEach(Array(mac.folders.enumerated()), id: \.element.id) { index, folder in
                                if index > 0 {
                                    ConnectionsSeparator()
                                }
                                row(mac, folder)
                            }
                        }
                    }
                }
            }
        }
        .background(ConnectionsLook.page.ignoresSafeArea())
        .task {
            await load()
        }
#if os(iOS)
        .presentationDetents([.medium, .large])
#endif
#if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 380, idealHeight: 480)
#endif
    }

    private func row(_ mac: HubMac, _ folder: HubMacFolder) -> some View {
        let added = current.folders.contains { $0.mac == mac.id && $0.folder == folder.id }
        return Button(action: { add(mac, folder) }) {
            ConnectionsRowFrame {
                ConnectionsGlyph(systemImage: "folder")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: folder.name)
                        .appFont(size: ConnectionsLook.titleSize)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(verbatim: folder.path)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if adding == mac.id + "/" + folder.id {
                    ConnectionsPending()
                        .padding(.leading, ConnectionsLook.trailingGap)
                } else if added {
                    Image(systemName: "checkmark")
                        .appFont(size: Metrics.type(15), weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .padding(.leading, ConnectionsLook.trailingGap)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(added || adding != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: folder.name))
        .accessibilityValue(added ? Text("Added") : Text(verbatim: folder.path))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("project.folders.pick")
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            try await projectStore.loadMacs()
        } catch {
            withAnimation {
                failure = ProjectFailure.describe(error)
            }
        }
    }

    private func add(_ mac: HubMac, _ folder: HubMacFolder) {
        guard adding == nil else { return }
        Haptics.shared.selection()
        adding = mac.id + "/" + folder.id
        withAnimation {
            failure = nil
        }
        Task {
            do {
                try await projectStore.addFolder(current, mac: mac, folder: folder)
                adding = nil
                dismiss()
            } catch {
                withAnimation {
                    failure = ProjectFailure.describe(error)
                }
                adding = nil
            }
        }
    }
}

struct ProjectMacState: View {
    var online: Bool
    var name: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(online ? Palette.success : Palette.tertiaryText)
                .scaledFrame(width: Metrics.type(7), height: Metrics.type(7))
                .accessibilityHidden(true)
            Group {
                if let name {
                    online ? Text("\(name) · online") : Text("\(name) · offline")
                } else {
                    online ? Text("Online") : Text("Offline")
                }
            }
            .appFont(size: ConnectionsLook.smallSize)
            .foregroundStyle(Palette.secondaryText)
            .lineLimit(1)
            .truncationMode(.middle)
        }
    }
}
