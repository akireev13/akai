import SwiftUI
import CryptoKit
#if os(macOS)
import AppKit
#endif

enum FileDownloader {
    static let cacheLimit: Int64 = 500 * 1024 * 1024

    static var cacheRoot: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Files", isDirectory: true)
    }

    static func cacheLocation(for remote: URL, name: String, key: String? = nil) -> URL? {
        cacheRoot?
            .appendingPathComponent(folderName(for: key ?? remote.absoluteString), isDirectory: true)
            .appendingPathComponent(sanitizedName(name), isDirectory: false)
    }

    static func cachedCopy(of remote: URL, name: String, key: String? = nil) -> URL? {
        guard let destination = cacheLocation(for: remote, name: name, key: key),
              FileManager.default.fileExists(atPath: destination.path) else { return nil }
        touch(destination.deletingLastPathComponent())
        return destination
    }

    static func localCopy(of remote: URL, name: String, key: String? = nil) async throws -> URL {
        if let cached = cachedCopy(of: remote, name: name, key: key) {
            return cached
        }
        let (temporary, response) = try await URLSession.shared.download(from: remote)
        return try store(temporary, response: response, for: remote, name: name, key: key)
    }

    static func store(_ temporary: URL, response: URLResponse?, for remote: URL, name: String, key: String? = nil) throws -> URL {
        let fileManager = FileManager.default
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? fileManager.removeItem(at: temporary)
            throw URLError(
                .badServerResponse,
                userInfo: [NSLocalizedDescriptionKey: HTTPURLResponse.localizedString(forStatusCode: http.statusCode)]
            )
        }
        guard let destination = cacheLocation(for: remote, name: name, key: key) else {
            try? fileManager.removeItem(at: temporary)
            throw CocoaError(.fileNoSuchFile)
        }
        let directory = destination.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: temporary, to: destination)
        } catch {
            try? fileManager.removeItem(at: temporary)
            if fileManager.fileExists(atPath: destination.path) {
                return destination
            }
            throw error
        }
        touch(directory)
        trimCache(keeping: directory)
        return destination
    }

    static func touch(_ directory: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: directory.path)
    }

    private static let held = HeldFolders()

    static func hold(_ local: URL) {
        held.add(local.deletingLastPathComponent().standardizedFileURL.path)
    }

    static func release(_ local: URL) {
        held.remove(local.deletingLastPathComponent().standardizedFileURL.path)
    }

    static func trimCache(keeping kept: URL? = nil) {
        let fileManager = FileManager.default
        guard let root = cacheRoot,
              let folders = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return }
        var entries: [(url: URL, date: Date, size: Int64)] = []
        var total: Int64 = 0
        for folder in folders {
            let size = directorySize(folder)
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            entries.append((folder, date, size))
            total += size
        }
        guard total > cacheLimit else { return }
        var keptPaths = held.paths
        if let kept {
            keptPaths.insert(kept.standardizedFileURL.path)
        }
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            if total <= cacheLimit {
                break
            }
            if keptPaths.contains(entry.url.standardizedFileURL.path) {
                continue
            }
            if (try? fileManager.removeItem(at: entry.url)) != nil {
                total -= entry.size
            }
        }
    }

    private static func directorySize(_ directory: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    static func previewCopy(of local: URL, name: String, mime: String?) -> URL {
        guard isText(name: name, mime: mime), let data = try? Data(contentsOf: local), data.count <= 20_000_000 else {
            return local
        }
        let bom = Data([0xEF, 0xBB, 0xBF])
        if data.starts(with: bom) || data.starts(with: Data([0xFF, 0xFE])) || data.starts(with: Data([0xFE, 0xFF])) {
            return local
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251)
        guard let text else { return local }
        let directory = local.deletingLastPathComponent().appendingPathComponent("Preview", isDirectory: true)
        let destination = directory.appendingPathComponent(local.lastPathComponent, isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try (bom + Data(text.utf8)).write(to: destination, options: .atomic)
            return destination
        } catch {
            return local
        }
    }

    static func isText(name: String, mime: String?) -> Bool {
        if let mime = mime?.lowercased() {
            if mime.hasPrefix("text/") {
                return true
            }
            if ["application/json", "application/xml", "application/x-yaml", "application/yaml", "application/javascript", "application/x-sh"].contains(mime) {
                return true
            }
        }
        let textExtensions: Set<String> = [
            "txt", "text", "md", "markdown", "csv", "tsv", "json", "xml", "yaml", "yml", "log", "ini", "conf", "cfg", "toml",
            "html", "htm", "css", "js", "ts", "swift", "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "sh", "sql", "srt", "vtt",
        ]
        return textExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    private static func folderName(for key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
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

private final class HeldFolders: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    var paths: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(counts.keys)
    }

    func add(_ path: String) {
        lock.lock()
        defer { lock.unlock() }
        counts[path, default: 0] += 1
    }

    func remove(_ path: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let count = counts[path] else { return }
        if count <= 1 {
            counts[path] = nil
        } else {
            counts[path] = count - 1
        }
    }
}

#if os(macOS)
enum FileSaver {
    @MainActor
    static func save(_ local: URL, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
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
    var label: String?

    private var badge: String {
        if let label {
            return label
        }
        let ext = (name as NSString).pathExtension.uppercased()
        return ext.isEmpty ? String(localized: "FILE") : String(ext.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: systemImage)
                        .appFont(size: 10)
                }
                Text(verbatim: badge)
                    .appFont(size: 10, weight: .semibold)
            }
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Palette.border, lineWidth: 1))

            Spacer(minLength: 0)

            Text(verbatim: name)
                .appFont(size: 13)
                .foregroundStyle(Palette.text)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)

            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .appFont(size: 11)
                    .foregroundStyle(Palette.tertiaryText)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .scaledFrame(width: 124, height: 108)
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Palette.border, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func displayPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        let user = "/Users/" + NSUserName()
        for base in [user, home] where path == base || path.hasPrefix(base + "/") {
            return "~" + path.dropFirst(base.count)
        }
        return path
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
