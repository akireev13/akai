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
    @State private var previewURL: URL?
    @State private var loadingID: String?
    @State private var errorText: String?
#if os(iOS)
    @State private var shareItem: ShareItem?
#endif

    private var images: [ChatAttachment] {
        attachments.filter { $0.isImage && $0.url != nil }
    }

    private var files: [ChatAttachment] {
        attachments.filter { !$0.isImage || $0.url == nil }
    }

    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 8) {
            if !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(images) { image in
                            Button(action: { open(image) }) {
                                thumbnail(image)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { menu(for: image) }
                        }
                    }
                }
                .frame(maxWidth: 520, alignment: trailing ? .trailing : .leading)
            }

            ForEach(files) { file in
                Button(action: { open(file) }) {
                    FileChip(
                        name: file.name,
                        detail: detail(for: file),
                        systemImage: FileChip.icon(forName: file.name, mime: file.mime),
                        isLoading: loadingID == file.id
                    )
                }
                .buttonStyle(.plain)
                .disabled(file.url == nil)
                .contextMenu { menu(for: file) }
            }

            if let errorText {
                Text(errorText)
                    .appFont(size: 12)
                    .foregroundStyle(Color(.systemRed))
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

    private func detail(for file: ChatAttachment) -> String? {
        var parts: [String] = []
        if !file.fileExtension.isEmpty {
            parts.append(file.fileExtension.uppercased())
        }
        if let size = file.size {
            parts.append(FileChip.sizeText(size))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func thumbnail(_ image: ChatAttachment) -> some View {
        AsyncImage(url: image.url) { phase in
            switch phase {
            case .success(let picture):
                picture
                    .resizable()
                    .scaledToFill()
            case .failure:
                Image(systemName: "photo")
                    .appFont(size: 22)
                    .foregroundStyle(Color(.systemGray))
            default:
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(width: 120, height: 120)
        .background(Color.gray5Custom)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
            if loadingID == image.id {
                ProgressView()
                    .controlSize(.small)
            }
        }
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
                let local = try await FileDownloader.localCopy(of: url, name: file.name)
                loadingID = nil
                action(local)
            } catch {
                loadingID = nil
                errorText = String(localized: "Could not download \(file.name).")
            }
        }
    }

    private func open(_ file: ChatAttachment) {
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
