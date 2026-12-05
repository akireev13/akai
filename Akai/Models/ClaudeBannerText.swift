import Foundation

struct ClaudeBannerText {
    let title: String
    let text: String
    let action: String

    init(_ banner: HubClaudeBanner, expiresAt: Date? = nil) {
        switch banner.state {
        case "not_connected":
            title = String(localized: "Connect your Claude")
            text = String(localized: "AK.AI needs your Claude subscription to answer. You do this once.")
            action = String(localized: "Connect Claude")
        case "disconnected":
            title = String(localized: "Claude signed you out")
            text = String(localized: "It happens sometimes. Connect your subscription again; your chats and files are still here.")
            action = String(localized: "Reconnect Claude")
        case "expiring":
            title = String(localized: "Claude sign-in ends soon")
            if let expiresAt {
                let day = expiresAt.formatted(.dateTime.day().month().locale(AppLanguage.locale))
                text = String(localized: "The sign-in is valid until \(day). Reconnect in advance, it takes a minute.")
            } else {
                text = String(localized: "Reconnect in advance, it takes a minute.")
            }
            action = String(localized: "Reconnect Claude")
        default:
            title = banner.title
            text = banner.text
            action = banner.action.isEmpty ? String(localized: "Connect Claude") : banner.action
        }
    }
}
