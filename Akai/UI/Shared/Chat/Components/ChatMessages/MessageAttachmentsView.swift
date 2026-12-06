import SwiftUI
import QuickLook
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct MessageAttachmentsView: View {
    var attachments: [ChatAttachment]
    var trailing: Bool = false
    @Environment(\.fileViewer) private var fileViewer
    @State private var previewURL: URL?
    @State private var loadingID: String?
    @State private var errorText: String?
#if os(iOS)
    @State private var shareItem: ShareItem?
#endif

    private var images: [ChatAttachment] {
        attachments.filter { $0.isImage && $0.isAvailable }
    }

    private var files: [ChatAttachment] {
        attachments.filter { !$0.isImage || !$0.isAvailable }
    }

    private var flow: AttachmentFlow {
        AttachmentFlow(spacing: trailing ? 4 : 8, maxItemWidth: trailing ? 280 : 300, trailing: trailing)
    }

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 8) {
            if !images.isEmpty {
                imageStrip
            }

            if !files.isEmpty {
                flow {
                    ForEach(files) { file in
                        Button(action: { open(file) }) {
                            FileCard(file: file, isLoading: loadingID == file.id)
                        }
                        .buttonStyle(.plain)
                        .disabled(!file.isAvailable && !file.isMacFolder)
                        .contextMenu {
                            if file.isAvailable {
                                menu(for: file)
                            }
                        }
                    }
                }
            }

            if let errorText {
                Text(errorText)
                    .appFont(size: 12)
                    .foregroundStyle(Palette.danger)
            }
        }
        .quickLookPreview($previewURL)
#if os(iOS)
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
                .presentationDetents([.medium, .large])
        }
#endif
    }

    private var singleLimit: CGSize {
        trailing ? CGSize(width: 280, height: 350) : CGSize(width: 500, height: 400)
    }

    private var tileSize: CGSize {
        switch (trailing, images.count) {
        case (true, 2): CGSize(width: 135, height: 180)
        case (true, 3): CGSize(width: 135, height: 135)
        case (true, _): CGSize(width: 90, height: 90)
        case (false, 2): CGSize(width: 245, height: 245)
        case (false, _): CGSize(width: 160, height: 160)
        }
    }

    @ViewBuilder
    private var imageStrip: some View {
        if images.count == 1, let image = images.first {
            Button(action: { open(image) }) {
                singleImage(image)
            }
            .buttonStyle(.plain)
            .contextMenu { menu(for: image) }
        } else {
            let size = tileSize
            AttachmentFlow(spacing: trailing ? 4 : 8, maxItemWidth: .infinity, trailing: trailing) {
                ForEach(images) { image in
                    Button(action: { open(image) }) {
                        thumbnail(image, size: size)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { menu(for: image) }
                    .padding(.vertical, trailing ? 0 : 8)
                }
            }
            .frame(maxWidth: trailing ? 280 : .infinity, alignment: trailing ? .trailing : .leading)
        }
    }

    private func singleImage(_ image: ChatAttachment) -> some View {
        Color.clear
            .frame(maxWidth: singleLimit.width)
            .frame(height: singleLimit.height)
            .overlay {
                AsyncImage(url: image.url) { phase in
                    switch phase {
                    case .success(let picture):
                        picture
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Image(systemName: "photo")
                            .appFont(size: 22)
                            .foregroundStyle(Palette.tertiaryText)
                    default:
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .background(Palette.containerHighest)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                if loadingID == image.id {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.vertical, trailing ? 0 : 8)
    }

    private func thumbnail(_ image: ChatAttachment, size: CGSize) -> some View {
        AsyncImage(url: image.url) { phase in
            switch phase {
            case .success(let picture):
                picture
                    .resizable()
                    .scaledToFill()
            case .failure:
                Image(systemName: "photo")
                    .appFont(size: 22)
                    .foregroundStyle(Palette.tertiaryText)
            default:
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Palette.containerHighest)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if loadingID == image.id {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func menu(for file: ChatAttachment) -> some View {
        Button(action: { open(file) }) {
            Label("Open", systemImage: "eye")
        }
#if os(iOS)
        Button(action: { share(file) }) {
            Label("Share or Save", systemImage: "square.and.arrow.up")
        }
#elseif os(macOS)
        Button(action: { save(file) }) {
            Label("Save As…", systemImage: "square.and.arrow.down")
        }
        Button(action: { openExternally(file) }) {
            Label("Open in Default App", systemImage: "arrow.up.forward.app")
        }
#endif
        if let url = file.url {
            Button(action: { Clipboard.shared.setString(url.absoluteString) }) {
                Label("Copy Link", systemImage: "link")
            }
        }
    }

    private func download(_ file: ChatAttachment, then action: @escaping @MainActor (URL) -> Void) {
        guard let url = file.url, loadingID == nil else { return }
        loadingID = file.id
        errorText = nil
        Task { @MainActor in
            do {
                let local = try await FileDownloader.localCopy(of: url, name: file.name, key: file.cacheKey)
                loadingID = nil
                action(local)
            } catch {
                loadingID = nil
                errorText = String(localized: "Could not download \(file.name).")
            }
        }
    }

    private func open(_ file: ChatAttachment) {
#if os(macOS)
        if file.isMacFolder, let path = file.path, FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            return
        }
#endif
        guard file.isAvailable else { return }
        if let fileViewer {
            fileViewer.open(file)
            return
        }
        download(file) { local in
            previewURL = FileDownloader.previewCopy(of: local, name: file.name, mime: file.mime)
        }
    }

#if os(iOS)
    private func share(_ file: ChatAttachment) {
        download(file) { local in
            shareItem = ShareItem(url: local)
        }
    }
#endif

#if os(macOS)
    private func save(_ file: ChatAttachment) {
        download(file) { local in
            FileSaver.save(local, suggestedName: file.name)
        }
    }

    private func openExternally(_ file: ChatAttachment) {
        download(file) { local in
            NSWorkspace.shared.open(FileDownloader.previewCopy(of: local, name: file.name, mime: file.mime))
        }
    }
#endif
}

#if os(iOS)
struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
