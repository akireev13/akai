import Foundation

enum LimitLevel {
    case normal
    case warning
    case exhausted
}

enum UsageLimits {
    static let gaugeWindows: Set<String> = ["five_hour", "seven_day"]

    static func title(_ id: String) -> String? {
        switch id {
        case "five_hour":
            return String(localized: "Current session")
        case "seven_day":
            return String(localized: "Weekly · all models")
        case "fable":
            return String(localized: "Fable · weekly")
        default:
            return nil
        }
    }

    static func shown(_ limits: HubLimits?) -> [HubLimitWindow] {
        (limits?.windows ?? []).filter { title($0.id) != nil }
    }

    static func main(_ limits: HubLimits?) -> HubLimitWindow? {
        shown(limits).filter { gaugeWindows.contains($0.id) }.max { $0.used < $1.used }
    }

    static func level(_ window: HubLimitWindow) -> LimitLevel {
        if window.status == "rejected" || window.used >= 100 {
            return .exhausted
        }
        if window.status == "allowed_warning" || window.used >= 80 {
            return .warning
        }
        return .normal
    }

    static func percent(_ value: Int) -> String {
        (Double(value) / 100).formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.locale))
    }

    static func left(_ window: HubLimitWindow) -> String {
        let share = percent(window.left)
        return String(localized: "\(share) left")
    }

    static func summary(_ window: HubLimitWindow) -> String {
        let share = percent(window.left)
        return String(localized: "Limits summary: \(share) left")
    }

    static func help(_ window: HubLimitWindow) -> String {
        let share = percent(window.left)
        return String(localized: "Claude limits: \(share) left")
    }

    static func resets(_ date: Date?, calendar: Calendar = .current) -> String? {
        guard let date else { return nil }
        let time = clock(date)
        if calendar.isDateInToday(date) {
            return String(localized: "Resets at \(time)")
        }
        if calendar.isDateInTomorrow(date) {
            return String(localized: "Resets tomorrow at \(time)")
        }
        let day = weekday(date)
        return String(localized: "Resets \(day) at \(time)")
    }

    static func noticeTitle(_ notice: HubLimitNotice) -> String {
        switch notice.window {
        case "five_hour":
            return String(localized: "5-hour limit reached")
        case "seven_day":
            return String(localized: "Weekly limit reached")
        case "fable":
            return String(localized: "Fable limit reached")
        default:
            return String(localized: "Claude limit reached")
        }
    }

    static func noticeText(_ notice: HubLimitNotice, calendar: Calendar = .current) -> String {
        if notice.window == "fable" {
            return fableText(notice.resetsAt, calendar: calendar)
        }
        guard let date = notice.resetsAt else {
            return String(localized: "The limit resets by itself, try again later")
        }
        let time = clock(date)
        if calendar.isDateInToday(date) {
            return String(localized: "Claude will answer again at \(time)")
        }
        if calendar.isDateInTomorrow(date) {
            return String(localized: "Claude will answer again tomorrow at \(time)")
        }
        let day = weekday(date)
        return String(localized: "Claude will answer again \(day) at \(time)")
    }

    private static func fableText(_ date: Date?, calendar: Calendar) -> String {
        guard let date else {
            return String(localized: "Opus answers instead of Fable for now")
        }
        let time = clock(date)
        if calendar.isDateInToday(date) {
            return String(localized: "Fable is back at \(time); Opus answers until then")
        }
        if calendar.isDateInTomorrow(date) {
            return String(localized: "Fable is back tomorrow at \(time); Opus answers until then")
        }
        let day = weekday(date)
        return String(localized: "Fable is back \(day) at \(time); Opus answers until then")
    }

    static func strip(_ content: String, notice: HubLimitNotice) -> String {
        let text = notice.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmedEnd(content)
        guard !text.isEmpty, body.hasSuffix(text) else { return content }
        return trimmedEnd(String(body.dropLast(text.count)))
    }

    private static func trimmedEnd(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last.isWhitespace {
            result.removeLast()
        }
        return String(result)
    }

    private static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(AppLanguage.locale))
    }

    private static func weekday(_ date: Date) -> String {
        let text = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(AppLanguage.locale))
        guard AppLanguage.code == "ru" else { return text }
        return text.prefix(1).lowercased() + text.dropFirst()
    }
}
