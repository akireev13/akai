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

    func testModelPerChat() throws {
        let reset = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(reset["scenario"] as? String == "probe", "Fake hub did not reset: \(reset)")
        try open("ses_one")
        try expectTitle("Opus", "in the first chat")
        tap(picker)
        tap(menuItem("Fable"))
        try expectTitle("Fable", "after choosing Fable in the first chat")
        try openEffortMenu(nil, nil)
        try choose("Максимальное")
        try expectTitle("Fable · Максимальное", "after choosing Max in the first chat")
        XCTAssertTrue(waitFor(10) { chat("ses_one") == ["fable", "max"] }, "The hub did not keep Fable Max for the first chat: \(chat("ses_one"))")
        XCTAssertEqual(chat("ses_two"), ["opus", ""], "Choosing in the first chat changed the second one")
        XCTAssertEqual(lastChoice(), "fable", "Choosing in a chat should become the model for new chats")
        shot("first-chat-fable")
        let first = "Ответь одним словом"
        try send(first)
        let firstRun = run(with: first)
        note("first chat run: \(firstRun)")
        XCTAssertEqual(firstRun["level"] as? String, "fable", "The first chat was not answered by Fable")
        XCTAssertEqual(firstRun["effort"] as? String, "max", "The first chat did not answer with Max")

        try open("ses_two")
        try expectTitle("Opus", "in the second chat, which kept its model")
        shot("second-chat-opus")
        let second = "И здесь одним словом"
        try send(second)
        let secondRun = run(with: second)
        note("second chat run: \(secondRun)")
        XCTAssertEqual(secondRun["level"] as? String, "opus", "The second chat was not answered by Opus")
        XCTAssertEqual(secondRun["effort"] as? String, "xhigh", "The second chat did not keep Opus's default effort")
        XCTAssertEqual(lastChoice(), "fable", "Sending in a chat with its own model changed the model for new chats")

        let other = fake("PATCH", "/api/sessions/ses_two", ["model": "sonnet", "effort": "low"])
        note("another device chose Sonnet low for the second chat: \((other["session"] as? [String: Any])?["level"] ?? other)")
        try expectTitle("Sonnet · Низкое", "after another device chose Sonnet Low for this chat")
        shot("second-chat-from-other-device")

        let since = Date().timeIntervalSince1970
        launchHub()
        try require(picker.waitForExistence(timeout: 30), "No model menu in a new chat")
        _ = waitFor(15) { listed(since) }
        try expectTitle("Sonnet · Низкое", "in a new chat after the last choice was Sonnet Low")
        tap(picker)
        tap(menuItem("Fable"))
        try expectTitle("Fable · Максимальное", "in a new chat after switching to Fable")
        let third = "Новый чат одним словом"
        try send(third)
        let thirdRun = run(with: third)
        note("new chat run: \(thirdRun)")
        XCTAssertEqual(thirdRun["level"] as? String, "fable", "The new chat was not answered by Fable")
        XCTAssertEqual(thirdRun["effort"] as? String, "max", "The new chat did not start with Fable's last effort")
        try expectTitle("Fable · Максимальное", "in the new chat after its first answer")

        try open("ses_one")
        try expectTitle("Fable · Максимальное", "back in the first chat")
        try open("ses_two")
        try expectTitle("Sonnet · Низкое", "back in the second chat")
        XCTAssertEqual(chat("ses_three"), ["opus", ""], "A chat nobody touched changed its model")
    }

    private func open(_ session: String) throws {
        let since = Date().timeIntervalSince1970
        launchHub(arguments: ["-AkaiOpenChat", session])
        try require(picker.waitForExistence(timeout: 30), "No model menu in chat \(session)")
        _ = waitFor(15) { listed(since) }
    }

    private func listed(_ since: Double) -> Bool {
        let requests = fake("GET", "/fake/projects")["requests"] as? [[String: Any]] ?? []
        let fresh = requests.filter { ($0["at"] as? Double ?? 0) >= since && $0["method"] as? String == "GET" }
        let paths = fresh.compactMap { $0["path"] as? String }
        return paths.contains("/v1/capabilities") && paths.contains("/api/sessions")
    }

    private func chat(_ id: String) -> [String] {
        let sessions = fake("GET", "/fake/state")["sessions"] as? [[String: Any]] ?? []
        guard let found = sessions.first(where: { $0["id"] as? String == id }) else { return [] }
        return [found["level"] as? String ?? "", found["effort"] as? String ?? ""]
    }

    private func lastChoice() -> String {
        fake("GET", "/fake/state")["level"] as? String ?? ""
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
