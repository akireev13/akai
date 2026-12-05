#if os(macOS)
import CryptoKit
import Darwin
import Foundation

struct MacFailure: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }
}

struct MacFolderScope: Sendable {
    let id: String
    let name: String
    let path: String
    let real: String
    let write: Bool
}

final class MacFiles: @unchecked Sendable {
    static let chunkLimit = 4 * 1024 * 1024
    static let listLimit = 5000
    static let listMaximum = 50000

    private struct Upload {
        let temp: URL
        var written: Int64
    }

    private struct Target {
        let path: String
        let real: String
        let folder: MacFolderScope

        var isRoot: Bool {
            real == folder.real
        }
    }

    private let lock = NSLock()
    private var folders: [MacFolderScope] = []
    private var uploads: [String: Upload] = [:]
    private var hashes: [String: (size: Int64, mtime: Double, sha: String)] = [:]

    func setFolders(_ folders: [MacFolderScope]) {
        lock.lock()
        self.folders = folders.sorted { $0.real.count > $1.real.count }
        lock.unlock()
    }

    func perform(_ op: String, _ args: [String: Any]) throws -> [String: Any] {
        switch op {
        case "fs.list":
            return try list(args)
        case "fs.stat":
            return try stat(args)
        case "fs.read":
            return try read(args)
        case "fs.write":
            return try write(args)
        case "fs.mkdir":
            return try mkdir(args)
        case "fs.move":
            return try move(args)
        case "fs.delete":
            return try delete(args)
        default:
            throw MacFailure("unsupported", "This Mac does not know \(op).")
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
                    if part == "." || part.isEmpty {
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

    private func scopes() -> [MacFolderScope] {
        lock.lock()
        defer { lock.unlock() }
        return folders
    }

    private func target(_ raw: Any?, write: Bool, key: String = "path") throws -> Target {
        guard let raw = raw as? String, raw.hasPrefix("/") else {
            throw MacFailure("failed", "\(key) must be an absolute path")
        }
        var path = URL(fileURLWithPath: raw).standardizedFileURL.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        let real = Self.resolve(raw)
        guard let folder = scopes().first(where: { real == $0.real || real.hasPrefix($0.real == "/" ? "/" : $0.real + "/") }) else {
            throw MacFailure("denied", "Outside the folders Claude may use")
        }
        if write && !folder.write {
            throw MacFailure("denied", "The folder \(folder.name) is read-only for Claude")
        }
        return Target(path: path, real: real, folder: folder)
    }

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    private static func bool(_ value: Any?) -> Bool? {
        (value as? NSNumber)?.boolValue
    }

    private static func info(_ real: String) -> (dir: Bool, size: Int64, mtime: Double)? {
        var buffer = Darwin.stat()
        guard Darwin.stat(real, &buffer) == 0 else { return nil }
        let dir = (buffer.st_mode & S_IFMT) == S_IFDIR
        let mtime = Double(buffer.st_mtimespec.tv_sec) + Double(buffer.st_mtimespec.tv_nsec) / 1_000_000_000
        return (dir, Int64(buffer.st_size), mtime)
    }

    private func sha256(_ real: String, size: Int64, mtime: Double) -> String? {
        lock.lock()
        if let cached = hashes[real], cached.size == size, cached.mtime == mtime {
            lock.unlock()
            return cached.sha
        }
        lock.unlock()
        guard let handle = FileHandle(forReadingAtPath: real) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try? handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let sha = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        lock.lock()
        if hashes.count > 50_000 {
            hashes.removeAll()
        }
        hashes[real] = (size, mtime, sha)
        lock.unlock()
        return sha
    }

    private func entry(path: String, real: String, hash: Bool) -> [String: Any]? {
        guard let info = Self.info(real) else { return nil }
        var item: [String: Any] = ["path": path, "dir": info.dir, "mtime": info.mtime]
        if !info.dir {
            item["size"] = info.size
            if hash, let sha = sha256(real, size: info.size, mtime: info.mtime) {
                item["sha256"] = sha
            }
        }
        return item
    }

    private func list(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: false)
        guard let info = Self.info(target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        guard info.dir else {
            throw MacFailure("not_a_folder", "\(target.path) is a file")
        }
        let depth = max(Self.int(args["depth"]) ?? 1, 0)
        let hidden = Self.bool(args["hidden"]) ?? false
        let skip = Set((args["skip"] as? [String]) ?? [])
        let hash = Self.bool(args["hash"]) ?? false
        let limit = min(max(Self.int(args["limit"]) ?? Self.listLimit, 1), Self.listMaximum)
        let base = URL(fileURLWithPath: target.real, isDirectory: true)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
        var options: FileManager.DirectoryEnumerationOptions = []
        if depth == 1 {
            options.insert(.skipsSubdirectoryDescendants)
        }
        guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys, options: options, errorHandler: { _, _ in true }) else {
            throw MacFailure("failed", "Could not read \(target.path)")
        }
        let basePath = base.path
        var entries: [[String: Any]] = []
        var truncated = false
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true {
                continue
            }
            let isDirectory = values?.isDirectory ?? false
            if !hidden && name.hasPrefix(".") {
                if isDirectory {
                    enumerator.skipDescendants()
                }
                continue
            }
            if isDirectory && (skip.contains(name) || (depth > 1 && enumerator.level >= depth)) {
                enumerator.skipDescendants()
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
            let path = target.path == "/" ? "/" + relative : target.path + "/" + relative
            if let item = entry(path: path, real: real, hash: hash) {
                entries.append(item)
            }
        }
        return ["entries": entries, "truncated": truncated]
    }

    private func stat(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: false)
        guard let item = entry(path: target.path, real: target.real, hash: Self.bool(args["hash"]) ?? false) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        return item
    }

    private func read(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: false)
        guard let info = Self.info(target.real) else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        guard !info.dir else {
            throw MacFailure("not_a_file", "\(target.path) is a folder")
        }
        let offset = max(Int64((args["offset"] as? NSNumber)?.int64Value ?? 0), 0)
        let length = min(max(Self.int(args["length"]) ?? Self.chunkLimit, 0), Self.chunkLimit)
        guard let handle = FileHandle(forReadingAtPath: target.real) else {
            throw MacFailure("failed", "Could not open \(target.path)")
        }
        defer { try? handle.close() }
        let start = min(offset, info.size)
        try handle.seek(toOffset: UInt64(start))
        let data = length > 0 ? (try handle.read(upToCount: length) ?? Data()) : Data()
        return [
            "data": data.base64EncodedString(),
            "size": info.size,
            "mtime": info.mtime,
            "eof": start + Int64(data.count) >= info.size,
        ]
    }

    private func write(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: true)
        guard !target.isRoot else {
            throw MacFailure("not_a_file", "\(target.path) is a shared folder")
        }
        guard let encoded = args["data"] as? String, let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) else {
            throw MacFailure("failed", "data must be base64")
        }
        guard data.count <= Self.chunkLimit else {
            throw MacFailure("too_large", "A chunk may be at most 4 MiB")
        }
        let offset = Int64((args["offset"] as? NSNumber)?.int64Value ?? 0)
        let final = Self.bool(args["final"]) ?? true
        let destination = URL(fileURLWithPath: target.real)
        if let info = Self.info(target.real), info.dir {
            throw MacFailure("not_a_file", "\(target.path) is a folder")
        }

        lock.lock()
        var upload = uploads[target.real]
        lock.unlock()
        if offset == 0 {
            if let previous = upload {
                try? FileManager.default.removeItem(at: previous.temp)
            }
            let parent = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            let temp = parent.appendingPathComponent(".\(destination.lastPathComponent).akai-part")
            guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
                throw MacFailure("failed", "Could not write next to \(target.path)")
            }
            upload = Upload(temp: temp, written: 0)
        }
        guard var current = upload, current.written == offset else {
            throw MacFailure("no_upload", "No upload of \(target.path) continues at \(offset)")
        }
        if !data.isEmpty {
            guard let handle = FileHandle(forWritingAtPath: current.temp.path) else {
                throw MacFailure("no_upload", "The upload of \(target.path) is gone")
            }
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        }
        current.written += Int64(data.count)

        guard final else {
            lock.lock()
            uploads[target.real] = current
            lock.unlock()
            return [:]
        }

        lock.lock()
        uploads[target.real] = nil
        lock.unlock()
        do {
            try checkExpectation(args, target: target)
        } catch {
            try? FileManager.default.removeItem(at: current.temp)
            throw error
        }
        guard Darwin.rename(current.temp.path, target.real) == 0 else {
            let reason = String(cString: strerror(errno))
            try? FileManager.default.removeItem(at: current.temp)
            throw MacFailure("failed", "Could not replace \(target.path): \(reason)")
        }
        if let mtime = (args["mtime"] as? NSNumber)?.doubleValue {
            try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: mtime)], ofItemAtPath: target.real)
        }
        guard let info = Self.info(target.real) else {
            throw MacFailure("failed", "\(target.path) is missing after the write")
        }
        return ["size": info.size, "mtime": info.mtime]
    }

    private func checkExpectation(_ args: [String: Any], target: Target) throws {
        guard let expect = args["expect"] else { return }
        let current = Self.info(target.real)
        if expect is NSNull {
            if current != nil {
                throw MacFailure("exists", "\(target.path) already exists")
            }
            return
        }
        guard let wanted = expect as? [String: Any] else { return }
        guard let current else {
            throw MacFailure("changed", "\(target.path) no longer exists")
        }
        let size = (wanted["size"] as? NSNumber)?.int64Value
        let mtime = (wanted["mtime"] as? NSNumber)?.doubleValue
        if let size, size != current.size {
            throw MacFailure("changed", "\(target.path) has changed")
        }
        if let mtime, abs(mtime - current.mtime) > 0.0005 {
            throw MacFailure("changed", "\(target.path) has changed")
        }
    }

    private func mkdir(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: true)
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
        let from = try target(args["from"], write: true, key: "from")
        let to = try target(args["to"], write: true, key: "to")
        guard !from.isRoot, !to.isRoot else {
            throw MacFailure("denied", "A shared folder itself cannot be moved or replaced")
        }
        guard Self.info(from.real) != nil else {
            throw MacFailure("not_found", "\(from.path) does not exist")
        }
        if Self.info(to.real) != nil {
            guard Self.bool(args["overwrite"]) ?? false else {
                throw MacFailure("exists", "\(to.path) already exists")
            }
            try FileManager.default.trashItem(at: URL(fileURLWithPath: to.real), resultingItemURL: nil)
        }
        let parent = URL(fileURLWithPath: to.real).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.moveItem(atPath: from.real, toPath: to.real)
        return [:]
    }

    private func delete(_ args: [String: Any]) throws -> [String: Any] {
        let target = try target(args["path"], write: true)
        guard !target.isRoot else {
            throw MacFailure("denied", "A shared folder itself cannot be deleted")
        }
        guard Self.info(target.real) != nil else {
            throw MacFailure("not_found", "\(target.path) does not exist")
        }
        try FileManager.default.trashItem(at: URL(fileURLWithPath: target.real), resultingItemURL: nil)
        return [:]
    }
}
#endif
