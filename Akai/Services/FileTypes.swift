import Foundation
import UniformTypeIdentifiers

enum FileTypes {
    static func mime(for url: URL) -> String {
        mime(forName: url.lastPathComponent)
    }

    static func mime(forName name: String) -> String {
        let ext = (name as NSString).pathExtension
        if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType {
            return mime
        }
        return "application/octet-stream"
    }

    static func fileExtension(forMime mime: String) -> String {
        UTType(mimeType: mime)?.preferredFilenameExtension ?? "bin"
    }

    static func photoName(mime: String = "image/jpeg") -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "photo-\(formatter.string(from: .now)).\(fileExtension(forMime: mime))"
    }
}
