import Foundation

enum BrowserBox {
    static let suffix = ".box.internal"
    private static let loopback: Set<String> = ["localhost", "127.0.0.1", "0.0.0.0", "::1"]
    private static let files = "files"

    static func inside(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http", var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) else {
            return nil
        }
        if loopback.contains(host) {
            let port = components.port ?? 80
            guard (1...65535).contains(port) else { return nil }
            components.host = "\(port)\(suffix)"
        } else if host == "\(files).localhost" {
            guard components.port == nil || components.port == 80 else { return nil }
            components.host = files + suffix
        } else {
            return nil
        }
        components.port = nil
        return components.url
    }

    static func shown(_ url: URL) -> URL {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = components.host?.lowercased(), host.hasSuffix(suffix) else {
            return url
        }
        var shown = components
        let label = String(host.dropLast(suffix.count))
        if label == files {
            shown.host = "\(files).localhost"
            shown.port = nil
        } else if let port = Int(label), (1...65535).contains(port) {
            shown.host = "localhost"
            shown.port = port == 80 ? nil : port
        } else {
            return url
        }
        return shown.url ?? url
    }

    static func isBox(_ url: URL?) -> Bool {
        url?.host(percentEncoded: false)?.lowercased().hasSuffix(suffix) ?? false
    }

    static func typed(_ text: String) -> URL? {
        let value = text.lowercased()
        let hosts = loopback.subtracting(["::1"]).union(["\(files).localhost"])
        guard let host = hosts.first(where: { value == $0 || value.hasPrefix($0 + ":") || value.hasPrefix($0 + "/") }) else {
            return nil
        }
        let rest = text.dropFirst(host.count)
        if rest.hasPrefix(":"), !rest.dropFirst().prefix(while: { $0 != "/" }).allSatisfy(\.isNumber) {
            return nil
        }
        return URL(string: "http://" + text)
    }
}
