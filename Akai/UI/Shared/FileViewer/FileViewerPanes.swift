import SwiftUI
import MarkdownUI
import Splash
#if os(iOS)
import UIKit
import QuickLook
#elseif os(macOS)
import AppKit
#endif

#if os(iOS)
typealias PlatformImage = UIImage
#elseif os(macOS)
typealias PlatformImage = NSImage
#endif

private struct ImageBox: @unchecked Sendable {
    let image: PlatformImage?
}

struct ImagePane: View {
    let url: URL
    @State private var image: PlatformImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                ZoomableImageView(image: image)
            } else if failed {
                Text("Could not open this file.")
                    .appFont(size: Metrics.type(15))
                    .foregroundStyle(Palette.secondaryText)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            let path = url.path
            let loaded = await Task.detached(priority: .userInitiated) { () -> ImageBox in
#if os(iOS)
                guard let picture = UIImage(contentsOfFile: path) else { return ImageBox(image: nil) }
                return ImageBox(image: picture.preparingForDisplay() ?? picture)
#else
                return ImageBox(image: NSImage(contentsOfFile: path))
#endif
            }.value
            image = loaded.image
            failed = loaded.image == nil
        }
    }
}

struct PDFPane: View {
    let url: URL

    var body: some View {
        PDFDocumentView(url: url)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TextDocument: Equatable {
    var text: String
    var truncated: Bool
    var total: Int64
}

enum TextLoader {
    static let limit = 3 * 1024 * 1024
    static let renderLimit = 1024 * 1024

    static func load(_ url: URL) -> TextDocument? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let total = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        guard let data = try? handle.read(upToCount: limit + 1) else {
            return TextDocument(text: "", truncated: false, total: total)
        }
        let truncated = data.count > limit
        let slice = truncated ? data.prefix(limit) : data
        return TextDocument(text: decode(Data(slice), truncated: truncated), truncated: truncated, total: max(total, Int64(data.count)))
    }

    static func decode(_ data: Data, truncated: Bool) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            let even = data.count % 2 == 0 ? data : data.dropLast()
            if let text = String(data: even, encoding: .utf16) {
                return text
            }
        }
        for cut in 0...(truncated ? 3 : 0) where data.count >= cut {
            if let text = String(data: data.dropLast(cut), encoding: .utf8) {
                return text
            }
        }
        if let text = String(data: data, encoding: .windowsCP1251) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }
}

struct TextPane: View {
    let url: URL
    let markdown: Bool
    let monospaced: Bool
    @Environment(\.textScale) private var textScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var document: TextDocument?
    @State private var failed = false
    @State private var raw = false

    private var canRender: Bool {
        markdown && (document?.text.utf8.count ?? 0) <= TextLoader.renderLimit
    }

    private var splashTheme: Splash.Theme {
        colorScheme == .dark ? .wwdc17(withFont: .init(size: 16)) : .sunset(withFont: .init(size: 16))
    }

    var body: some View {
        Group {
            if let document {
                VStack(spacing: 0) {
                    if canRender {
                        Picker("", selection: $raw) {
                            Text("Rendered").tag(false)
                            Text("Raw").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 240)
                        .padding(.vertical, 8)
                    }

                    if document.truncated {
                        Text("Showing the first \(FileKind.sizeText(Int64(TextLoader.limit))) of \(FileKind.sizeText(document.total)).")
                            .appFont(size: Metrics.type(13), weight: .semibold)
                            .foregroundStyle(Palette.secondaryText.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Palette.containerHighest)
                    }

                    if canRender && !raw {
                        ScrollView {
                            Markdown(document.text)
                                .markdownTheme(MarkdownColours.assistant(textScale))
                                .markdownCodeSyntaxHighlighter(.splash(theme: splashTheme))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    } else {
                        TextDocumentView(
                            text: document.text,
                            monospaced: monospaced || markdown,
                            fontSize: ((monospaced || markdown ? Metrics.type(13) : Metrics.type(16)) * textScale).rounded()
                        )
                    }
                }
            } else if failed {
                Text("Could not open this file.")
                    .appFont(size: Metrics.type(15))
                    .foregroundStyle(Palette.secondaryText)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            let source = url
            let loaded = await Task.detached(priority: .userInitiated) {
                TextLoader.load(source)
            }.value
            document = loaded
            failed = loaded == nil
        }
    }
}

struct QuickLookPane: View {
    let url: URL
    let name: String
    let mime: String?
    @State private var previewURL: URL?

    var body: some View {
        Group {
            if let previewURL {
                QuickLookView(url: previewURL)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            let source = url
            let name = name
            let mime = mime
            previewURL = await Task.detached(priority: .userInitiated) {
                FileDownloader.previewCopy(of: source, name: name, mime: mime)
            }.value
        }
    }
}

struct OtherPane: View {
    let file: ChatAttachment
    let url: URL
    var onOpen: (URL) -> Void

    private var canPreview: Bool {
#if os(iOS)
        return QLPreviewController.canPreview(url as NSURL)
#else
        return false
#endif
    }

    var body: some View {
        if canPreview {
            QuickLookPane(url: url, name: file.name, mime: file.mime)
        } else {
            VStack(spacing: 12) {
                Text(verbatim: file.emoji)
                    .appFont(size: Metrics.type(48))

                Text(verbatim: file.name)
                    .appFont(size: Metrics.type(16), weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)

                let subtitle = file.viewerSubtitle
                if !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .appFont(size: Metrics.type(13), weight: .semibold)
                        .foregroundStyle(Palette.secondaryText.opacity(0.7))
                }

                Text("No preview for this file.")
                    .appFont(size: Metrics.type(15))
                    .foregroundStyle(Palette.secondaryText)

                Button(action: { onOpen(url) }) {
                    Text("Open in…")
                }
                .buttonStyle(ViewerCapsuleButtonStyle())
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
