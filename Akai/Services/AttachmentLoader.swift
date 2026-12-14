import Foundation
import SwiftUI
import UniformTypeIdentifiers
import ImageIO
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct LoadedAttachment {
    var data: Data
    var name: String
    var mime: String
}

enum AttachmentLoader {
    static let directImageTypes: Set<String> = ["image/png", "image/jpeg", "image/gif", "image/webp"]
    static let maxImageBytes = 4_500_000
    static let maxImageDimension: CGFloat = 2048
    static let previewDimension: CGFloat = 320

    static func prepared(data: Data, name: String, mime: String) -> LoadedAttachment {
        guard mime.hasPrefix("image/") else {
            return LoadedAttachment(data: data, name: name, mime: mime)
        }
        if directImageTypes.contains(mime), data.count <= maxImageBytes {
            return LoadedAttachment(data: data, name: name, mime: mime)
        }
        guard let jpeg = jpeg(from: data) else {
            return LoadedAttachment(data: data, name: name, mime: mime)
        }
        let base = (name as NSString).deletingPathExtension
        return LoadedAttachment(data: jpeg, name: (base.isEmpty ? "photo" : base) + ".jpg", mime: "image/jpeg")
    }

    static func jpeg(from data: Data, maxPixel: CGFloat = maxImageDimension) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    static func load(providers: [NSItemProvider]) async -> [LoadedAttachment] {
        var result: [LoadedAttachment] = []
        for provider in providers {
            if let item = await load(provider: provider) {
                result.append(item)
            }
        }
        return result
    }

    static func folderURL(from provider: NSItemProvider) async -> URL? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let url = await fileURL(from: provider) else { return nil }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        guard values?.isDirectory == true, values?.isPackage != true else { return nil }
        return url
    }

    static func load(provider: NSItemProvider) async -> LoadedAttachment? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let url = await fileURL(from: provider), let data = try? Data(contentsOf: url) {
                return prepared(data: data, name: url.lastPathComponent, mime: FileTypes.mime(for: url))
            }
        }
        let preferred = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let type = preferred.first(where: { $0.conforms(to: .image) }) ?? preferred.first(where: { $0.conforms(to: .data) }) ?? preferred.first
        guard let type else { return nil }
        guard let data = await data(from: provider, type: type) else { return nil }
        let mime = type.preferredMIMEType ?? "application/octet-stream"
        let ext = type.preferredFilenameExtension ?? "bin"
        let base = provider.suggestedName ?? (type.conforms(to: .image) ? "image" : "file")
        let name = (base as NSString).pathExtension.isEmpty ? "\(base).\(ext)" : base
        return prepared(data: data, name: name, mime: mime)
    }

    static func fileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }

    private static func data(from provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    static func pasteboardItems() -> [LoadedAttachment] {
#if os(iOS)
        let board = UIPasteboard.general
        var items: [LoadedAttachment] = []
        if let urls = board.urls {
            for url in urls where url.isFileURL {
                if let data = try? Data(contentsOf: url) {
                    items.append(prepared(data: data, name: url.lastPathComponent, mime: FileTypes.mime(for: url)))
                }
            }
        }
        if items.isEmpty, let image = board.image, let data = image.pngData() {
            items.append(prepared(data: data, name: FileTypes.photoName(mime: "image/png"), mime: "image/png"))
        }
        return items
#elseif os(macOS)
        let board = NSPasteboard.general
        var items: [LoadedAttachment] = []
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for url in urls {
                if let data = try? Data(contentsOf: url) {
                    items.append(prepared(data: data, name: url.lastPathComponent, mime: FileTypes.mime(for: url)))
                }
            }
        }
        if items.isEmpty {
            if let data = board.data(forType: .png) {
                items.append(prepared(data: data, name: FileTypes.photoName(mime: "image/png"), mime: "image/png"))
            } else if let tiff = board.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                items.append(prepared(data: png, name: FileTypes.photoName(mime: "image/png"), mime: "image/png"))
            }
        }
        return items
#else
        return []
#endif
    }

    static var pasteboardHasAttachments: Bool {
#if os(iOS)
        let board = UIPasteboard.general
        return board.hasImages || (board.urls ?? []).contains(where: \.isFileURL)
#elseif os(macOS)
        let board = NSPasteboard.general
        return board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) || board.data(forType: .png) != nil || board.data(forType: .tiff) != nil
#else
        return false
#endif
    }
}
