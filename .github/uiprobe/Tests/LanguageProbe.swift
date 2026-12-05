import XCTest

final class LanguageProbe: ProbeCase {
    private struct Words {
        let chats: String
        let settings: String
        let language: String
        let done: String
        let recent: String
        let yesterday: String
        let ask: String
    }

    private let russian = Words(chats: "Чаты", settings: "Настройки", language: "Язык интерфейса", done: "Готово", recent: "Недавние", yesterday: "Вчера", ask: "Спросите AK.AI")
    private let english = Words(chats: "Chats", settings: "Settings", language: "Interface language", done: "Done", recent: "Recent", yesterday: "Yesterday", ask: "Ask AK.AI")

    private func openSidebar(_ words: Words) {
        let menu = button(words.chats, exact: true)
        if menu.waitForExistence(timeout: 5), menu.isHittable {
            menu.tap()
            pause(1)
        }
    }

    private func closeSidebar() {
        drag(screen.width * 0.8, screen.height / 2, to: 30, screen.height / 2, speed: 1200)
        pause(1)
    }

    private func languageRow(_ words: Words) -> XCUIElement {
        let row = button(words.language)
        for _ in 0..<10 {
            if row.exists, row.isHittable {
                break
            }
            app.swipeUp(velocity: XCUIGestureVelocity(rawValue: 600))
            pause(0.5)
        }
        return row
    }

    private func pick(_ option: String, from words: Words, label: String) {
        tap(button(words.settings, exact: true))
        pause(1.5)
        shot("\(label)-settings-open")
        tap(languageRow(words))
        pause(0.8)
        shot("\(label)-menu")
        tap(menuItem(option))
        pause(1.5)
    }

    private func check(_ words: Words, _ step: String) {
        let found = [
            "chats": button(words.chats, exact: true).exists,
            "recent": element(words.recent).exists,
            "yesterday": element(words.yesterday).exists,
            "ask": element(words.ask).exists,
        ]
        note("\(step): \(found.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))")
    }

    func testSwitchInSettings() {
        launch("chat", language: "ru", arguments: ["-AkaiLanguage", "system"])
        wait(button(russian.chats, exact: true))
        shot("ru-chat")
        check(russian, "ru chat")
        openSidebar(russian)
        shot("ru-sidebar")
        check(russian, "ru sidebar")
        XCTAssertTrue(element(russian.recent).exists, "Russian sidebar header")

        pick("English", from: russian, label: "to-en")
        shot("en-settings-live")
        let live = element(english.language).exists
        note("settings after picking English: interface language row in English=\(live), done=\(button(english.done, exact: true).exists)")
        XCTAssertTrue(live, "Settings should switch to English while open")
        for _ in 0..<6 {
            app.swipeDown(velocity: XCUIGestureVelocity(rawValue: 900))
        }
        pause(0.5)
        shot("en-settings-top")
        tap(button(english.done, exact: true))
        pause(2)
        shot("en-after-close")
        check(english, "en after close")
        if !element(english.recent).exists {
            openSidebar(english)
        }
        shot("en-sidebar")
        check(english, "en sidebar")
        XCTAssertTrue(element(english.recent).exists, "English sidebar header after switching")
        XCTAssertTrue(element(english.yesterday).exists, "English relative date after switching")
        closeSidebar()
        shot("en-chat")
        check(english, "en chat")
        XCTAssertTrue(button(english.chats, exact: true).exists, "English chat header after switching")

        openSidebar(english)
        pick("Русский", from: english, label: "to-ru")
        shot("ru-settings-live")
        XCTAssertTrue(element(russian.language).exists, "Settings should switch back to Russian while open")
        tap(button(russian.done, exact: true))
        pause(2)
        shot("ru-after-close")
        check(russian, "ru after close")

        if !element(russian.recent).exists {
            openSidebar(russian)
        }
        pick("Системный", from: russian, label: "to-system")
        shot("system-settings-live")
        tap(button(russian.done, exact: true))
        pause(2)
        shot("system-after-close")
        check(russian, "system after close")
    }
}
