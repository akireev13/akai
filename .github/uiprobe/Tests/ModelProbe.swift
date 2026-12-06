import XCTest

final class ModelProbe: ProbeCase {
    private let menuLabel = "Модель"
    private let effortLabel = "Усилие"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testEffortPicker() throws {
        let reset = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(reset["scenario"] as? String == "probe", "Fake hub did not reset: \(reset)")
        launchHub()
        try require(picker.waitForExistence(timeout: 30), "No model menu in the composer")
        try expectTitle("Opus", "with the default effort")
        shot("composer-default")

        try openEffortMenu("menu", "effort-menu")
        for title in ["Низкое", "Среднее", "Высокое", "Очень высокое", "Максимальное"] {
            XCTAssertTrue(item(title).exists, "No effort «\(title)» in the Opus effort menu")
        }
        let marked = item("Очень высокое").frame.height
        let plain = item("Высокое").frame.height
        note("default row \(marked) pt, plain row \(plain) pt")
        XCTAssertGreaterThan(marked, plain + 8, "The default effort has no «По умолчанию» line under it")
        try choose("Максимальное")
        try expectTitle("Opus · Максимальное", "after choosing Max")
        XCTAssertTrue(waitFor(10) { choices()["opus"] == "max" }, "The hub did not keep Opus max: \(choices())")
        shot("composer-max")

        let first = "Скажи одно слово"
        try send(first)
        let firstRun = run(with: first)
        note("first run: \(firstRun)")
        XCTAssertEqual(firstRun["level"] as? String, "opus", "The run was not answered by Opus")
        XCTAssertEqual(firstRun["effort"] as? String, "max", "The run did not go out with effort max")

        launchHub()
        try require(picker.waitForExistence(timeout: 30), "No model menu after relaunch")
        try expectTitle("Opus · Максимальное", "after relaunch")
        shot("relaunched")

        let other = fake("PUT", "/x/effort", ["effort": "low", "level": "opus"])
        note("another device chose Opus low: \(other["effort"] ?? other)")
        launchHub()
        try require(picker.waitForExistence(timeout: 30), "No model menu after the second relaunch")
        try expectTitle("Opus · Низкое", "after another device chose Low")

        tap(picker)
        tap(menuItem("Sonnet"))
        try expectTitle("Sonnet", "after switching to Sonnet")
        try openEffortMenu("menu-sonnet", "effort-menu-sonnet")
        try choose("Среднее")
        try expectTitle("Sonnet · Среднее", "after choosing Medium for Sonnet")
        XCTAssertTrue(waitFor(10) { choices() == ["opus": "low", "sonnet": "medium"] }, "The hub should keep an effort per model: \(choices())")

        tap(picker)
        tap(menuItem("Opus"))
        try expectTitle("Opus · Низкое", "after switching back to Opus")
        try openEffortMenu(nil, nil)
        try choose("Очень высокое")
        try expectTitle("Opus", "after choosing the default again")
        XCTAssertTrue(waitFor(10) { choices()["opus"] == nil }, "Choosing the default should clear the Opus choice: \(choices())")

        let second = "Ещё одно слово"
        _ = waitFor(30) { (run(with: first)["status"] as? String) == "completed" }
        try send(second)
        let secondRun = run(with: second)
        note("second run: \(secondRun)")
        XCTAssertEqual(secondRun["effort"] as? String, "xhigh", "The run after choosing the default should use Opus's default")

        setAppearance(.dark)
        pause(1.5)
        try openEffortMenu("menu-dark", "effort-menu-dark")
        dismissMenu()
        setAppearance(.light)
    }

    private var picker: XCUIElement {
        button(menuLabel, exact: true)
    }

    private func title(of element: XCUIElement) -> String {
        guard element.exists else { return "<missing>" }
        return element.value.map { "\($0)" } ?? ""
    }

    private func expectTitle(_ expected: String, _ when: String) throws {
        let matched = waitFor(15) { title(of: picker) == expected }
        note("model menu \(when): «\(title(of: picker))»")
        XCTAssertTrue(matched, "Model menu should read «\(expected)» \(when), got «\(title(of: picker))»")
    }

    private func item(_ prefix: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", prefix)
        let candidates = [app.buttons.matching(predicate).firstMatch, app.menuItems.matching(predicate).firstMatch, app.descendants(matching: .any).matching(predicate).firstMatch]
        for _ in 0..<20 {
            if let found = candidates.first(where: { $0.exists && $0.isHittable }) {
                return found
            }
            pause(0.25)
        }
        return candidates[0]
    }

    private func openEffortMenu(_ menuShot: String?, _ effortShot: String?) throws {
        tap(picker)
        let effort = item(effortLabel)
        try require(effort.waitForExistence(timeout: 5), "No «\(effortLabel)» in the model menu")
        pause(0.6)
        if let menuShot {
            tree(menuShot)
            shot(menuShot)
        }
        effort.tap()
        try require(item("Максимальное").waitForExistence(timeout: 5), "The effort menu did not open")
        pause(0.6)
        if let effortShot {
            tree(effortShot)
            shot(effortShot)
        }
    }

    private func choose(_ title: String) throws {
        let target = item(title)
        try require(target.exists, "No effort «\(title)»")
        target.tap()
        pause(0.8)
    }

    private func dismissMenu() {
        at(fraction: 0.5, 0.12).tap()
        pause(0.6)
    }

    private func choices() -> [String: String] {
        fake("GET", "/fake/state")["efforts"] as? [String: String] ?? [:]
    }

    private func run(with text: String) -> [String: Any] {
        var found: [String: Any] = [:]
        _ = waitFor(15) {
            let runs = fake("GET", "/fake/state")["runs"] as? [[String: Any]] ?? []
            found = runs.last { ($0["text"] as? String) == text } ?? [:]
            return !found.isEmpty
        }
        return found
    }

    private var composer: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@", "AK.AI")
        let view = app.textViews.matching(placeholder).firstMatch
        if view.exists {
            return view
        }
        let field = app.textFields.matching(placeholder).firstMatch
        if field.exists {
            return field
        }
        let views = app.textViews
        return views.count > 0 ? views.element(boundBy: views.count - 1) : app.textFields.element(boundBy: max(0, app.textFields.count - 1))
    }

    private func send(_ text: String) throws {
        let field = composer
        try require(field.waitForExistence(timeout: 15), "No composer text field")
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.8)
        let send = button("Отправить", exact: true)
        try require(send.waitForExistence(timeout: 5), "No «Отправить» button after typing")
        send.tap()
        pause(1)
    }
}
