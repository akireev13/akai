import XCTest

final class NameProbe: ProbeCase {
    func testRenameInSettings() throws {
        try start()
        openSettings()
        let field = nameField
        try require(field.waitForExistence(timeout: 10), "No name field in Settings")
        try require(waitFor(10) { value(field) == "Андрей" }, "The name field should show the hub's name, got «\(value(field))»")
        shot("settings-name")
        darkShot("settings-name-dark")

        replace(field, with: "  Аня   Петрова ")
        field.typeText("\n")
        try require(waitFor(10) { display() == "Аня Петрова" }, "The hub did not get the new name: «\(display())»")
        try require(waitFor(5) { value(field) == "Аня Петрова" }, "The field should show the trimmed name, got «\(value(field))»")
        shot("settings-renamed")

        tap(button("Готово", exact: true))
        try require(waitFor(10) { greeting("Аня Петрова").exists }, "The greeting did not change after renaming in Settings")
        shot("greeting-renamed")
    }

    func testEmptyNameKeepsTheOldOne() throws {
        try start()
        openSettings()
        let field = nameField
        try require(field.waitForExistence(timeout: 10), "No name field in Settings")
        try require(waitFor(10) { value(field) == "Андрей" }, "The name field should show the hub's name, got «\(value(field))»")
        replace(field, with: "")
        field.typeText("\n")
        try require(waitFor(5) { value(field) == "Андрей" }, "An empty name should bring the old one back, got «\(value(field))»")
        pause(1)
        try require(display() == "Андрей", "An empty name must not reach the hub: «\(display())»")
        shot("settings-empty-kept")
    }

    func testClaudeRenames() throws {
        try start()
        fake("POST", "/fake/display", ["display": "Шеф"])
        try require(waitFor(10) { greeting("Шеф").exists }, "The greeting did not follow Claude's rename")
        shot("greeting-live")
        darkShot("greeting-live-dark")

        openSettings()
        let field = nameField
        try require(field.waitForExistence(timeout: 10), "No name field in Settings")
        try require(waitFor(10) { value(field) == "Шеф" }, "The field should show the new name, got «\(value(field))»")
        fake("POST", "/fake/display", ["display": "Андрей Киреев"])
        try require(waitFor(10) { value(field) == "Андрей Киреев" }, "The open Settings did not follow Claude's rename, got «\(value(field))»")
        shot("settings-live")
        tap(button("Готово", exact: true))
        try require(waitFor(10) { greeting("Андрей Киреев").exists }, "The greeting should show the latest name")
    }

    func testRenameWhileAway() throws {
        try start()
        XCUIDevice.shared.press(.home)
        pause(2)
        fake("POST", "/fake/display", ["display": "Андрюха"])
        app.activate()
        try require(waitFor(15) { greeting("Андрюха").exists }, "The greeting should catch up with a rename made while the app was away")
        shot("greeting-after-away")
    }

    private var nameField: XCUIElement {
        app.textFields["settings-display-name"]
    }

    private func start() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(state["display"] as? String == "Андрей", "Fake hub did not reset: \(state)")
        launchHub()
        try require(waitFor(15) { greeting("Андрей").exists }, "No greeting with the hub's name")
        try require(waitFor(15) { (fake("GET", "/fake/state")["listeners"] as? Int ?? 0) > 0 }, "The app did not open /x/events")
        shot("greeting")
    }

    private func greeting(_ name: String) -> XCUIElement {
        element("Привет, \(name)", exact: true)
    }

    private func display() -> String {
        fake("GET", "/fake/state")["display"] as? String ?? ""
    }

    private func value(_ field: XCUIElement) -> String {
        guard field.exists else { return "" }
        let text = field.value as? String ?? ""
        return text == field.placeholderValue ? "" : text
    }

    private func openSettings() {
        let settings = button("Настройки", exact: true)
        if !waitFor(3, { settings.exists && settings.isHittable }) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { settings.exists && settings.isHittable }
        }
        tap(settings)
        pause(1.5)
    }

    private func replace(_ field: XCUIElement, with text: String) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        pause(0.5)
        let count = value(field).count
        if count > 0 {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count + 2))
        }
        if !text.isEmpty {
            field.typeText(text)
        }
    }

    private func darkShot(_ label: String) {
        setAppearance(.dark)
        pause(1.5)
        shot(label)
        setAppearance(.light)
        pause(1)
    }
}
