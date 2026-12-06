import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case russian
    case english

    static let storageKey = "appLanguage"
    static let codes = ["en", "ru"]
    static let didChange = Notification.Name("AppLanguageDidChange")

    private static let languagesKey = "AppleLanguages"
    private static let writtenKey = "appLanguageWritten"

    var id: String {
        rawValue
    }

    var code: String? {
        switch self {
        case .system:
            return nil
        case .russian:
            return "ru"
        case .english:
            return "en"
        }
    }

    static var stored: AppLanguage {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
    }

    static var code: String {
        LanguageBundle.code
    }

    static var locale: Locale {
        LanguageBundle.locale
    }

    static let launchCode: String = primary(Bundle.main.preferredLocalizations.first ?? "en")

    @MainActor
    static func start() {
#if DEBUG
        if let forced = UserDefaults.standard.string(forKey: "AkaiLanguage").flatMap(AppLanguage.init(rawValue:)) {
            UserDefaults.standard.set(forced.rawValue, forKey: storageKey)
        }
#endif
        if stored != .system, changedOutside {
            UserDefaults.standard.set(AppLanguage.system.rawValue, forKey: storageKey)
            UserDefaults.standard.removeObject(forKey: writtenKey)
        }
        LanguageBundle.install()
        apply(stored)
#if DEBUG
        report("start \(stored.rawValue)")
        if let next = UserDefaults.standard.string(forKey: "AkaiLanguageSwitch").flatMap(AppLanguage.init(rawValue:)) {
            let delay = UserDefaults.standard.double(forKey: "AkaiLanguageSwitchAfter")
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay > 0 ? delay : 10))
                AppLanguage.select(next)
            }
        }
#endif
    }

    @MainActor
    static func select(_ language: AppLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: storageKey)
        apply(language)
        NotificationCenter.default.post(name: didChange, object: nil)
#if DEBUG
        report("select \(language.rawValue)")
#endif
    }

    static func receive(_ payload: [String: Any]) {
        guard let raw = payload["language"] as? String, let chosen = AppLanguage(rawValue: raw) else { return }
        let shown = chosen == .system ? (payload["languageCode"] as? String).flatMap { code in allCases.first { $0.code == code } } : nil
        let language = shown ?? chosen
        Task { @MainActor in
            if language != AppLanguage.stored || AppLanguage.code != AppLanguage.resolve(language) {
                AppLanguage.select(language)
            }
        }
    }

    static func resolve(_ language: AppLanguage) -> String {
        if let code = language.code {
            return code
        }
        let languages = UserDefaults.standard.stringArray(forKey: languagesKey) ?? Locale.preferredLanguages
        return languages.lazy.map(primary).first(where: codes.contains) ?? "en"
    }

    @MainActor
    private static func apply(_ language: AppLanguage) {
        persist(language)
        LanguageBundle.select(resolve(language))
        LanguageRefresh.shared.update()
    }

    private static func persist(_ language: AppLanguage) {
        let defaults = UserDefaults.standard
        if let code = language.code {
            let current = defaults.stringArray(forKey: languagesKey) ?? Locale.preferredLanguages
            let languages = [code] + current.filter { primary($0) != code }
            if ownLanguages != languages || defaults.stringArray(forKey: writtenKey) != languages {
                defaults.set(languages, forKey: languagesKey)
                defaults.set(languages, forKey: writtenKey)
            }
        } else if let written = defaults.stringArray(forKey: writtenKey) {
            if ownLanguages == written {
                defaults.removeObject(forKey: languagesKey)
            }
            defaults.removeObject(forKey: writtenKey)
        }
    }

    private static var ownLanguages: [String]? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        return UserDefaults.standard.persistentDomain(forName: identifier)?[languagesKey] as? [String]
    }

    private static var changedOutside: Bool {
        guard let written = UserDefaults.standard.stringArray(forKey: writtenKey) else { return false }
        return ownLanguages != written
    }

#if DEBUG
    private static func report(_ event: String) {
        guard UserDefaults.standard.bool(forKey: "AkaiLanguageReport") else { return }
        let header = HubClient(baseURL: URL(string: "https://example.org")!, apiKey: nil).request("GET", "/").value(forHTTPHeaderField: "Accept-Language") ?? "-"
        let past = Date(timeIntervalSinceNow: -3 * 86_400)
        let resources = Bundle.main.resourcePath.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0) }?.filter { $0.hasSuffix(".lproj") }.sorted() ?? []
        let tables = resources.map { name in
            "\(name): " + ((try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.bundlePath + "/" + name)) ?? []).sorted().joined(separator: ",")
        }
        let lines = [
            "== \(event) at \(Date())",
            "code=\(code) stored=\(stored.rawValue) launch=\(launchCode) locale=\(locale.identifier) current=\(Locale.current.identifier) preferred=\(Bundle.main.preferredLocalizations) AppleLanguages=\(UserDefaults.standard.stringArray(forKey: languagesKey) ?? []) own=\(ownLanguages ?? [])",
            "lproj: \(tables.joined(separator: " | "))",
            "String(localized:) Settings=\(String(localized: "Settings")) | NSLocalizedString Settings=\(NSLocalizedString("Settings", comment: ""))",
            "interpolated: \(String(localized: "Server error \(500)."))",
            "plural: " + [1, 2, 5, 21].map { String(localized: "\($0) steps") }.joined(separator: ", "),
            "Yesterday=\(String(localized: "Yesterday")) Recent=\(String(localized: "Recent")) Device=\(String(localized: "Device"))",
            "date: \(past.formatted(.dateTime.weekday(.wide).locale(locale))) / \(past.formatted(.dateTime.day().month(.wide).locale(locale))) / \(Int64(12_400_000).formatted(.byteCount(style: .file).locale(locale)))",
            "Accept-Language: \(header)",
            "",
        ]
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("language-report.txt")
        let data = Data(lines.joined(separator: "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
        print(lines.joined(separator: "\n"))
    }
#endif

    static func primary(_ language: String) -> String {
        String(language.prefix { $0 != "-" && $0 != "_" }).lowercased()
    }
}

final class LanguageBundle: Bundle, @unchecked Sendable {
    private struct Selection {
        let code: String
        let bundle: Bundle?
        let locale: Locale
    }

    private static let lock = NSRecursiveLock()
    private static var installed = false
    private static var selection: Selection?

    private static var current: Selection {
        if let selection = lock.withLock({ selection }) {
            return selection
        }
        let made = make(AppLanguage.resolve(.stored))
        return lock.withLock {
            if let selection {
                return selection
            }
            selection = made
            return made
        }
    }

    static var code: String {
        current.code
    }

    static var locale: Locale {
        current.locale
    }

    static var strings: Bundle {
        current.bundle ?? .main
    }

    static func install() {
        lock.withLock {
            guard !installed else { return }
            installed = true
            object_setClass(Bundle.main, LanguageBundle.self)
        }
    }

    static func select(_ code: String) {
        let next = make(code)
        lock.withLock { selection = next }
    }

    private static func make(_ code: String) -> Selection {
        let bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
        var components = Locale.Components(locale: .current)
        components.languageComponents.languageCode = Locale.LanguageCode(code)
        return Selection(code: code, bundle: bundle, locale: Locale(components: components))
    }

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        guard let bundle = Self.lock.withLock({ Self.selection?.bundle }) else {
            return super.localizedString(forKey: key, value: value, table: tableName)
        }
        return bundle.localizedString(forKey: key, value: value, table: tableName)
    }
}

@MainActor
@Observable
final class LanguageRefresh {
    static let shared = LanguageRefresh()

    private(set) var locale = AppLanguage.locale
    private(set) var tree = AppLanguage.code
    @ObservationIgnored private var held = false

    func update() {
        let next = AppLanguage.locale
        if locale != next {
            locale = next
        }
        if !held, tree != AppLanguage.code {
            tree = AppLanguage.code
        }
    }

    func hold() {
        held = true
    }

    func release() {
        held = false
        update()
    }
}

extension String {
    init(localized keyAndValue: String.LocalizationValue) {
        self.init(localized: keyAndValue, bundle: LanguageBundle.strings, locale: AppLanguage.locale)
    }
}

private struct AppLanguageRoot: ViewModifier {
    @State private var refresh = LanguageRefresh.shared

    func body(content: Content) -> some View {
        content
            .id(refresh.tree)
            .environment(\.locale, refresh.locale)
    }
}

extension View {
    func appLanguage() -> some View {
        modifier(AppLanguageRoot())
    }
}
