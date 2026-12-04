import SwiftUI
import CryptoKit
#if os(macOS)
import AppKit
#endif

enum FileDownloader {
    static func localCopy(of remote: URL, name: String) async throws -> URL {
        let fileManager = FileManager.default
        guard let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        let directory = caches
            .appendingPathComponent("Files", isDirectory: true)
            .appendingPathComponent(folderName(for: remote), isDirectory: true)
        let destination = directory.appendingPathComponent(sanitizedName(name), isDirectory: false)
        if fileManager.fileExists(atPath: destination.path) {
            return destination
        }

        let (temporary, response) = try await URLSession.shared.download(from: remote)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? fileManager.removeItem(at: temporary)
            throw URLError(
                .badServerResponse,
                userInfo: [NSLocalizedDescriptionKey: HTTPURLResponse.localizedString(forStatusCode: http.statusCode)]
            )
        }

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try fileManager.moveItem(at: temporary, to: destination)
        } catch {
            try? fileManager.removeItem(at: temporary)
            if fileManager.fileExists(atPath: destination.path) {
                return destination
            }
            throw error
        }
        return destination
    }

    private static func folderName(for remote: URL) -> String {
        let digest = SHA256.hash(data: Data(remote.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(16))
    }

    private static func sanitizedName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
            .union(.controlCharacters)
            .union(.newlines)
        var scalars = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            scalars.append(forbidden.contains(scalar) ? "_" : scalar)
        }
        var result = String(scalars).trimmingCharacters(in: .whitespaces)
        while result.hasPrefix(".") {
            result.removeFirst()
        }
        if result.utf8.count > 200 {
            let pathExtension = (result as NSString).pathExtension
            let keptExtension = pathExtension.utf8.count <= 16 ? pathExtension : ""
            var base = keptExtension.isEmpty ? result : (result as NSString).deletingPathExtension
            while !base.isEmpty && base.utf8.count + keptExtension.utf8.count + 1 > 200 {
                base.removeLast()
            }
            result = keptExtension.isEmpty ? base : base + "." + keptExtension
        }
        return result.isEmpty ? "file" : result
    }
}

#if os(macOS)
enum FileSaver {
    @MainActor
    static func save(_ local: URL, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated {
                    FileSaver.finish(response, panel: panel, local: local)
                }
            }
        } else {
            panel.begin { response in
                MainActor.assumeIsolated {
                    FileSaver.finish(response, panel: panel, local: local)
                }
            }
        }
    }

    @MainActor
    private static func finish(_ response: NSApplication.ModalResponse, panel: NSSavePanel, local: URL) {
        guard response == .OK, let destination = panel.url else { return }
        let fileManager = FileManager.default
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: local, to: destination)
        } catch {
            _ = NSAlert(error: error).runModal()
        }
    }
}
#endif

struct FileChip: View {
    let name: String
    let detail: String?
    let systemImage: String
    var isLoading: Bool = false

    var body: some View {
        let layout = FileChipWidthLayout(maxWidth: 260)
        layout {
            HStack(spacing: 10) {
                ZStack {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: 18))
                            .foregroundStyle(Color(.systemGray))
                    }
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.system(size: 14))
                        .foregroundStyle(Color.labelCustom)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(.systemGray))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.gray5Custom, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.gray4Custom.opacity(0.35), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    static func icon(forName name: String, mime: String?) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        let type = (mime ?? "").lowercased()

        if ext == "pdf" || type == "application/pdf" {
            return "doc.richtext"
        }
        if ["csv", "tsv", "xls", "xlsx", "numbers", "ods"].contains(ext)
            || type == "text/csv"
            || type == "text/tab-separated-values"
            || type.contains("spreadsheet")
            || type.contains("ms-excel") {
            return "tablecells"
        }
        if ["txt", "md", "markdown", "rtf", "log"].contains(ext)
            || type == "text/plain"
            || type == "text/markdown"
            || type == "text/rtf" {
            return "doc.text"
        }
        if ["doc", "docx", "pages", "odt"].contains(ext)
            || type == "application/msword"
            || type.contains("wordprocessingml") {
            return "doc"
        }
        if ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "bmp", "tif", "tiff", "svg"].contains(ext)
            || type.hasPrefix("image/") {
            return "photo"
        }
        if ["mp4", "mov", "m4v", "avi", "mkv", "webm"].contains(ext) || type.hasPrefix("video/") {
            return "film"
        }
        if ["mp3", "m4a", "wav", "aac", "flac", "ogg", "opus", "aiff"].contains(ext) || type.hasPrefix("audio/") {
            return "waveform"
        }
        if ["zip", "gz", "tgz", "tar", "rar", "7z", "bz2", "xz"].contains(ext)
            || type.contains("zip")
            || type.contains("compressed")
            || type == "application/x-tar" {
            return "archivebox"
        }
        return "doc"
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct FileChipWidthLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let width = min(proposal.width ?? maxWidth, maxWidth)
        return subview.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        FileChip(
            name: "Quarterly report with a very long file name.pdf",
            detail: "PDF · \(FileChip.sizeText(1_250_000))",
            systemImage: FileChip.icon(forName: "report.pdf", mime: "application/pdf")
        )
        FileChip(name: "notes.md", detail: nil, systemImage: FileChip.icon(forName: "notes.md", mime: nil), isLoading: true)
    }
    .padding()
}
