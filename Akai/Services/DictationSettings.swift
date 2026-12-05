import Foundation
#if os(iOS)
import UIKit
#endif

enum DictationLanguage: String, CaseIterable, Identifiable {
    case automatic
    case russian
    case english

    static let storageKey = "dictationLanguage"

    var id: String {
        rawValue
    }

    static var current: DictationLanguage {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DictationLanguage.init(rawValue:)) ?? .automatic
    }

    @MainActor
    var localeIdentifier: String {
        switch self {
        case .russian:
            return "ru-RU"
        case .english:
            return "en-US"
        case .automatic:
            return DictationLocale.automatic
        }
    }
}

enum DictationRecognition: String, CaseIterable, Identifiable {
    case automatic
    case device
    case server

    static let storageKey = "dictationRecognition"

    var id: String {
        rawValue
    }

    static var current: DictationRecognition {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DictationRecognition.init(rawValue:)) ?? .automatic
    }
}

enum DictationLocale {
    static let fallback = "en-US"

    static func identifier(for language: String) -> String? {
        let code = language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        switch code {
        case "ru":
            return "ru-RU"
        case "en":
            return "en-US"
        default:
            return nil
        }
    }

    static func pick(_ candidates: [String]) -> String {
        for candidate in candidates {
            if let identifier = identifier(for: candidate) {
                return identifier
            }
        }
        return fallback
    }

    @MainActor
    static var automatic: String {
        var candidates: [String] = []
        if let keyboard = KeyboardLanguage.current {
            candidates.append(keyboard)
        }
        candidates.append(contentsOf: Locale.preferredLanguages)
        candidates.append(contentsOf: Bundle.main.preferredLocalizations)
        return pick(candidates)
    }

    static func language(of identifier: String) -> String {
        identifier.hasPrefix("ru") ? "ru" : "en"
    }
}

enum KeyboardLanguage {
#if os(iOS)
    @MainActor
    static var current: String? {
        ResponderProbe.found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.akaiReportFirstResponder), to: nil, from: nil, for: nil)
        let language = ResponderProbe.found?.textInputMode?.primaryLanguage
        ResponderProbe.found = nil
        return language
    }
#else
    @MainActor
    static var current: String? {
        nil
    }
#endif
}

#if os(iOS)
private final class ResponderProbe {
    static weak var found: UIResponder?
}

extension UIResponder {
    @objc fileprivate func akaiReportFirstResponder() {
        ResponderProbe.found = self
    }
}
#endif
