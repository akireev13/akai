import SwiftUI
import WebKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct BrowserView: View {
    enum Chrome {
        case bar
        case toolbar
    }

    @State private var page: BrowserPage
    private let chrome: Chrome
    private let closeTitle: LocalizedStringKey?
    private let close: () -> Void
    private let onTitle: (String) -> Void

    @State private var addressRequest = 0
    @Environment(\.scenePhase) private var scenePhase

    init(url: URL, callback: String? = nil, onCallback: @escaping (String) -> Void = { _ in }, chrome: Chrome = .bar, closeTitle: LocalizedStringKey? = "Done", close: @escaping () -> Void = {}, onTitle: @escaping (String) -> Void = { _ in }) {
        let page = BrowserPage(start: url, callback: callback)
        page.onCallback = onCallback
        _page = State(initialValue: page)
        self.chrome = chrome
        self.closeTitle = closeTitle
        self.close = close
        self.onTitle = onTitle
    }

    var body: some View {
        VStack(spacing: 0) {
            if chrome == .bar {
                topBar
            }
            ZStack(alignment: .top) {
                content
                if page.isLoading && page.route != nil {
                    ProgressView(value: min(max(page.progress, 0.05), 1))
                        .progressViewStyle(.linear)
                        .tint(Palette.primary)
                        .controlSize(.small)
                        .transition(.opacity)
                        .accessibilityLabel(Text("Loading"))
                }
            }
            .animation(.easeOut(duration: 0.2), value: page.isLoading)
#if os(iOS)
            bottomBar
#endif
        }
        .background(Palette.background.ignoresSafeArea())
#if os(macOS)
        .toolbar {
            if chrome == .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    backButton
                    forwardButton
                }
                ToolbarItem(placement: .principal) {
                    addressField
                        .frame(minWidth: 280, idealWidth: 560, maxWidth: 640)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    shareButton
                    externalButton
                }
            }
        }
        .navigationTitle(page.title.isEmpty ? page.host : page.title)
#endif
        .task {
            if page.route == nil {
                await page.prepare()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                BrowserSession.shared.revive()
            }
        }
        .onChange(of: page.title) { _, title in
            onTitle(title)
        }
        .background {
            Button(action: focusAddress) {
                EmptyView()
            }
            .keyboardShortcut("l", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let route = page.route {
            ZStack {
                BrowserWebView(page: page, store: BrowserSession.shared.store(for: route))
                    .accessibilityIdentifier("browser.web")
                if let failure = page.failure {
                    failureView(message: route == .hub ? String(localized: "This page did not open through your server.") : String(localized: "This page did not open."), detail: failure) {
                        page.reload()
                    }
                }
                if let popup = page.popup {
                    popupView(popup)
                        .transition(.move(edge: .bottom))
                }
            }
            .animation(.easeOut(duration: 0.25), value: page.popup)
        } else if let failure = page.setupFailure {
            failureView(message: String(localized: "The browser could not connect through your server."), detail: failure) {
                page.retrySetup()
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text("Connecting through your server…")
                    .appFont(size: 14)
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func failureView(message: String, detail: String?, retry: @escaping () -> Void) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .appFont(size: 36)
                    .foregroundStyle(Palette.danger)
                    .accessibilityHidden(true)
                Text(verbatim: message)
                    .appFont(size: Metrics.type(17), weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("browser.failure")
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .appFont(size: Metrics.type(13))
                        .foregroundStyle(Palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                VStack(spacing: 10) {
                    Button(action: retry) {
                        failureButton(Text("Try again"), prominent: true)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("browser.retry")
                    if let outside = externalTarget {
                        Button {
                            Browser.openExternally(outside)
                        } label: {
                            failureButton(externalLabel, prominent: false)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("browser.failure.external")
                    }
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)
            .padding(.top, 72)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .transition(.opacity)
    }

    private func failureButton(_ title: Text, prominent: Bool) -> some View {
        title
            .appFont(size: Metrics.type(15), weight: .semibold)
            .foregroundStyle(prominent ? Palette.onPrimary : Palette.text)
            .lineLimit(1)
            .frame(maxWidth: 280)
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .background(Capsule().fill(prominent ? Palette.primary : Palette.control))
            .contentShape(Capsule())
    }

    private var externalTarget: URL? {
        guard let target = page.failedURL ?? page.url, !BrowserBox.isBox(target), let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        if let host = target.host(percentEncoded: false)?.lowercased(), host == "localhost" || host.hasSuffix(".localhost") || host == "127.0.0.1" {
            return nil
        }
        return target
    }

    private func popupView(_ webView: WKWebView) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: webView.url.map(BrowserBox.shown)?.host(percentEncoded: false) ?? "")
                    .appFont(size: 14)
                    .foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(action: page.closePopup) {
                    Image(systemName: "xmark")
                        .appFont(size: 15, weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .padding(10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            Divider()
                .overlay(Palette.border)
            BrowserPopupHost(webView: webView)
        }
        .background(Palette.background)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if let closeTitle {
                Button(action: close) {
                    Text(closeTitle)
                        .appFont(size: 17, weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("browser.close")
            }
#if os(macOS)
            backButton
            forwardButton
#endif
            addressField
#if os(macOS)
            shareButton
            externalButton
#endif
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Palette.container)
        .overlay(alignment: .bottom) {
            Divider()
                .overlay(Palette.border)
        }
    }

#if os(iOS)
    private var bottomBar: some View {
        HStack {
            backButton
            Spacer()
            forwardButton
            Spacer()
            shareButton
            Spacer()
            externalButton
        }
        .padding(.horizontal, 24)
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .background(Palette.container)
        .overlay(alignment: .top) {
            Divider()
                .overlay(Palette.border)
        }
    }
#endif

    private var addressField: some View {
        BrowserAddressBar(page: page, request: addressRequest)
    }

    private var backButton: some View {
        toolButton("chevron.backward", label: Text("Back"), id: "browser.back", enabled: page.canGoBack, action: page.goBack)
            .keyboardShortcut("[", modifiers: .command)
    }

    private var forwardButton: some View {
        toolButton("chevron.forward", label: Text("Forward"), id: "browser.forward", enabled: page.canGoForward, action: page.goForward)
            .keyboardShortcut("]", modifiers: .command)
    }

    @ViewBuilder
    private var shareButton: some View {
        if let url = page.shownURL {
            ShareLink(item: url) {
                toolGlyph("square.and.arrow.up", enabled: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Share"))
            .accessibilityIdentifier("browser.share")
        } else {
            toolGlyph("square.and.arrow.up", enabled: false)
        }
    }

    private var externalButton: some View {
        toolButton(externalIcon, label: externalLabel, id: "browser.external", enabled: page.url != nil && !BrowserBox.isBox(page.url)) {
            if let url = page.shownURL {
                Browser.openExternally(url)
            }
        }
    }

    private func toolButton(_ systemImage: String, label: Text, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            toolGlyph(systemImage, enabled: enabled)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func toolGlyph(_ systemImage: String, enabled: Bool) -> some View {
        Image(systemName: systemImage)
            .appFont(size: glyphSize, weight: .regular)
            .foregroundStyle(enabled ? Palette.text : Palette.tertiaryText)
            .frame(width: glyphFrame, height: glyphFrame)
            .contentShape(Rectangle())
    }

    private func focusAddress() {
        addressRequest += 1
    }

    private var externalIcon: String {
        "safari"
    }

    private var externalLabel: Text {
#if os(iOS)
        Text("Open in Safari")
#else
        Text("Open in Browser")
#endif
    }

#if os(iOS)
    private let glyphSize: CGFloat = 20
    private let glyphFrame: CGFloat = 44
#else
    private let glyphSize: CGFloat = 15
    private let glyphFrame: CGFloat = 28
#endif
}

private struct BrowserAddressBar: View {
    let page: BrowserPage
    let request: Int

    @State private var address = ""
#if os(iOS)
    @FocusState private var editing: Bool
#else
    @State private var editing = false
    @State private var asked = 0
#endif

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: addressRadius, style: .continuous)
                .fill(Palette.control)
                .contentShape(RoundedRectangle(cornerRadius: addressRadius, style: .continuous))
                .onTapGesture(perform: focusAddress)

            field
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(!editing)
                .accessibilityIdentifier("browser.address.field")

            if !editing {
                Button(action: focusAddress) {
                    HStack(spacing: 5) {
                        if page.isSecure {
                            Image(systemName: "lock.fill")
                                .appFont(size: addressSize - 5)
                                .foregroundStyle(Palette.secondaryText)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: page.host)
                            .appFont(size: addressSize)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 34)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: addressRadius, style: .continuous)
                            .fill(Palette.control)
                    )
                }
                .buttonStyle(.plain)
                .allowsHitTesting(false)
                .accessibilityLabel(Text("Address"))
                .accessibilityValue(Text(verbatim: page.shownURL?.absoluteString ?? ""))
                .accessibilityIdentifier("browser.address")

                HStack {
                    Spacer()
                    reloadButton
                }
            }
        }
        .frame(height: addressHeight)
        .frame(maxWidth: .infinity)
        .onAppear(perform: showAddress)
        .onChange(of: page.shownURL) { _, _ in
            if !editing {
                showAddress()
            }
        }
        .onChange(of: editing) { _, now in
            if !now {
                showAddress()
            }
        }
        .onChange(of: request) { _, _ in
            focusAddress()
        }
#if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, field.text == address, !address.isEmpty else { return }
            DispatchQueue.main.async {
                field.selectAll(nil)
            }
        }
#endif
    }

    @ViewBuilder
    private var field: some View {
#if os(iOS)
        TextField("Search or enter website name", text: $address)
            .focused($editing)
            .textFieldStyle(.plain)
            .appFont(size: addressSize)
            .foregroundStyle(Palette.text)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .keyboardType(.webSearch)
            .submitLabel(.go)
            .onSubmit(submit)
#else
        BrowserAddressInput(text: $address, editing: $editing, request: asked, size: addressSize, submit: submit)
#endif
    }

    private var reloadButton: some View {
        Button(action: {
            if page.isLoading {
                page.stop()
            } else {
                page.reload()
            }
        }) {
            Image(systemName: page.isLoading ? "xmark" : "arrow.clockwise")
                .appFont(size: addressSize - 3, weight: .medium)
                .foregroundStyle(Palette.text)
                .frame(width: 32, height: addressHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("r", modifiers: .command)
        .accessibilityLabel(page.isLoading ? Text("Stop") : Text("Reload"))
        .accessibilityIdentifier("browser.reload")
    }

    private func focusAddress() {
        showAddress()
#if os(iOS)
        editing = true
#else
        asked += 1
#endif
    }

    private func showAddress() {
        address = page.shownURL?.absoluteString ?? ""
    }

    private func submit() {
        let text = address
        editing = false
        page.go(to: text)
    }

#if os(iOS)
    private let addressHeight: CGFloat = 38
    private let addressRadius: CGFloat = 12
    private let addressSize: CGFloat = 16
#else
    private let addressHeight: CGFloat = 30
    private let addressRadius: CGFloat = 8
    private let addressSize: CGFloat = 13
#endif
}

#if os(macOS)
private struct BrowserAddressInput: NSViewRepresentable {
    @Binding var text: String
    @Binding var editing: Bool
    let request: Int
    let size: CGFloat
    let submit: () -> Void
    @Environment(\.textScale) private var scale

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> BrowserAddressTextField {
        let field = BrowserAddressTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = String(localized: "Search or enter website name")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityIdentifier("browser.address.field")
        field.delegate = context.coordinator
        let coordinator = context.coordinator
        field.onFocus = { [weak coordinator, weak field] focused in
            guard let coordinator, let field else { return }
            coordinator.focused(focused, field: field)
        }
        coordinator.request = request
        return field
    }

    func updateNSView(_ field: BrowserAddressTextField, context: Context) {
        context.coordinator.parent = self
        field.font = .systemFont(ofSize: (size * scale * 2).rounded() / 2)
        field.textColor = NSColor(Palette.text)
        if field.currentEditor() == nil, field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.request != request {
            context.coordinator.request = request
            DispatchQueue.main.async {
                field.window?.makeFirstResponder(field)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: BrowserAddressInput
        var request = 0

        init(_ parent: BrowserAddressInput) {
            self.parent = parent
        }

        func focused(_ focused: Bool, field: NSTextField) {
            if parent.editing != focused {
                parent.editing = focused
            }
            guard focused else { return }
            DispatchQueue.main.async {
                field.currentEditor()?.selectAll(nil)
            }
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                parent.text = control.stringValue
                parent.submit()
                control.window?.makeFirstResponder(nil)
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }
}

private final class BrowserAddressTextField: NSTextField {
    var onFocus: ((Bool) -> Void)?
    private var observation: NSKeyValueObservation?
    private var focused = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observation = window?.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.check()
            }
        }
        check()
    }

    private func check() {
        let responder = window?.firstResponder
        let now = responder === self || (responder as? NSText)?.delegate === self
        guard now != focused else { return }
        focused = now
        onFocus?(now)
    }
}
#endif
