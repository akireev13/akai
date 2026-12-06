import Foundation
#if os(iOS)
import UIKit
#endif

enum BrowserIdentity {
    @MainActor
    static var safariUserAgent: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let safari = "\(safariMajor(os.majorVersion)).\(os.minorVersion)"
        let desktop = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Safari/605.1.15"
#if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return desktop
        }
        var system = "\(os.majorVersion)_\(os.minorVersion)"
        if os.patchVersion > 0 {
            system += "_\(os.patchVersion)"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(system) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Mobile/15E148 Safari/604.1"
#else
        return desktop
#endif
    }

    private static func safariMajor(_ systemMajor: Int) -> Int {
#if os(macOS)
        switch systemMajor {
        case ..<14:
            return 16
        case 14:
            return 17
        case 15:
            return 18
        default:
            return systemMajor
        }
#else
        return systemMajor
#endif
    }
}
