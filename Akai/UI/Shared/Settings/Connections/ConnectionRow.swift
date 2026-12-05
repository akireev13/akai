import SwiftUI

struct ConnectionRow: View {
    let connection: HubConnection
    var busy: Bool
    var saving = false
    var onConfirm: ((HubConnection.Confirm) -> Void)? = nil
    var onLogin: () -> Void
    var onLogout: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var onForget: ((HubMacSummary) -> Void)? = nil

    private var hasMenu: Bool {
        onLogout != nil || onRemove != nil || (onForget != nil && !connection.macs.isEmpty)
    }

    private var hasMenuItems: Bool {
        guard !busy else { return false }
        return connection.status == .needsAuth || connection.status == .failed || hasMenu
    }

    var body: some View {
        if hasMenuItems {
            row.contextMenu {
                menuItems
            }
        } else {
            row
        }
    }

    private var row: some View {
        VStack(alignment: .leading, spacing: 0) {
            main

            if let confirm = connection.confirm, let onConfirm {
                confirmToggle(confirm, onConfirm)
            }
        }
    }

    private func confirmToggle(_ confirm: HubConnection.Confirm, _ onConfirm: @escaping (HubConnection.Confirm) -> Void) -> some View {
        HStack(spacing: 8) {
            Text("Ask for confirmation")
                .appFont(size: ConnectionsLook.smallSize)
                .foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)

            Toggle(isOn: Binding(get: { confirm == .ask }, set: { onConfirm($0 ? .ask : .never) })) {
                Text("Ask for confirmation")
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Palette.success)
#if os(macOS)
            .controlSize(.small)
#endif
            .disabled(saving || busy)
            .accessibilityHint(Text("When off, Claude makes changes in this service without asking"))
        }
        .padding(.leading, ConnectionsLook.rowInset + ConnectionsLook.glyphBox + ConnectionsLook.glyphGap)
        .padding(.trailing, ConnectionsLook.rowInset)
        .padding(.bottom, ConnectionsLook.rowVertical + 2)
    }

    private var main: some View {
        ConnectionsRowFrame {
            ConnectionsGlyph(systemImage: glyph)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: displayTitle)
                    .appFont(size: ConnectionsLook.titleSize)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(alignment: .center, spacing: 6) {
                    Circle()
                        .fill(Self.color(for: connection.status))
                        .scaledFrame(width: Metrics.type(7), height: Metrics.type(7))
                        .accessibilityHidden(true)

                    Text(subtitle)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if connection.status == .failed, let error = connection.error {
                    Text(verbatim: error)
                        .appFont(size: ConnectionsLook.smallSize)
                        .foregroundStyle(Palette.danger)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            trailing
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if busy {
            ConnectionsPending()
                .padding(.leading, ConnectionsLook.trailingGap)
        } else {
            HStack(spacing: 0) {
                if connection.status == .needsAuth {
                    Button(action: onLogin) {
                        ConnectionsCapsule(title: Text("Log in"))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint(connection.source == .claude ? Text("Opens claude.ai in the browser") : Text("Opens the server's sign-in page"))
                }

                if hasMenu {
                    Menu {
                        menuItems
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
                    .accessibilityLabel(Text("More"))
                }
            }
            .padding(.leading, ConnectionsLook.trailingGap)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        if !busy {
            if connection.status == .needsAuth || connection.status == .failed {
                Button(action: onLogin) {
                    Label("Log in", systemImage: "person.badge.key")
                }
            }

            if let onLogout, connection.status == .connected {
                Button(action: onLogout) {
                    Label("Log out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }

            if let onRemove {
                Button(role: .destructive, action: onRemove) {
                    Label("Remove", systemImage: "trash")
                }
            }

            if let onForget {
                ForEach(connection.macs) { mac in
                    Button(role: .destructive, action: { onForget(mac) }) {
                        Label("Forget \(mac.name)", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var glyph: String {
        switch connection.source {
        case .claude:
            return "puzzlepiece.extension"
        case .own:
            return "server.rack"
        case .mac:
            return connection.macs.count > 1 ? "laptopcomputer.and.laptopcomputer" : "laptopcomputer"
        }
    }

    private var displayTitle: String {
        if connection.source == .mac, connection.macs.count == 1, let mac = connection.macs.first {
            return mac.name
        }
        return connection.title
    }

    private var subtitle: String {
        if connection.source == .mac {
            if connection.macs.count > 1 {
                return connection.macs.map { "\($0.name) — \($0.online ? String(localized: "online") : String(localized: "offline"))" }.joined(separator: ", ")
            }
            return connection.status == .connected ? String(localized: "Online") : String(localized: "Offline")
        }
        let status = Self.title(for: connection.status)
        if let host = connection.host {
            return "\(status) · \(host)"
        }
        if connection.source == .own && connection.transport == "stdio" {
            return "\(status) · \(String(localized: "Local server"))"
        }
        return status
    }

    static func title(for status: HubConnection.Status) -> String {
        switch status {
        case .connected:
            return String(localized: "Connected")
        case .needsAuth:
            return String(localized: "Sign-in needed")
        case .failed:
            return String(localized: "Error")
        case .pending:
            return String(localized: "Connecting…")
        case .offline:
            return String(localized: "Offline")
        case .unknown:
            return String(localized: "Unknown")
        }
    }

    static func color(for status: HubConnection.Status) -> Color {
        switch status {
        case .connected:
            return Palette.success
        case .needsAuth:
            return Palette.warning
        case .failed:
            return Palette.danger
        case .pending, .offline, .unknown:
            return Palette.tertiaryText
        }
    }
}
