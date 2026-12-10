import SwiftUI

struct DevicesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var devices: [HubDevice] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var showAddDevice = false
    @State private var pendingRemoval: HubDevice?
    @State private var removingID: Int?

    var body: some View {
        VStack(spacing: 0) {
#if os(macOS)
            header
#endif

            Form {
                Section {
                    if loading && devices.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }

                    ForEach(devices) { device in
                        row(device)
                    }

                    if let failure {
                        Text(failure)
                            .appFont(size: 14)
                            .foregroundStyle(Color(.systemRed))
                    }
                } header: {
                    Text("Your devices").appFont(.headline)
                } footer: {
                    Text("Every device signed in to your account. Remove the ones you no longer use.")
                }
                .groupedRow()

                Section {
                    Button(action: openAddDevice) {
                        Label("Add a device", systemImage: "plus.circle")
                    }
                } footer: {
                    Text("Shows a QR code and a one-time code for signing in on a new device.")
                }
                .groupedRow()
            }
            .formStyle(.grouped)
#if os(iOS)
            .refreshable {
                await load()
            }
#endif
        }
        .groupedSurface()
        .navigationTitle("Devices")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
#else
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .windowToolbar)
#endif
        .task {
            await load()
        }
        .sheet(isPresented: $showAddDevice, onDismiss: {
            Task {
                await load()
            }
        }) {
            AddDeviceView()
        }
        .confirmationDialog("Remove this device?", isPresented: removalBinding, titleVisibility: .visible, presenting: pendingRemoval) { device in
            Button("Remove", role: .destructive) { remove(device) }
            Button("Cancel", role: .cancel) { }
        } message: { device in
            if device.current {
                Text("This is the device you are using. Removing it signs you out here.")
            } else {
                Text("\(device.name) will be signed out and will need a new code to sign in again.")
            }
        }
    }

#if os(macOS)
    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Settings")
                    }
                    .appFont(size: 16)
                    .foregroundStyle(Color(.label))
                }

                Spacer()
            }

            HStack {
                Spacer()
                Text("Devices")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }
#endif

    private func row(_ device: HubDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: Self.icon(for: device.name))
                .appFont(size: 20)
                .foregroundStyle(Color(.label))
                .frame(width: 30)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .appFont(size: 15, weight: .medium)
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)

                    if device.current {
                        Text("This device")
                            .appFont(size: 11, weight: .semibold)
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                }

                if let details = Self.details(for: device) {
                    Text(details)
                        .appFont(size: 13)
                        .foregroundStyle(Color(.systemGray))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            if removingID == device.id {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            Button(role: .destructive, action: { pendingRemoval = device }) {
                Label("Remove", systemImage: "trash")
            }
        }
#if os(iOS)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: { pendingRemoval = device }) {
                Label("Remove", systemImage: "trash")
            }
            .tint(Color(.systemRed))
        }
#endif
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { pendingRemoval != nil },
            set: { presented in
                if !presented {
                    pendingRemoval = nil
                }
            }
        )
    }

    private func openAddDevice() {
        Haptics.shared.mediumTap()
        showAddDevice = true
    }

    private func load() async {
        guard let client = AccountStore.shared.client else {
            loading = false
            return
        }
        do {
            let list = try await client.devices()
            withAnimation {
                devices = list.sorted { lhs, rhs in
                    if lhs.current != rhs.current {
                        return lhs.current
                    }
                    return Self.activity(of: lhs) > Self.activity(of: rhs)
                }
                failure = nil
            }
        } catch {
            AccountStore.shared.handle(error)
            if !Self.isCancellation(error) {
                withAnimation {
                    failure = error.localizedDescription
                }
            }
        }
        loading = false
    }

    private func remove(_ device: HubDevice) {
        Haptics.shared.mediumTap()
        removingID = device.id
        if device.current {
            Task {
                await AccountStore.shared.signOut()
            }
            return
        }
        guard let client = AccountStore.shared.client else {
            removingID = nil
            return
        }
        Task {
            do {
                try await client.revokeDevice(device.id)
                withAnimation {
                    devices.removeAll { $0.id == device.id }
                    failure = nil
                }
            } catch {
                AccountStore.shared.handle(error)
                withAnimation {
                    failure = error.localizedDescription
                }
            }
            removingID = nil
        }
    }

    static func icon(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("watch") {
            return "applewatch"
        }
        if lower.contains("ipad") {
            return "ipad"
        }
        if lower.contains("iphone") || lower.contains("phone") {
            return "iphone"
        }
        if ["imac", "mac mini", "mac studio", "mac pro", "desktop"].contains(where: { lower.contains($0) }) {
            return "desktopcomputer"
        }
        if ["macbook", "laptop", "mac"].contains(where: { lower.contains($0) }) {
            return "laptopcomputer"
        }
        return "globe"
    }

    private static func activity(of device: HubDevice) -> Date {
        if let date = device.lastSeen {
            return date
        }
        if let date = device.createdAt {
            return date
        }
        return .distantPast
    }

    private static func details(for device: HubDevice) -> String? {
        var parts: [String] = []
        if let date = device.lastSeen ?? device.createdAt {
            let seen = min(date, Date())
            if Date().timeIntervalSince(seen) < 60 {
                parts.append(String(localized: "Active now"))
            } else {
                let relative = seen.formatted(.relative(presentation: .numeric).locale(AppLanguage.locale))
                parts.append(String(localized: "Last active \(relative)"))
            }
        }
        if let via = viaTitle(device.via) {
            parts.append(via)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func viaTitle(_ via: String?) -> String? {
        switch via ?? "" {
        case "google":
            return String(localized: "Google")
        case "invite", "code":
            return String(localized: "Code")
        case "device":
            return String(localized: "Added from another device")
        default:
            return nil
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let error = error as? URLError, error.code == .cancelled {
            return true
        }
        return false
    }
}

struct AddDeviceView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pairing: HubPairCode?
    @State private var loading = true
    @State private var failure: String?
    @State private var expired = false
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 20) {
                    if let pairing {
                        details(pairing)
                    } else if loading {
                        ProgressView()
                            .padding(.top, 80)
                    }

                    if let failure {
                        VStack(spacing: 12) {
                            Text(failure)
                                .appFont(size: 14)
                                .foregroundStyle(Color(.systemRed))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            if pairing == nil && !loading {
                                capsuleButton(title: Text("Try again"), busy: false, action: newCode)
                            }
                        }
                        .padding(.top, pairing == nil ? 60 : 0)
                    }
                }
                .frame(maxWidth: 420)
                .padding()
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            await generate()
        }
        .task(id: pairing?.code) {
            await watchExpiry()
        }
        .groupedSheet()
#if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 600, idealHeight: 660)
#endif
    }

    private var header: some View {
        ZStack {
            HStack {
                Spacer()

                Button(action: { dismiss() }) {
                    Text("Done")
                        .appFont(size: 16)
                        .foregroundStyle(Color(.label))
                }
            }

            HStack {
                Spacer()
                Text("Add a device")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }

    private func details(_ pairing: HubPairCode) -> some View {
        VStack(spacing: 20) {
            Text("On the new device open AK.AI and scan this code, or enter the code")
                .appFont(size: 14)
                .foregroundStyle(Color(.systemGray))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let link = pairing.link {
                QRCodeView(text: link.absoluteString)
                    .frame(width: 240, height: 240)
                    .opacity(expired ? 0.15 : 1)
            }

            VStack(spacing: 12) {
                Text(verbatim: pairing.code)
                    .appFont(size: 34, weight: .medium, design: .monospaced)
                    .foregroundStyle(expired ? Color(.systemGray) : Color(.label))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Button(action: { copy(pairing.code) }) {
                    Group {
                        if copied {
                            Label("Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
                    .appFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.labelCustom)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Palette.control, in: Capsule())
                }
                .buttonStyle(GrowingButton())
                .disabled(expired)
            }
            .padding(15)
            .frame(maxWidth: .infinity)
            .background(Palette.groupedRow, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Palette.border, lineWidth: 1)
            }

            if expired {
                VStack(spacing: 12) {
                    Text("This code has expired.")
                        .appFont(size: 14)
                        .foregroundStyle(Color(.systemGray))

                    capsuleButton(title: Text("New code"), busy: loading, action: newCode)
                }
                .transition(.opacity)
            } else if let expires = pairing.expiresAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Valid until \(expires.formatted(date: .omitted, time: .shortened)) · \(Self.countdown(expires.timeIntervalSince(context.date)))")
                        .appFont(size: 14)
                        .foregroundStyle(Color(.systemGray))
                        .monospacedDigit()
                }
            }
        }
    }

    private func capsuleButton(title: Text, busy: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if busy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.white)
                } else {
                    title
                }
            }
            .appFont(size: 14, weight: .semibold)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: Capsule())
        }
        .buttonStyle(GrowingButton())
        .disabled(busy)
    }

    private func newCode() {
        Haptics.shared.mediumTap()
        Task {
            await generate()
        }
    }

    private func generate() async {
        guard let client = AccountStore.shared.client else {
            failure = HubError.notSignedIn.localizedDescription
            loading = false
            return
        }
        loading = true
        withAnimation {
            failure = nil
        }
        do {
            let result = try await client.pairCode()
            withAnimation {
                pairing = result
                expired = false
                copied = false
            }
        } catch {
            AccountStore.shared.handle(error)
            withAnimation {
                failure = error.localizedDescription
            }
        }
        loading = false
    }

    private func watchExpiry() async {
        guard let expires = pairing?.expiresAt else { return }
        let delay = expires.timeIntervalSinceNow
        if delay > 0 {
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
        }
        withAnimation {
            expired = true
        }
    }

    private func copy(_ code: String) {
        Clipboard.shared.setString(code)
        Haptics.shared.mediumTap()
        withAnimation {
            copied = true
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                copied = false
            }
        }
    }

    private static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

#Preview {
    NavigationStack {
        DevicesView()
    }
}
