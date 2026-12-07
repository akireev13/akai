import SwiftUI
import ImageIO

struct ChatImage: View {
    var file: ChatAttachment
    var size: CGSize
    @Environment(\.displayScale) private var scale
    @State private var loaded: CGImage?
    @State private var failed = false

    private var request: ChatImageRequest? {
        ChatImageRequest(file: file, size: size, scale: scale)
    }

    var body: some View {
        let request = request
        Group {
            if let image = loaded ?? request.flatMap(ChatImageCache.shared.cached) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else if failed || request == nil {
                Image(systemName: "photo")
                    .appFont(size: 22)
                    .foregroundStyle(Palette.tertiaryText)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .task(id: request?.key) {
            guard let request else { return }
            if let cached = ChatImageCache.shared.cached(request) {
                loaded = cached
                return
            }
            let image = await ChatImageCache.shared.load(request)
            guard !Task.isCancelled else { return }
            loaded = image
            failed = image == nil
        }
    }
}

struct ChatImageRequest: Sendable {
    let url: URL
    let name: String
    let fileKey: String?
    let pixels: CGSize

    var key: String {
        "\(fileKey ?? url.absoluteString)@\(Int(pixels.width))x\(Int(pixels.height))"
    }

    init?(file: ChatAttachment, size: CGSize, scale: CGFloat) {
        guard let url = file.url else { return nil }
        self.url = url
        name = file.name
        fileKey = file.cacheKey
        let factor = max(scale, 1)
        pixels = CGSize(width: (size.width * factor).rounded(.up), height: (size.height * factor).rounded(.up))
    }
}

@MainActor
final class ChatImageCache {
    static let shared = ChatImageCache()

    private let images = NSCache<NSString, CGImage>()
    private var loads: [String: Task<CGImage?, Never>] = [:]
    private let decoder = ChatImageDecoder()

    init() {
        images.totalCostLimit = 160 * 1024 * 1024
    }

    func cached(_ request: ChatImageRequest) -> CGImage? {
        images.object(forKey: request.key as NSString)
    }

    func load(_ request: ChatImageRequest) async -> CGImage? {
        let key = request.key
        if let image = images.object(forKey: key as NSString) {
            return image
        }
        if let running = loads[key] {
            return await running.value
        }
        let decoder = decoder
        let task = Task<CGImage?, Never> {
            guard let local = try? await FileDownloader.localCopy(of: request.url, name: request.name, key: request.fileKey) else { return nil }
            return await decoder.decode(local, fitting: request.pixels)
        }
        loads[key] = task
        let image = await task.value
        loads[key] = nil
        if let image {
            images.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
        }
        return image
    }
}

actor ChatImageDecoder {
    private let limit = 2
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func decode(_ url: URL, fitting pixels: CGSize) async -> CGImage? {
        if running >= limit {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            running += 1
        }
        let image = await Task.detached(priority: .userInitiated) {
            Self.thumbnail(url, fitting: pixels)
        }.value
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeLast().resume()
        }
        return image
    }

    nonisolated static func thumbnail(_ url: URL, fitting pixels: CGSize) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        var longest = max(pixels.width, pixels.height)
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
           let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
           width > 0, height > 0 {
            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            let (w, h) = orientation >= 5 ? (height, width) : (width, height)
            let fill = max(pixels.width / w, pixels.height / h)
            longest = min(max(w, h), (max(w, h) * fill).rounded(.up))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(Int(longest), 1),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
