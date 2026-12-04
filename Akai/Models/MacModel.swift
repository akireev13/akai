import Foundation

enum MacModel {
    static var name: String {
        let identifier = hardwareModel
        if let known = known[identifier] {
            return known
        }
        let prefixes: [(String, String)] = [
            ("MacBookAir", "MacBook Air"),
            ("MacBookPro", "MacBook Pro"),
            ("MacBook", "MacBook"),
            ("Macmini", "Mac mini"),
            ("iMac", "iMac"),
            ("MacPro", "Mac Pro"),
        ]
        for (prefix, name) in prefixes where identifier.hasPrefix(prefix) {
            return name
        }
        return "Mac"
    }

    private static var hardwareModel: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(cString: bytes)
    }

    private static let known: [String: String] = {
        var map: [String: String] = [:]
        let groups: [(String, [String])] = [
            ("MacBook Air", ["Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13"]),
            ("MacBook Pro", ["Mac14,5", "Mac14,6", "Mac14,7", "Mac14,9", "Mac14,10", "Mac15,3", "Mac15,6", "Mac15,7", "Mac15,8", "Mac15,9", "Mac15,10", "Mac15,11", "Mac16,1", "Mac16,5", "Mac16,6", "Mac16,7", "Mac16,8"]),
            ("Mac mini", ["Mac14,3", "Mac14,12", "Mac16,10", "Mac16,11"]),
            ("iMac", ["Mac15,4", "Mac15,5", "Mac16,2", "Mac16,3"]),
            ("Mac Studio", ["Mac13,1", "Mac13,2", "Mac14,13", "Mac14,14", "Mac15,14", "Mac16,9"]),
            ("Mac Pro", ["Mac14,8"]),
        ]
        for (name, identifiers) in groups {
            for identifier in identifiers {
                map[identifier] = name
            }
        }
        return map
    }()
}
