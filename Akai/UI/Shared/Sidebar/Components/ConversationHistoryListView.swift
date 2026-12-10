//
//  ConversationHistoryList.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum RecencyStamp {
    static func text(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday")
        }
        if days(from: date, to: now) < 7 {
            return date.formatted(.dateTime.weekday(.wide).locale(AppLanguage.locale)).capitalizedFirst
        }
        return date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
    }

    static func days(from date: Date, to now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

struct SidebarProjects {
    var enabled = false
    var projects: [HubProject] = []
    var openID: String?
    var onOpen: (HubProject) -> () = { _ in }
    var onNew: () -> () = {}
    var onAction: (ProjectAction) -> () = { _ in }
    var onMove: (Conversation) -> () = { _ in }
}

struct ConversationHistoryList: View {
    var selectedConversation: Conversation?
    var conversations: [Conversation]
    var isSearching: Bool = false
    var projects = SidebarProjects()
    var onTap: (_ conversation: Conversation) -> ()
    var onDelete: (_ conversation: Conversation) -> ()
    var onRename: (_ conversation: Conversation, _ title: String) -> ()
    var onTogglePin: (_ conversation: Conversation) -> ()
    var activity: (_ conversation: Conversation) -> ConversationStore.Activity = { _ in .idle }

    @State private var renaming: Conversation?
    @State private var newTitle = ""
    @State private var deleting: Conversation?

    @AppStorage("sidebar.showPinned") private var showPinned = true
    @AppStorage("sidebar.showRecent") private var showRecent = true
    @AppStorage("sidebar.showProjects") private var showProjects = true
    @AppStorage("sidebar.openProjects") private var openProjects = ""

    static let projectChats = 5

    private var projectIDs: Set<String> {
        Set(projects.projects.map(\.id))
    }

    private func inProject(_ conversation: Conversation) -> Bool {
        guard projects.enabled, !isSearching, let id = conversation.projectID else { return false }
        return projectIDs.contains(id)
    }

    private var pinned: [Conversation] {
        conversations.filter { $0.pinned && !inProject($0) }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var recent: [Conversation] {
        conversations.filter { !$0.pinned && !inProject($0) }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var showsProjects: Bool {
        projects.enabled && (!isSearching || !projects.projects.isEmpty)
    }

    private func chats(of project: HubProject) -> [Conversation] {
        conversations.filter { $0.projectID == project.id }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var openIDs: Set<String> {
        Set(openProjects.split(separator: ",").map(String.init))
    }

    private func isOpen(_ project: HubProject) -> Bool {
        openIDs.contains(project.id)
    }

    private func setOpen(_ id: String, _ open: Bool) {
        var ids = openIDs.intersection(projectIDs)
        if open {
            ids.insert(id)
        } else {
            ids.remove(id)
        }
        openProjects = ids.sorted().joined(separator: ",")
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if showsProjects {
                projectsSection
            }

            if conversations.isEmpty && (!isSearching || projects.projects.isEmpty || !projects.enabled) {
                Text(isSearching ? String(localized: "Nothing found") : String(localized: "No chats yet"))
                    .appFont(size: Metrics.sidebar(15))
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
            }

            if !pinned.isEmpty {
                SidebarSectionHeader(title: String(localized: "Pinned"), first: !showsProjects, expanded: $showPinned)
                if showPinned || isSearching {
                    ForEach(pinned, id: \.id) { conversation in
                        row(conversation, group: "pinned")
                    }
                }
            }

            if !recent.isEmpty {
                SidebarSectionHeader(title: String(localized: "Recent"), first: pinned.isEmpty && !showsProjects, expanded: $showRecent)
                if showRecent || isSearching {
                    ForEach(recent, id: \.id) { conversation in
                        row(conversation, group: "recent")
                    }
                }
            }
        }
        .alert(String(localized: "Rename chat"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Title"), text: $newTitle)
            Button("Cancel", role: .cancel) {
                renaming = nil
            }
            Button("Save") {
                if let renaming {
                    onRename(renaming, newTitle)
                }
                renaming = nil
            }
        }
        .confirmationDialog(String(localized: "Delete this chat?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting {
                    onDelete(deleting)
                }
                deleting = nil
            }
            Button("Cancel", role: .cancel) {
                deleting = nil
            }
        } message: {
            Text("It will be deleted on all your devices.")
        }
        .onChange(of: selectedConversation?.projectID) { _, id in
            if let id, !openIDs.contains(id), projectIDs.contains(id) {
                setOpen(id, true)
            }
        }
    }

    @ViewBuilder
    private var projectsSection: some View {
        let list = projects.projects
        SidebarSectionHeader(title: String(localized: "Projects"), first: true, expanded: $showProjects, collapsible: !list.isEmpty && !isSearching) {
            Button(action: projects.onNew) {
                Image(systemName: "plus")
                    .appFont(size: Metrics.sidebar(17), weight: .medium)
                    .foregroundStyle(Palette.secondaryText)
                    .scaledFrame(width: Metrics.control, height: Metrics.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text("New project"))
            .accessibilityLabel(Text("New project"))
            .accessibilityIdentifier("sidebar.projects.new")
        }
        if showProjects || isSearching {
            ForEach(list) { project in
                projectRow(project)
                if isOpen(project) && !isSearching {
                    let all = chats(of: project)
                    let items = shown(of: all)
                    let more = all.count > items.count
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, conversation in
                        row(conversation, group: project.id, guide: !more && index == items.count - 1)
                    }
                    if more {
                        allChatsRow(project, count: all.count)
                    }
                    if !items.isEmpty {
                        Color.clear
                            .frame(height: 8)
                    }
                }
            }
        }
    }

    private func shown(of all: [Conversation]) -> [Conversation] {
        var items = Array(all.prefix(Self.projectChats))
        if let selected = selectedConversation, !items.contains(where: { $0.id == selected.id }), let open = all.first(where: { $0.id == selected.id }) {
            items.append(open)
        }
        return items
    }

    private func allChatsRow(_ project: HubProject, count: Int) -> some View {
        Button(action: { projects.onOpen(project) }) {
            HStack(spacing: 8) {
                Text("All chats")
                    .lineLimit(1)
                    .appFont(size: Metrics.sidebar(17))
                    .foregroundStyle(Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "\(count)")
                    .appFont(size: Metrics.sidebar(15))
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, TextScale.isMac ? 6 : 8)
            .scaledFrame(minHeight: TextScale.isMac ? 0 : Metrics.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle())
        .accessibilityLabel(Text("All chats"))
        .accessibilityValue(Text(verbatim: "\(count)"))
        .accessibilityIdentifier("sidebar.project.all")
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .padding(.leading, ProjectTreeGuide.width)
        .background(alignment: .leading) {
            ProjectTreeGuide(last: true)
                .stroke(Palette.treeGuide, style: StrokeStyle(lineWidth: ProjectTreeGuide.lineWidth, lineCap: .square, lineJoin: .miter))
                .frame(width: ProjectTreeGuide.width)
                .padding(.leading, 8)
                .accessibilityHidden(true)
        }
        .id("all|\(project.id)")
    }

    private func projectRow(_ project: HubProject) -> some View {
        let selected = projects.openID == project.id
        let expandable = !isSearching && !chats(of: project).isEmpty
        let open = isOpen(project)
        return Button(action: { projects.onOpen(project) }) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .appFont(size: Metrics.sidebar(20))
                    .foregroundStyle(selected ? Palette.text : Palette.secondaryText)
                    .scaledFrame(width: Metrics.sidebar(22))
                Text(verbatim: project.displayName)
                    .lineLimit(1)
                    .appFont(size: Metrics.sidebar(17), weight: selected ? .semibold : .regular)
                    .foregroundStyle(selected ? Palette.text : Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if expandable {
                    Color.clear
                        .scaledFrame(width: Metrics.control, height: 1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, TextScale.isMac ? 6 : 2)
            .scaledFrame(minHeight: TextScale.isMac ? 0 : Metrics.type(48))
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.selection)
                }
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(SidebarRowStyle())
        .accessibilityLabel(Text(verbatim: project.displayName))
        .accessibilityIdentifier("sidebar.project")
        .overlay(alignment: .trailing) {
            if expandable {
                Button(action: {
                    Haptics.shared.selection()
                    withAnimation(.easeOut(duration: 0.2)) {
                        setOpen(project.id, !open)
                    }
                }) {
                    Image(systemName: "chevron.right")
                        .appFont(size: Metrics.sidebar(15), weight: .semibold)
                        .foregroundStyle(Palette.secondaryText)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .scaledFrame(width: Metrics.control, height: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
                .help(open ? Text("Hide chats") : Text("Show chats"))
                .accessibilityLabel(Text(verbatim: project.displayName))
                .accessibilityValue(open ? Text("Expanded") : Text("Collapsed"))
                .accessibilityHint(open ? Text("Hide chats") : Text("Show chats"))
                .accessibilityIdentifier("sidebar.project.expand")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .padding(.bottom, 4)
        .contextMenu(menuItems: {
            Button(action: { projects.onAction(.rename(project)) }) {
                Label("Rename", systemImage: "pencil")
            }
            Button(action: { projects.onAction(.describe(project)) }) {
                Label("Edit Description", systemImage: "text.alignleft")
            }
            Divider()
            Button(role: .destructive, action: { projects.onAction(.delete(project)) }) {
                Label("Delete", systemImage: "trash")
            }
        })
        .id("project|\(project.id)|\(project.name)")
    }

    private func row(_ conversation: Conversation, group: String, guide last: Bool? = nil) -> some View {
        let selected = selectedConversation?.id == conversation.id
        let unread = conversation.unread && !selected
        let state = activity(conversation)
        let status: ChatStatus = state == .working ? .working : (unread ? .ready : .idle)
        return Button(action: { onTap(conversation) }) {
            HStack(spacing: 8) {
                if status != .idle {
                    ChatStatusMark(status: status)
                        .transition(.opacity)
                }
                Text(conversation.name)
                    .lineLimit(1)
                    .appFont(size: Metrics.sidebar(17), weight: unread ? .semibold : .regular)
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                switch state {
                case .waiting:
                    Image(systemName: "hand.raised.fill")
                        .appFont(size: Metrics.sidebar(16))
                        .foregroundStyle(Palette.warning)
                        .scaledFrame(width: Metrics.sidebar(16), height: Metrics.sidebar(16))
                        .help(Text("Waiting for your answer"))
                        .transition(.opacity)
                case .background:
                    Image(systemName: "terminal")
                        .appFont(size: Metrics.sidebar(15))
                        .foregroundStyle(Palette.secondaryText)
                        .scaledFrame(width: Metrics.sidebar(16), height: Metrics.sidebar(16))
                        .help(Text("Running in the background"))
                        .transition(.opacity)
                case .queued:
                    Image(systemName: "clock")
                        .appFont(size: Metrics.sidebar(15))
                        .foregroundStyle(Palette.secondaryText)
                        .scaledFrame(width: Metrics.sidebar(16), height: Metrics.sidebar(16))
                        .help(Text("Queued"))
                        .transition(.opacity)
                case .idle, .working:
                    Text(verbatim: RecencyStamp.text(conversation.updatedAt))
                        .appFont(size: Metrics.sidebar(15))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .animation(.easeOut(duration: 0.2), value: state)
            .padding(.horizontal, 16)
            .padding(.vertical, TextScale.isMac ? 6 : 8)
            .scaledFrame(minHeight: TextScale.isMac ? 0 : Metrics.control)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.selection)
                }
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: selectedConversation?.id)
        }
        .buttonStyle(SidebarRowStyle())
        .accessibilityIdentifier("chat-row-\(conversation.id)")
        .accessibilityValue(state == .idle && unread ? Text("Unread") : activityLabel(state))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .contextMenu(menuItems: {
            Button(action: {
                newTitle = conversation.name
                renaming = conversation
            }) {
                Label("Rename", systemImage: "pencil")
            }
            Button(action: { onTogglePin(conversation) }) {
                if conversation.pinned {
                    Label("Unpin", systemImage: "pin.slash")
                } else {
                    Label("Pin", systemImage: "pin")
                }
            }
            if projects.enabled {
                Button(action: { projects.onMove(conversation) }) {
                    Label("Move to Project", systemImage: "folder")
                }
                .accessibilityIdentifier("chat.move")
            }
            Button(role: .destructive, action: { deleting = conversation }) {
                Label("Delete", systemImage: "trash")
            }
        })
        .padding(.leading, last == nil ? 0 : ProjectTreeGuide.width)
        .background(alignment: .leading) {
            if let last {
                ProjectTreeGuide(last: last)
                    .stroke(Palette.treeGuide, style: StrokeStyle(lineWidth: ProjectTreeGuide.lineWidth, lineCap: .square, lineJoin: .miter))
                    .frame(width: ProjectTreeGuide.width)
                    .padding(.leading, 8)
                    .accessibilityHidden(true)
            }
        }
        .id("\(group)|\(conversation.id)|\(conversation.pinned)|\(conversation.name)")
    }
}

private func activityLabel(_ state: ConversationStore.Activity) -> Text {
    switch state {
    case .working:
        return Text("Claude is working")
    case .queued:
        return Text("Queued")
    case .waiting:
        return Text("Waiting for your answer")
    case .background:
        return Text("Running in the background")
    case .idle:
        return Text(verbatim: "")
    }
}

struct SidebarSectionHeader<Trailing: View>: View {
    var title: String
    var first: Bool
    @Binding var expanded: Bool
    var collapsible: Bool
    let trailing: Trailing

    init(title: String, first: Bool, expanded: Binding<Bool>, collapsible: Bool = true, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.first = first
        self._expanded = expanded
        self.collapsible = collapsible
        self.trailing = trailing()
    }

    private var top: CGFloat {
        first ? 16 : 20
    }

    private var hasTrailing: Bool {
        Trailing.self != EmptyView.self
    }

    var body: some View {
        Button(action: {
            Haptics.shared.selection()
            withAnimation(.easeOut(duration: 0.2)) {
                expanded.toggle()
            }
        }) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.down")
                    .appFont(size: Metrics.sidebar(15), weight: .semibold)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .scaledFrame(width: Metrics.sidebar(20))
                    .opacity(collapsible ? 1 : 0)
                Text(verbatim: title)
                    .appFont(size: Metrics.sidebar(15), weight: .semibold)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, hasTrailing ? 8 + Metrics.control + 24 - 16 : 0)
            }
            .foregroundStyle(Palette.sectionHeader)
            .padding(.horizontal, 16)
            .padding(.top, top)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(collapsible)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(collapsible ? (expanded ? Text("Expanded") : Text("Collapsed")) : Text(verbatim: ""))
        .overlay(alignment: .trailing) {
            if hasTrailing {
                trailing
                    .frame(maxHeight: .infinity)
                    .padding(.top, top - 4)
                    .padding(.trailing, 24)
            }
        }
    }
}

extension SidebarSectionHeader where Trailing == EmptyView {
    init(title: String, first: Bool, expanded: Binding<Bool>, collapsible: Bool = true) {
        self.init(title: title, first: first, expanded: expanded, collapsible: collapsible, trailing: { EmptyView() })
    }
}

struct ProjectTreeGuide: Shape {
    static let segment: CGFloat = 15
    static let width: CGFloat = segment * 2
    static let lineWidth: CGFloat = 1.25

    var last: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let x = rect.minX + Self.segment + Self.segment / 2
        let joint = rect.midY
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x, y: joint))
        path.addLine(to: CGPoint(x: rect.maxX, y: joint))
        if !last {
            path.move(to: CGPoint(x: x, y: joint))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        return path
    }
}

private struct SidebarRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.pressed)
                }
            }
    }
}

enum ChatStatus {
    case idle
    case working
    case ready
}

struct ChatStatusMark: View {
    var status: ChatStatus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch status {
        case .working:
            Color.clear
                .scaledFrame(width: Metrics.sidebar(14), height: Metrics.sidebar(14))
                .overlay {
                    PulsingMark(pulsing: !reduceMotion)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .help(Text("Claude is working"))
                .accessibilityHidden(true)
        case .ready:
            Circle()
                .fill(Palette.success)
                .scaledFrame(width: Metrics.sidebar(8), height: Metrics.sidebar(8))
                .accessibilityHidden(true)
        case .idle:
            EmptyView()
        }
    }
}

private enum MarkPulse {
    static let key = "akai.pulse"
    static let duration: CFTimeInterval = 0.6

    static func update(_ layer: CALayer?, pulsing: Bool, attached: Bool) {
        guard let layer else { return }
        guard pulsing else {
            layer.removeAnimation(forKey: key)
            return
        }
        guard attached, layer.animation(forKey: key) == nil else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1.0
        animation.toValue = 0.35
        animation.duration = duration
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        animation.beginTime = now - now.truncatingRemainder(dividingBy: duration * 2)
        layer.add(animation, forKey: key)
    }
}

#if canImport(UIKit)
private final class PulsingImageView: UIImageView {
    var pulsing = false {
        didSet {
            MarkPulse.update(layer, pulsing: pulsing, attached: window != nil)
        }
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        MarkPulse.update(layer, pulsing: pulsing, attached: window != nil)
    }
}

private struct PulsingMark: UIViewRepresentable {
    var pulsing: Bool

    func makeUIView(context: Context) -> PulsingImageView {
        let view = PulsingImageView(image: UIImage(named: "akai-mark"))
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: PulsingImageView, context: Context) {
        view.pulsing = pulsing
    }
}
#elseif canImport(AppKit)
private final class PulsingImageView: NSImageView {
    var pulsing = false {
        didSet {
            MarkPulse.update(layer, pulsing: pulsing, attached: window != nil)
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        MarkPulse.update(layer, pulsing: pulsing, attached: window != nil)
    }
}

private struct PulsingMark: NSViewRepresentable {
    var pulsing: Bool

    func makeNSView(context: Context) -> PulsingImageView {
        let view = PulsingImageView(frame: .zero)
        view.image = NSImage(named: "akai-mark")
        view.imageScaling = .scaleProportionallyUpOrDown
        view.isEditable = false
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: PulsingImageView, context: Context) {
        view.pulsing = pulsing
    }
}
#endif
