import XCTest

final class LimitsProbe: ProbeCase {
    private let chat = "ses_one"
    private let allWindows: [[String: Any]] = [
        ["id": "five_hour", "used": 23, "resets_in": 7200, "status": "allowed"],
        ["id": "seven_day", "used": 12, "resets_in": 3 * 86400, "status": "allowed"],
        ["id": "fable", "used": 86, "resets_in": 5 * 86400, "status": "allowed_warning"],
    ]
    private let weeklyWindows: [[String: Any]] = [
        ["id": "seven_day", "used": 64, "resets_in": 3 * 86400, "status": "allowed"],
        ["id": "fable", "used": 12, "resets_in": 5 * 86400, "status": "allowed"],
    ]

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testSettingsPage() throws {
        try reset()
        let set = fake("POST", "/fake/limits", ["windows": allWindows])
        note("limits: \(set)")
        launchHub()
        openSettings()
        let row = settingsRow
        try require(row.waitForExistence(timeout: 20), "No «Лимиты» row in Settings with limits on the hub")
        note("settings row: «\(row.label)»")
        shot("settings-row")
        XCTAssertTrue(plain(row.label).contains("Лимиты"), "The row is not titled «Лимиты»: «\(row.label)»")
        XCTAssertTrue(plain(row.label).contains("осталось 77 %"), "The row should show the smallest left share «осталось 77 %»: «\(row.label)»")

        let before = refreshes()
        tap(row)
        let five = window("five_hour")
        try require(five.waitForExistence(timeout: 15), "No five-hour row on the Limits page")
        try require(waitFor(10) { window("seven_day").exists && window("fable").exists }, "The Limits page should show all three windows")
        pause(1)
        let labels = ["five_hour", "seven_day", "fable"].map { plain(window($0).label) }
        note("rows: \(labels)")
        shot("page-all")
        XCTAssertTrue(labels[0].contains("Текущая сессия") && labels[0].contains("Осталось 77 %") && labels[0].contains("Сброс"), "Five-hour row: «\(labels[0])»")
        XCTAssertTrue(labels[1].contains("Неделя · все модели") && labels[1].contains("Осталось 88 %"), "Weekly row: «\(labels[1])»")
        XCTAssertTrue(labels[2].contains("Fable · неделя") && labels[2].contains("Осталось 14 %"), "Fable row: «\(labels[2])»")
        XCTAssertLessThan(window("five_hour").frame.minY, window("seven_day").frame.minY, "The five-hour row should come first")
        XCTAssertLessThan(window("seven_day").frame.minY, window("fable").frame.minY, "The Fable row should come last")
        XCTAssertTrue(waitFor(10) { refreshes() > before }, "Opening the page did not ask the hub for fresh numbers (refresh=1)")
        let zone = fake("GET", "/fake/state")["timezone"] as? String ?? ""
        note("X-Timezone seen by the hub: «\(zone)»")
        XCTAssertFalse(zone.isEmpty, "The app did not send X-Timezone")
        darkShot("page-all-dark")

        fake("POST", "/fake/limits", ["windows": weeklyWindows])
        let gone = waitGone(window("five_hour"), timeout: 15)
        let weekly = waitFor(10) { plain(window("seven_day").label).contains("Осталось 36 %") }
        note("after limits.updated without five_hour: \(["seven_day", "fable"].map { plain(window($0).label) })")
        shot("page-weekly")
        XCTAssertTrue(gone, "The five-hour row stayed after the hub dropped that window")
        XCTAssertTrue(weekly, "The weekly row did not follow limits.updated: «\(plain(window("seven_day").label))»")
        darkShot("page-weekly-dark")

        goBack()
        let summary = waitFor(10) { plain(settingsRow.label).contains("осталось 36 %") }
        note("settings row without five_hour: «\(settingsRow.exists ? settingsRow.label : "-")»")
        shot("settings-row-weekly")
        XCTAssertTrue(summary, "Without a five-hour window the row should show the weekly share")

        fake("POST", "/fake/limits", ["windows": [[String: Any]]()])
        let hidden = waitGone(settingsRow, timeout: 15)
        shot("settings-no-windows")
        XCTAssertTrue(hidden, "The «Лимиты» row should hide when the hub has no windows")
    }

    func testHiddenWithoutHubLimits() throws {
        try reset()
        fake("POST", "/fake/limits", ["windows": allWindows, "enabled": false])
        launchHub()
        openSettings()
        try require(element("Подключён как").waitForExistence(timeout: 20), "Settings did not show a connected Claude")
        pause(2)
        shot("settings-without-hub-limits")
        XCTAssertFalse(settingsRow.exists, "The «Лимиты» row must stay off when the hub has no hub_limits")
    }

    func testLimitNotice() throws {
        try reset()
        fake("POST", "/fake/limits", ["windows": allWindows])
        let first = refuse(["window": "five_hour", "resets_in": 6780])
        launchHub(arguments: ["-AkaiOpenChat", chat])
        try send("Сравни два договора аренды")
        let card = notice(containing: "Лимит на 5 часов исчерпан")
        try require(card.waitForExistence(timeout: 30), "No limit card after a refused turn")
        pause(1.5)
        let expected = "Claude снова ответит \(when(first))"
        note("live card: «\(card.label)», expected «\(expected)»")
        shot("notice-live")
        checkCard(card, title: "Лимит на 5 часов исчерпан", text: expected)
        XCTAssertFalse(element("через 1 ч").exists, "The server's notice text is shown as plain text next to the card")
        XCTAssertFalse(element("Ответ не получился").exists, "The generic failure caption is shown for a limit")
        darkShot("notice-live-dark")

        card.tap()
        let opened = window("five_hour").waitForExistence(timeout: 10)
        pause(1)
        note("after tapping the card: five-hour row «\(window("five_hour").exists ? plain(window("five_hour").label) : "-")»")
        shot("notice-tap-limits")
        XCTAssertTrue(opened, "Tapping the limit card did not open the Limits page")
        if opened {
            XCTAssertTrue(waitFor(10) { plain(window("five_hour").label).contains("Осталось 0 %") }, "The exhausted five-hour window should read «Осталось 0 %»: «\(plain(window("five_hour").label))»")
            XCTAssertTrue(window("seven_day").exists && window("fable").exists, "The page opened from the card should list every window")
        }
        darkShot("notice-tap-limits-dark")
        tap(button("Готово", exact: true))
        XCTAssertTrue(waitGone(window("five_hour"), timeout: 10), "The Limits sheet did not close")

        launchHub(arguments: ["-AkaiOpenChat", chat])
        let again = notice(containing: "Лимит на 5 часов исчерпан")
        try require(again.waitForExistence(timeout: 30), "No limit card after reopening the chat")
        pause(1.5)
        note("history card: «\(again.label)»")
        shot("notice-history")
        checkCard(again, title: "Лимит на 5 часов исчерпан", text: expected)
        XCTAssertFalse(element("через 1 ч").exists, "The server's notice text is shown after reopening the chat")
        XCTAssertFalse(element("Ответ не получился").exists, "The generic failure caption is shown after reopening the chat")

        let second = refuse(["window": "seven_day", "resets_in": 2 * 86400 + 600, "partial": true])
        try send("А теперь второй договор")
        let weekly = notice(containing: "Недельный лимит исчерпан")
        try require(weekly.waitForExistence(timeout: 30), "No weekly limit card after a refused turn with a partial answer")
        pause(1.5)
        let partial = element("Начал сравнивать")
        note("partial answer shown: \(partial.exists); weekly card: «\(weekly.label)»")
        shot("notice-partial")
        XCTAssertTrue(partial.exists, "The part Claude wrote before the limit is gone")
        checkCard(weekly, title: "Недельный лимит исчерпан", text: "Claude снова ответит в ")
        XCTAssertTrue(plain(weekly.label).contains(clock(second)), "The weekly card should name the reset time \(clock(second)): «\(weekly.label)»")
        if partial.exists, weekly.exists {
            XCTAssertLessThan(partial.frame.minY, weekly.frame.minY, "The card should sit under the partial answer")
        }
        XCTAssertFalse(element("Недельный лимит Claude исчерпан").exists, "The weekly server text is shown as plain text")

        refuse(["window": NSNull()])
        try send("И третий")
        let unknown = notice(containing: "Лимит Claude исчерпан")
        try require(unknown.waitForExistence(timeout: 30), "No card for a limit without a window")
        pause(1.5)
        shot("notice-unknown")
        checkCard(unknown, title: "Лимит Claude исчерпан", text: "Лимит восстановится сам, попробуйте позже")

        let fableReset = refuse(["window": "fable", "resets_in": 3600])
        try send("Ответь как Fable")
        let fable = notice(containing: "Лимит Fable исчерпан")
        try require(fable.waitForExistence(timeout: 30), "No Fable card after a refused Fable turn")
        pause(1.5)
        shot("notice-fable")
        checkCard(fable, title: "Лимит Fable исчерпан", text: "Fable вернётся \(when(fableReset)), а пока отвечает Opus")

        launchHub(arguments: ["-AkaiOpenChat", chat])
        try require(notice(containing: "Лимит Fable исчерпан").waitForExistence(timeout: 30), "No Fable card after reopening")
        try require(notice(containing: "Лимит Claude исчерпан").waitForExistence(timeout: 10), "No unknown-window card after reopening")
        pause(1.5)
        let cards = app.descendants(matching: .any).matching(identifier: "limit-notice").count
        note("cards after reopening: \(cards)")
        shot("notice-history-all")
        XCTAssertTrue(element("Начал сравнивать").exists, "The partial answer is gone after reopening")
        XCTAssertFalse(element("Ответ не получился").exists, "The generic failure caption is shown after reopening")
        darkShot("notice-history-all-dark")
    }

    private func reset() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(state["scenario"] as? String == "probe", "Fake hub did not reset: \(state)")
    }

    @discardableResult
    private func refuse(_ refusal: [String: Any]) -> Double {
        let reply = fake("POST", "/fake/limits", ["refuse": refusal])
        note("refuse: \(reply)")
        return (reply["refuse"] as? [String: Any])?["resets_at"] as? Double ?? 0
    }

    private func refreshes() -> Int {
        fake("GET", "/fake/state")["limits_refreshes"] as? Int ?? 0
    }

    private var settingsRow: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "settings.limits").firstMatch
    }

    private func window(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "limit-\(id)").firstMatch
    }

    private func notice(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "limit-notice", text)).firstMatch
    }

    private func checkCard(_ card: XCUIElement, title: String, text: String) {
        let label = plain(card.label)
        XCTAssertTrue(label.contains(title), "The card title should be «\(title)»: «\(label)»")
        XCTAssertTrue(label.contains(text), "The card should say «\(text)»: «\(label)»")
    }

    private func clock(_ seconds: Double) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    private func when(_ seconds: Double) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        if Calendar.current.isDateInToday(date) {
            return "в \(clock(seconds))"
        }
        if Calendar.current.isDateInTomorrow(date) {
            return "завтра в \(clock(seconds))"
        }
        return clock(seconds)
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    private func openSettings() {
        let settings = button("Настройки", exact: true)
        if !(settings.exists && settings.isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 10), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { settings.exists && settings.isHittable }
        }
        tap(settings)
        pause(1.5)
    }

    private func goBack() {
        let bar = app.navigationBars.firstMatch
        let back = bar.buttons.firstMatch
        if back.waitForExistence(timeout: 5) {
            back.tap()
        } else {
            edgeSwipe()
        }
        pause(1.2)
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
        try require(field.waitForExistence(timeout: 20), "No composer text field")
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.8)
        let send = button("Отправить", exact: true)
        try require(send.waitForExistence(timeout: 5), "No «Отправить» button after typing")
        send.tap()
        pause(1)
    }

    private func darkShot(_ label: String) {
        setAppearance(.dark)
        pause(1.5)
        shot(label)
        setAppearance(.light)
        pause(1)
    }
}
