import SwiftUI
#if os(iOS)
import UIKit
import QuickLook
#elseif os(macOS)
import AppKit
#endif

struct FileViewerView: View {
    let file: ChatAttachment
    var onClose: () -> Void
    var onHeaderDrag: ((CGFloat) -> Void)? = nil
    var onHeaderDragEnd: ((CGFloat, CGFloat) -> Void)? = nil

    private enum PendingAction {
        case share
        case save
    }

    @State private var transfer = FileTransfer()
    @State private var pending: PendingAction?
    @State private var mediaURL: URL?
#if os(iOS)
    @State private var shareItem: ShareItem?
    @State private var exportItem: ShareItem?
#elseif os(macOS)
    @State private var shareAnchor = SharingAnchorReference()
#endif

    private var kind: FileKind {
        file.kind
    }

    private var horizontalPadding: CGFloat {
#if os(macOS)
        return 16
#else
        return 24
#endif
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Palette.divider.opacity(0.3))
                    .frame(height: 1)
                    .frame(maxWidth: .infinity)
                if kind.isStreamed, transfer.isLoading {
                    FileProgressBar(fraction: transfer.fraction)
                }
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
        .task(id: file.id) {
            guard let remote = file.url else { return }
            if kind.isStreamed {
                mediaURL = FileDownloader.cachedCopy(of: remote, name: file.name, key: file.cacheKey) ?? remote
            } else {
                transfer.load(file)
            }
        }
        .onChange(of: transfer.localURL) { _, local in
            guard let local, let action = pending else { return }
            pending = nil
            perform(action, with: local)
        }
        .onDisappear {
            transfer.cancel()
        }
#if os(iOS)
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $exportItem) { item in
            DocumentExporter(url: item.url) {
                exportItem = nil
            }
            .ignoresSafeArea()
        }
#endif
    }

    private var header: some View {
        VStack(spacing: 0) {
#if os(iOS)
            Capsule()
                .fill(Palette.ink(0.5, 0.5))
                .frame(width: 40, height: 4)
                .padding(.top, 8)
#endif
            HStack(spacing: 8) {
                Text(verbatim: file.emoji)
                    .appFont(size: Metrics.type(22))

                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: file.name)
                        .appFont(size: Metrics.type(16), weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    let subtitle = file.viewerSubtitle
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .appFont(size: Metrics.type(13), weight: .semibold)
                            .foregroundStyle(Palette.secondaryText.opacity(0.7))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                actions
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 8)
        }
        .contentShape(Rectangle())
        .gesture(headerDrag, including: onHeaderDrag == nil ? .subviews : .all)
    }

    private var headerDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                onHeaderDrag?(value.translation.height)
            }
            .onEnded { value in
                onHeaderDragEnd?(value.translation.height, value.velocity.height)
            }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 4) {
            if file.isAvailable {
#if os(iOS)
                ViewerIconButton(systemImage: "square.and.arrow.down", label: "Save to Files") {
                    request(.save)
                }
                ViewerIconButton(systemImage: "square.and.arrow.up", label: "Share") {
                    request(.share)
                }
#elseif os(macOS)
                ViewerIconButton(systemImage: "square.and.arrow.down", label: "Save") {
                    request(.save)
                }
                ViewerIconButton(systemImage: "square.and.arrow.up", label: "Share") {
                    request(.share)
                }
                .background(SharingAnchor(reference: shareAnchor))
#endif
            }
            ViewerIconButton(systemImage: "xmark", label: "Close", color: Palette.secondaryText, action: onClose)
#if os(macOS)
                .keyboardShortcut(.cancelAction)
#endif
        }
    }

    @ViewBuilder
    private var content: some View {
        if !file.isAvailable {
            FileNotice(file: file, message: String(localized: "This file was deleted."))
        } else if kind.isStreamed {
            if let mediaURL {
                if kind == .audio {
                    AudioPlayerPane(file: file, url: mediaURL)
                } else {
                    VideoPlayerPane(url: mediaURL)
                }
            } else {
                ProgressView()
            }
        } else {
            switch transfer.phase {
            case .ready(let local):
                loaded(local)
            case .failed:
                FileNotice(file: file, message: String(localized: "Could not download \(file.name).")) {
                    Button(action: { transfer.retry(file) }) {
                        Text("Try Again")
                    }
                    .buttonStyle(ViewerCapsuleButtonStyle())
                }
            case .idle, .loading:
                FileDownloadCard(file: file, transfer: transfer)
            }
        }
    }

    @ViewBuilder
    private func loaded(_ local: URL) -> some View {
        switch kind {
        case .image:
            ImagePane(url: local)
        case .pdf:
            PDFPane(url: local)
        case .markdown:
            TextPane(url: local, markdown: true, monospaced: true)
        case .text(let code):
            TextPane(url: local, markdown: false, monospaced: code)
        case .quickLook:
            QuickLookPane(url: local, name: file.name, mime: file.mime)
        case .other, .audio, .video:
            OtherPane(file: file, url: local, onOpen: openElsewhere)
        }
    }

    private func request(_ action: PendingAction) {
        if let local = transfer.localURL {
            perform(action, with: local)
            return
        }
        pending = action
        transfer.load(file)
    }

    private func perform(_ action: PendingAction, with local: URL) {
#if os(iOS)
        switch action {
        case .share:
            shareItem = ShareItem(url: local)
        case .save:
            exportItem = ShareItem(url: local)
        }
#elseif os(macOS)
        switch action {
        case .share:
            shareAnchor.show([local])
        case .save:
            FileSaver.save(local, suggestedName: file.name)
        }
#endif
    }

    private func openElsewhere(_ local: URL) {
#if os(iOS)
        shareItem = ShareItem(url: local)
#elseif os(macOS)
        NSWorkspace.shared.open(local)
#endif
    }
}

struct ViewerIconButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    var color: Color = Palette.text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .appFont(size: Metrics.type(17), weight: .medium)
                .foregroundStyle(color)
                .scaledFrame(width: Metrics.type(36), height: Metrics.type(36))
                .modifier(ViewerGlass())
                .scaledFrame(width: Metrics.control, height: Metrics.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}

private struct ViewerGlass: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26, macOS 26, *) {
                content.glassEffect(.regular.interactive(), in: Circle())
            } else {
                content
            }
        }
    }
}

struct ViewerCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .appFont(size: Metrics.type(15), weight: .semibold)
            .foregroundStyle(Palette.onPrimary)
            .padding(.horizontal, 16)
            .scaledFrame(minHeight: Metrics.control)
            .background(Capsule().fill(Palette.primary))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

struct FileProgressBar: View {
    var fraction: Double?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.ink(0.1, 0.1))
                if let fraction {
                    Capsule()
                        .fill(Palette.primary)
                        .frame(width: max(4, proxy.size.width * fraction))
                        .animation(.linear(duration: 0.15), value: fraction)
                }
            }
        }
        .frame(height: 4)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct FileDownloadCard: View {
    let file: ChatAttachment
    var transfer: FileTransfer

    private var progressText: String {
        let done = FileKind.sizeText(transfer.received)
        if let expected = transfer.expected, expected > 0 {
            return String(localized: "\(done) of \(FileKind.sizeText(expected))")
        }
        return transfer.received > 0 ? done : String(localized: "Downloading…")
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: file.emoji)
                .appFont(size: Metrics.type(48))

            Text(verbatim: file.name)
                .appFont(size: Metrics.type(16), weight: .semibold)
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)

            if transfer.isLoading {
                Group {
                    if transfer.fraction != nil {
                        FileProgressBar(fraction: transfer.fraction)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .frame(maxWidth: 240)

                Text(verbatim: progressText)
                    .appFont(size: Metrics.type(13), weight: .semibold)
                    .foregroundStyle(Palette.secondaryText.opacity(0.7))
                    .monospacedDigit()

                Button(action: { transfer.cancel() }) {
                    Text("Cancel")
                        .appFont(size: Metrics.type(15), weight: .semibold)
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 16)
                        .scaledFrame(minHeight: Metrics.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button(action: { transfer.load(file) }) {
                    Text("Download")
                }
                .buttonStyle(ViewerCapsuleButtonStyle())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FileNotice<Actions: View>: View {
    let file: ChatAttachment
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            Text(verbatim: file.emoji)
                .appFont(size: Metrics.type(48))
                .opacity(file.isAvailable ? 1 : 0.5)

            Text(verbatim: message)
                .appFont(size: Metrics.type(15))
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)

            actions()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension FileNotice where Actions == EmptyView {
    init(file: ChatAttachment, message: String) {
        self.init(file: file, message: message, actions: { EmptyView() })
    }
}

#if os(iOS)
struct DocumentExporter: UIViewControllerRepresentable {
    let url: URL
    var onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        context.coordinator.onFinish = onFinish
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish()
        }
    }
}
#endif

#if os(macOS)
final class SharingAnchorReference {
    weak var view: NSView?

    @MainActor
    func show(_ items: [Any]) {
        guard let view else { return }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

struct SharingAnchor: NSViewRepresentable {
    let reference: SharingAnchorReference

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        reference.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        reference.view = view
    }
}
#endif
