import Foundation

enum FileKind: Equatable {
    case image
    case pdf
    case audio
    case video
    case markdown
    case text(code: Bool)
    case quickLook
    case other

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "heif", "bmp", "tif", "tiff"]
    private static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "aac", "aif", "aiff", "caf", "flac"]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]
    private static let plainExtensions: Set<String> = ["txt", "text"]
    private static let codeExtensions: Set<String> = [
        "json", "jsonl", "xml", "yaml", "yml", "toml", "ini", "conf", "cfg", "env", "log", "csv", "tsv",
        "css", "scss", "js", "mjs", "jsx", "ts", "tsx", "swift", "py", "rb", "go", "rs", "java", "kt", "kts",
        "c", "h", "m", "mm", "cpp", "cc", "hpp", "cs", "php", "sh", "bash", "zsh", "fish", "ps1", "sql",
        "dart", "lua", "pl", "r", "scala", "gradle", "diff", "patch", "srt", "vtt", "tex", "proto", "graphql",
    ]
    private static let quickLookExtensions: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "rtfd",
        "html", "htm", "svg", "gif", "usdz", "reality",
    ]
    private static let imageTypes: Set<String> = ["image/png", "image/jpeg", "image/webp", "image/heic", "image/heif", "image/bmp", "image/tiff"]
    private static let audioTypes: Set<String> = [
        "audio/mpeg", "audio/mp3", "audio/mp4", "audio/m4a", "audio/x-m4a", "audio/wav", "audio/x-wav", "audio/wave",
        "audio/aac", "audio/x-aac", "audio/aiff", "audio/x-aiff", "audio/flac", "audio/x-flac",
    ]
    private static let videoTypes: Set<String> = ["video/mp4", "video/quicktime", "video/x-m4v"]
    private static let quickLookTypes: Set<String> = ["text/html", "image/gif", "image/svg+xml", "application/rtf", "text/rtf"]

    static func of(name: String, mime: String?) -> FileKind {
        let ext = (name as NSString).pathExtension.lowercased()
        let type = (mime ?? "").lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if ext == "pdf" || type == "application/pdf" {
            return .pdf
        }
        if markdownExtensions.contains(ext) || type == "text/markdown" {
            return .markdown
        }
        if quickLookExtensions.contains(ext) {
            return .quickLook
        }
        if imageExtensions.contains(ext) {
            return .image
        }
        if audioExtensions.contains(ext) {
            return .audio
        }
        if videoExtensions.contains(ext) {
            return .video
        }
        if codeExtensions.contains(ext) {
            return .text(code: true)
        }
        if plainExtensions.contains(ext) {
            return .text(code: false)
        }
        if quickLookTypes.contains(type) || type.contains("officedocument") || type.contains("msword") || type.contains("ms-excel") || type.contains("ms-powerpoint") {
            return .quickLook
        }
        if imageTypes.contains(type) {
            return .image
        }
        if audioTypes.contains(type) {
            return .audio
        }
        if videoTypes.contains(type) {
            return .video
        }
        if FileDownloader.isText(name: name, mime: mime) {
            return .text(code: type != "text/plain")
        }
        return .other
    }

    static func emoji(forName name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if ["pdf", "doc", "docx", "txt", "md", "rtf", "pages", "odt"].contains(ext) {
            return "📄"
        }
        if ["xls", "xlsx", "csv", "tsv", "numbers", "ods", "ppt", "pptx", "key", "odp"].contains(ext) {
            return "📊"
        }
        if ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff", "svg"].contains(ext) {
            return "🖼️"
        }
        if ["js", "ts", "py", "dart", "java", "cpp", "c", "h", "swift", "kt", "go", "rs", "rb", "sh", "sql"].contains(ext) {
            return "💻"
        }
        if ["html", "htm", "css", "json", "xml", "yaml", "yml"].contains(ext) {
            return "🌐"
        }
        if ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"].contains(ext) {
            return "📦"
        }
        if ["mp3", "wav", "flac", "m4a", "aac", "aif", "aiff", "ogg", "opus"].contains(ext) {
            return "🎵"
        }
        if ["mp4", "avi", "mov", "mkv", "m4v", "webm"].contains(ext) {
            return "🎬"
        }
        return "📎"
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary)
    }
}

extension ChatAttachment {
    var kind: FileKind {
        FileKind.of(name: name, mime: mime)
    }

    var emoji: String {
        isMacFolder ? "📁" : FileKind.emoji(forName: name)
    }

    var cardMeta: String {
        if isMacFolder {
            return [String(localized: "Folder"), macName].compactMap { $0 }.joined(separator: " • ")
        }
        var parts: [String] = []
        if !fileExtension.isEmpty {
            parts.append("." + fileExtension.uppercased())
        }
        if isDeleted {
            parts.append(String(localized: "File deleted"))
        } else if let size {
            parts.append(FileKind.sizeText(size))
        }
        return parts.joined(separator: " • ")
    }

    var viewerSubtitle: String {
        var parts: [String] = []
        if !fileExtension.isEmpty {
            parts.append(fileExtension.uppercased())
        } else if let mime, !mime.isEmpty {
            parts.append(mime)
        }
        if let size {
            parts.append(FileKind.sizeText(size))
        }
        return parts.joined(separator: " · ")
    }
}
