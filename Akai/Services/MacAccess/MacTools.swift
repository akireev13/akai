#if os(macOS)
import Darwin
import Foundation

struct MacFailure: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    static let outside = MacFailure("denied", "Outside the shared folders")
}

struct MacFolderScope: Sendable {
    let id: String
    let name: String
    let path: String
    let real: String
}

final class MacCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handlers: [() -> Void] = []

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        cancelled = true
        let pending = handlers
        handlers = []
        lock.unlock()
        pending.forEach { $0() }
    }

    func onCancel(_ handler: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        handlers.append(handler)
        lock.unlock()
    }
}

final class MacTools: @unchecked Sendable {
    static let chunkLimit = 4 * 1024 * 1024
    static let treeLimit = 50_000
    static let partSuffix = ".akai-part"

    struct Target {
        let folder: MacFolderScope
        let relative: String
        let real: String

        var path: String {
            relative.isEmpty ? folder.name : folder.name + "/" + relative
        }

        var isRoot: Bool {
            relative.isEmpty
        }
    }

    private struct Upload {
        let temp: String
        var written: Int64
    }

    private let lock = NSLock()
    private var folders: [MacFolderScope] = []
    private var uploads: [String: Upload] = [:]

    func setFolders(_ folders: [MacFolderScope]) {
        lock.lock()
        self.folders = folders
        lock.unlock()
    }

    var scopes: [MacFolderScope] {
        lock.lock()
        defer { lock.unlock() }
        return folders
    }

    func perform(_ tool: String, _ args: [String: Any]) throws -> [String: Any] {
        switch tool {
        case "list":
            return try list(args)
        case "tree":
            return try tree(args)
        case "stat":
            return try stat(args)
        case "read":
            return try read(args)
        case "write":
            return try write(args)
        case "mkdir":
            return try mkdir(args)
        case "move":
            return try move(args)
        case "delete":
            return try delete(args)
        default:
            throw MacFailure("unsupported", "This Mac does not know the tool \(tool)")
        }
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = Darwin.realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func resolve(_ path: String) -> String {
        var parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var tail: [String] = []
        while true {
            let probe = "/" + parts.joined(separator: "/")
            if let real = realPath(probe) {
                var components = real.split(separator: "/").map(String.init)
                for part in tail {
                    if part == "." {
                        continue
                    }
                    if part == ".." {
                        if !components.isEmpty {
                            components.removeLast()
                        }
                        continue
                    }
                    components.append(part)
                }
                return "/" + components.joined(separator: "/")
            }
            guard let last = parts.popLast() else { return path }
            tail.insert(last, at: 0)
        }
    }

    static func inside(_ real: String, _ root: String) -> Bool {
        real == root || real.hasPrefix(root == "/" ? "/" : root + "/")
    }

    func target(_ raw: Any?, key: String = "path") throws -> Target {
        guard let raw = raw as? String, !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw MacFailure("failed", "\(key) is required")
        }
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name: String
        let rest: String
        if let slash = trimmed.firstIndex(of: "/") {
            name = String(trimmed[..<slash])
            rest = String(trimmed[trimmed.index(after: slash)...])
        } else {
            name = trimmed
            rest = ""
        }
        guard let folder = scopes.first(where: { $0.name == name }) else {
            throw MacFailure.outside
        }
        let parts = rest.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.contains("..") || parts.contains(".") {
            throw MacFailure.outside
        }
        let relative = parts.joined(separator: "/")
        let real = relative.isEmpty ? folder.real : Self.resolve(folder.real + "/" + relative)
        guard Self.inside(real, folder.real) else {
            throw MacFailure.outside
        }
        return Target(folder: folder, relative: relative, real: real)
    }

    static func info(_ real: String) -> (dir: Bool, size: Int64, mtime: Double)? {
        var buffer = Darwin.stat()
        guard fstatat(AT_FDCWD, real, &buffer, 0) == 0 else { return nil }
        let dir = (buffer.st_mode & S_IFMT) == S_IFDIR
        let mtime = Double(buffer.st_mtimespec.tv_sec) + Double(buffer.st_mtimespec.tv_nsec) / 1_000_000_000
        return (dir, Int64(buffer.st_size), mtime)
    }

    private static func entry(path: String, real: String, name: String? = nil) -> [String: Any]? {
        guard let info = info(real) else { return nil }
        var item: [String: Any] = ["path": path, "dir": info.dir, "mtime": info.mtime]
        if let name {
            item["name"] = name
        }
        if !info.dir {
            item["size"] = info.size
        }
        return item
    }

    private static func isLink(_ path: String) -> Bool {
        var buffer = Darwin.stat()
        guard lstat(path, &buffer) == 0 else { return false }
        return (buffer.st_mode & S_IFMT) == S_IFLNK
    }

    private func folderTarget(_ args: [String: Any]) throws -> Target {
        let target = try target(args["path"])
        guard let info = Self.info(target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        guard info.dir else {
            throw MacFailure("failed", "\(target.path) is a file")
        }
        return target
    }

    private func list(_ args: [String: Any]) throws -> [String: Any] {
        let target = try folderTarget(args)
        let names = try FileManager.default.contentsOfDirectory(atPath: target.real).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let entries: [[String: Any]] = names.compactMap { name in
            let real = target.real + "/" + name
            if name.hasSuffix(Self.partSuffix) || Self.isLink(real) {
                return nil
            }
            return Self.entry(path: target.path + "/" + name, real: real, name: name)
        }
        return ["entries": entries]
    }

    private func tree(_ args: [String: Any]) throws -> [String: Any] {
        let target = try folderTarget(args)
        let skip = Set((args["skip"] as? [String]) ?? [])
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? Self.treeLimit, 1), Self.treeLimit * 4)
        let base = URL(fileURLWithPath: target.real, isDirectory: true)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else {
            throw MacFailure("failed", "Could not read \(target.path)")
        }
        let basePath = base.path
        var entries: [[String: Any]] = []
        var truncated = false
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true || name.hasSuffix(Self.partSuffix) {
                continue
            }
            let isDirectory = values?.isDirectory ?? false
            if isDirectory && skip.contains(name) {
                enumerator.skipDescendants()
                continue
            }
            if !isDirectory && values?.isRegularFile != true {
                continue
            }
            if entries.count >= limit {
                truncated = true
                break
            }
            let real = url.path
            let relative = real.hasPrefix(basePath + "/") ? String(real.dropFirst(basePath.count + 1)) : name
            if let item = Self.entry(path: target.path + "/" + relative, real: real) {
                entries.append(item)
            }
        }
        return ["entries": entries, "truncated": truncated]
    }

    private func stat(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"])
        guard let item = Self.entry(path: target.path, real: target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        return item
    }

    private func read(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"])
        guard let info = Self.info(target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        guard !info.dir else {
            throw MacFailure("failed", "\(target.path) is a folder")
        }
        let offset = max((args["offset"] as? NSNumber)?.int64Value ?? 0, 0)
        let length = min(max((args["length"] as? NSNumber)?.intValue ?? Self.chunkLimit, 0), Self.chunkLimit)
        guard let handle = FileHandle(forReadingAtPath: target.real) else {
            throw MacFailure("denied", "Could not open \(target.path)")
        }
        defer { try? handle.close() }
        let start = min(offset, info.size)
        try handle.seek(toOffset: UInt64(start))
        let data = length > 0 ? (try handle.read(upToCount: length) ?? Data()) : Data()
        return ["data": data.base64EncodedString(), "size": info.size, "mtime": info.mtime]
    }

    private func write(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"])
        guard !target.isRoot else {
            throw MacFailure("failed", "\(target.path) is a shared folder")
        }
        guard let encoded = args["data"] as? String, let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) else {
            throw MacFailure("failed", "data must be base64")
        }
        guard data.count <= Self.chunkLimit else {
            throw MacFailure("too_large", "A chunk may be at most 4 MiB")
        }
        if let info = Self.info(target.real), info.dir {
            throw MacFailure("exists", "\(target.path) is a folder")
        }
        let offset = max((args["offset"] as? NSNumber)?.int64Value ?? 0, 0)
        let final = (args["final"] as? NSNumber)?.boolValue ?? true
        let truncate = (args["truncate"] as? NSNumber)?.boolValue ?? (offset == 0)
        let mtime = (args["mtime"] as? NSNumber)?.doubleValue

        lock.lock()
        let pending = uploads[target.real]
        lock.unlock()

        if offset == 0 && truncate {
            if let pending {
                unlink(pending.temp)
            }
            let parent = (target.real as NSString).deletingLastPathComponent
            try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            let temp = parent + "/." + (target.real as NSString).lastPathComponent + Self.partSuffix
            guard FileManager.default.createFile(atPath: temp, contents: data) else {
                throw MacFailure("denied", "Could not write in \(target.folder.name)")
            }
            return try advance(target, Upload(temp: temp, written: Int64(data.count)), final: final, mtime: mtime)
        }

        if var upload = pending, upload.written == offset {
            try append(data, to: upload.temp)
            upload.written += Int64(data.count)
            return try advance(target, upload, final: final, mtime: mtime)
        }

        guard pending == nil else {
            throw MacFailure("failed", "The upload of \(target.path) is at \(pending?.written ?? 0) bytes, not \(offset)")
        }
        try writeInPlace(target, data: data, offset: offset, truncate: truncate)
        if final, let mtime {
            setMtime(target.real, mtime)
        }
        guard let info = Self.info(target.real) else {
            throw MacFailure("failed", "\(target.path) is missing after the write")
        }
        return ["size": info.size, "mtime": info.mtime]
    }

    private func append(_ data: Data, to path: String) throws {
        guard !data.isEmpty else { return }
        guard let handle = FileHandle(forWritingAtPath: path) else {
            throw MacFailure("failed", "The upload is gone")
        }
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    private func advance(_ target: Target, _ upload: Upload, final: Bool, mtime: Double?) throws -> [String: Any] {
        guard final else {
            lock.lock()
            uploads[target.real] = upload
            lock.unlock()
            return ["size": upload.written, "mtime": Date().timeIntervalSince1970]
        }
        lock.lock()
        uploads[target.real] = nil
        lock.unlock()
        guard Darwin.rename(upload.temp, target.real) == 0 else {
            let reason = String(cString: strerror(errno))
            unlink(upload.temp)
            throw MacFailure("failed", "Could not replace \(target.path): \(reason)")
        }
        if let mtime {
            setMtime(target.real, mtime)
        }
        guard let info = Self.info(target.real) else {
            throw MacFailure("failed", "\(target.path) is missing after the write")
        }
        return ["size": info.size, "mtime": info.mtime]
    }

    private func writeInPlace(_ target: Target, data: Data, offset: Int64, truncate: Bool) throws {
        let parent = (target.real as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        if Self.info(target.real) == nil {
            guard FileManager.default.createFile(atPath: target.real, contents: nil) else {
                throw MacFailure("denied", "Could not write \(target.path)")
            }
        }
        guard let handle = FileHandle(forWritingAtPath: target.real) else {
            throw MacFailure("denied", "Could not write \(target.path)")
        }
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        try handle.write(contentsOf: data)
        if truncate {
            try handle.truncate(atOffset: UInt64(offset) + UInt64(data.count))
        }
    }

    private func setMtime(_ real: String, _ mtime: Double) {
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: mtime)], ofItemAtPath: real)
    }

    private func mkdir(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"])
        if let info = Self.info(target.real) {
            guard info.dir else {
                throw MacFailure("exists", "\(target.path) is a file")
            }
            return [:]
        }
        try FileManager.default.createDirectory(atPath: target.real, withIntermediateDirectories: true)
        return [:]
    }

    private func move(_ args: [String: Any]) throws -> [String: Any] {
        let from = try target(args["from"], key: "from")
        let to = try target(args["to"], key: "to")
        guard !from.isRoot, !to.isRoot else {
            throw MacFailure("denied", "A shared folder itself cannot be moved or replaced")
        }
        guard Self.info(from.real) != nil else {
            throw MacFailure("not_found", "\(from.path) does not exist")
        }
        guard Self.info(to.real) == nil else {
            throw MacFailure("exists", "\(to.path) already exists")
        }
        let parent = (to.real as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        try FileManager.default.moveItem(atPath: from.real, toPath: to.real)
        return [:]
    }

    private func delete(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"])
        guard !target.isRoot else {
            throw MacFailure("denied", "A shared folder itself cannot be deleted")
        }
        guard Self.info(target.real) != nil || Self.isLink(target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        try FileManager.default.trashItem(at: URL(fileURLWithPath: target.real), resultingItemURL: nil)
        return [:]
    }
}
#endif
