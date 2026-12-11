import XCTest

final class BrowserProbe: ProbeCase {
    private let cherry = "84.32."

    func testThroughHub() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let key = environment["PROBE_REAL_KEY"], !key.isEmpty else {
            throw XCTSkip("PROBE_REAL_KEY is not set")
        }
        let server = environment["PROBE_REAL_SERVER"].flatMap { $0.isEmpty ? nil : $0 } ?? "https://ai.kireyeu.dev"
        let runner = environment["PROBE_RUNNER_IP"] ?? ""
        note("runner address: \(runner.isEmpty ? "unknown" : runner)")
        setAppearance(.light)
        app.launchArguments = [
            "-AkaiHubURL", server,
            "-AppleLanguages", "(ru)",
            "-AppleLocale", "ru_RU",
            "-AkaiBrowse", "https://claude.ai/cdn-cgi/trace",
            "-AkaiBrowseDump", "probe-browser",
        ]
        app.launchEnvironment["AKAI_HUB_KEY"] = key
        app.launch()
        try require(app.wait(for: .runningForeground, timeout: 30), "Akai did not come to the foreground")
        try require(addressButton.waitForExistence(timeout: 40), "The browser did not open")

        let failure = app.staticTexts["browser.failure"]
        _ = waitFor(60) { failure.exists || self.webText().contains("loc=") }
        if failure.exists {
            note("the page failed through the hub: \(failure.label)")
            let outside = app.buttons["browser.failure.external"]
            try require(outside.exists && outside.label == "Открыть в Safari", "The failure screen has no «Открыть в Safari»: \(outside.exists ? outside.label : "missing")")
            try require(app.buttons["browser.retry"].exists, "The failure screen has no retry button")
            shot("proxy-failure")
            setAppearance(.dark)
            pause(1.5)
            shot("proxy-failure-dark")
            setAppearance(.light)
            outside.tap()
            let left = app.wait(for: .runningBackground, timeout: 20) || app.state != .runningForeground
            note("AK.AI went to the background for Safari: \(left)")
            pause(2)
            shot("safari")
            try require(left, "«Открыть в Safari» did not leave the app")
            throw XCTSkip("WebKit in the iOS Simulator does not use proxy configurations, so the page failed; the failure screen and «Открыть в Safari» were checked instead")
        }

        let trace = try pageText(timeout: 60) { $0.contains("loc=") }
        note("claude.ai/cdn-cgi/trace:\n\(trace)")
        shot("trace")
        let traced = value("ip", in: trace)
        try require(traced.hasPrefix(cherry), "claude.ai saw \(traced), not the hub's address")
        try require(value("loc", in: trace) == "LT", "claude.ai placed the browser in \(value("loc", in: trace)), not LT")
        try require(runner.isEmpty || traced != runner, "claude.ai saw the runner's own address")

        try go("api.ipify.org")
        let echo = try pageText(timeout: 45) { $0.contains(".") && !$0.contains("loc=") }
        note("api.ipify.org: \(echo)")
        try require(echo.contains(cherry), "api.ipify.org saw \(echo)")
        shot("ipify")

        try go("http://ip-api.com/line/?fields=query,countryCode")
        let plain = try pageText(timeout: 45) { $0.contains("LT") || $0.contains(self.cherry) }
        note("plain http ip-api.com: \(plain)")
        try require(plain.contains(cherry), "A plain http page saw \(plain)")
        shot("plain-http")

        try go("files.localhost")
        let files = try pageText(timeout: 45) { $0.contains("Directory listing") }
        note("files.localhost: \(files.prefix(300))")
        try require(files.contains("outbox"), "files.localhost did not list the person's files: \(files.prefix(300))")
        try require((addressButton.value as? String ?? "").contains("files.localhost"), "The address bar shows \(addressButton.value as? String ?? "?") for the person's files")
        shot("files")

        try go("https://claude.ai/login")
        let login = try pageText(timeout: 60) { text in
            ["Google", "email", "Email", "Claude", "Verify", "human"].contains { text.contains($0) }
        }
        note("claude.ai/login: \(login.prefix(400))")
        note("address: \(addressButton.value as? String ?? "?")")
        pause(3)
        shot("claude-login")
        setAppearance(.dark)
        pause(2)
        shot("claude-login-dark")
        setAppearance(.light)
        pause(1)

        tap(app.buttons["browser.close"])
        try require(waitGone(addressButton, timeout: 10), "Done did not close the browser")
        openSettings()
        let row = app.buttons["settings.open-claude"]
        if !row.exists {
            app.swipeUp()
        }
        tap(row)
        try require(addressButton.waitForExistence(timeout: 20), "Open claude.ai did not open the browser")
        try require(waitFor(60) { (self.addressButton.value as? String ?? "").contains("claude.ai") }, "The browser from Settings is not on claude.ai: \(addressButton.value as? String ?? "?")")
        _ = try? pageText(timeout: 30) { !$0.isEmpty }
        pause(2)
        shot("settings-claude")
        tap(app.buttons["browser.close"])
        try require(waitGone(addressButton, timeout: 10), "Done did not close the browser opened from Settings")
        shot("settings-after")
    }

    func testLinksOpenInside() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(state["scenario"] as? String == "probe", "Fake hub did not reset: \(state)")
        fake("POST", "/fake/connections", ["connections": [["name": "claude.ai Notion"], ["name": "linear", "url": "https://mcp.linear.app/mcp"]]])
        let started = fake("POST", "/fake/send", ["text": "Пришли ссылку на страницу"])
        let session = started["session_id"] as? String ?? ""
        let run = started["run_id"] as? String ?? ""
        try require(!session.isEmpty, "Fake hub did not start a chat: \(started)")
        try require(waitFor(30) { self.runStatus(run) == "completed" }, "The fake answer did not finish: \(runStatus(run))")

        launchHub(arguments: ["-AkaiOpenChat", session])
        let link = linkElement("example.com")
        try require(link.waitForExistence(timeout: 30), "No link in the chat answer")
        shot("chat-link")
        link.tap()
        try require(addressButton.waitForExistence(timeout: 15), "The chat link did not open the in-app browser")
        try require(waitFor(30) { (self.addressButton.value as? String ?? "").contains("example.com") }, "The browser is not on the link: \(addressButton.value as? String ?? "?")")
        try require(app.state == .runningForeground, "The link left the app")
        _ = try? pageText(timeout: 30) { $0.contains("domain") }
        shot("chat-link-browser")
        try go("example.org")
        try require(waitFor(30) { (self.addressButton.value as? String ?? "").contains("example.org") }, "The typed address did not open: \(addressButton.value as? String ?? "?")")
        shot("typed-address")
        tap(app.buttons["browser.close"])
        try require(waitGone(addressButton, timeout: 10), "Done did not close the browser")

        openSettings()
        let connections = button("Подключения", exact: true)
        for _ in 0..<5 where !(connections.exists && connections.isHittable) {
            app.swipeUp()
            pause(0.5)
        }
        tap(connections)
        let notion = element("Notion")
        try require(notion.waitForExistence(timeout: 30), "No Notion row in Connections")
        shot("connections")

        let logins = app.buttons.matching(NSPredicate(format: "label == %@", "Войти"))
        try require(waitFor(10) { logins.count >= 2 }, "Expected two sign-in buttons, found \(logins.count)")
        logins.element(boundBy: 0).tap()
        try require(addressButton.waitForExistence(timeout: 15), "The claude.ai connector sign-in did not open the in-app browser")
        try require(waitFor(30) { (self.addressButton.value as? String ?? "").contains("connector=Notion") }, "The connector page is wrong: \(addressButton.value as? String ?? "?")")
        try require(app.state == .runningForeground, "The connector sign-in left the app")
        shot("connector-claude")
        tap(app.buttons["browser.close"])
        try require(waitGone(addressButton, timeout: 10), "Done did not close the connector browser")

        let own = app.buttons.matching(NSPredicate(format: "label == %@", "Войти"))
        try require(waitFor(10) { own.count >= 2 }, "The own server lost its sign-in button")
        own.element(boundBy: 1).tap()
        try require(waitFor(30) { self.callbacks().contains { ($0["url"] as? String ?? "").contains("code=probe-code") } }, "The own server's callback did not reach the hub: \(callbacks())")
        try require(waitGone(addressButton, timeout: 15), "The sign-in browser did not close after the callback")
        try require(app.state == .runningForeground, "The own server sign-in left the app")
        pause(1.5)
        shot("connector-own-done")

        let manage = app.buttons["connections.manage"]
        try require(manage.waitForExistence(timeout: 10), "No Manage button for the Claude account's connectors")
        manage.tap()
        try require(addressButton.waitForExistence(timeout: 15), "Manage did not open the in-app browser")
        try require(waitFor(30) { (self.addressButton.value as? String ?? "").contains("claude.ai") }, "Manage is not on claude.ai: \(addressButton.value as? String ?? "?")")
        shot("connections-manage")
        tap(app.buttons["browser.close"])
        try require(waitGone(addressButton, timeout: 10), "Done did not close the Manage browser")
    }

    private var addressButton: XCUIElement {
        app.buttons["browser.address"]
    }

    private func go(_ text: String) throws {
        wait(addressButton).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let field = app.textFields["browser.address.field"]
        let focused = waitFor(5) { field.exists && (field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) }
        if !focused {
            shot("address-not-focused")
            tree("address-not-focused")
        }
        try require(focused, "A tap on the address bar did not put the cursor in it")
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        field.typeText(text + "\n")
        pause(1)
    }

    private func pageText(timeout: TimeInterval, until match: @escaping (String) -> Bool) throws -> String {
        var text = ""
        let found = waitFor(timeout) {
            text = self.webText()
            return match(text)
        }
        if !found {
            note("page text at timeout: \(text.prefix(600)); address \(addressButton.value as? String ?? "?")")
            tree("page-timeout")
        }
        try require(found, "The page did not show the expected text")
        return text
    }

    private func webText() -> String {
        let web = app.webViews.firstMatch
        guard web.exists else { return "" }
        let texts = web.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)
        return texts.joined(separator: "\n")
    }

    private func value(_ name: String, in trace: String) -> String {
        for line in trace.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private func linkElement(_ text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let link = app.links.matching(predicate).firstMatch
        if link.waitForExistence(timeout: 20) {
            return link
        }
        return app.staticTexts.matching(predicate).firstMatch
    }

    private func runStatus(_ run: String) -> String {
        let runs = fake("GET", "/fake/state")["runs"] as? [[String: Any]] ?? []
        return runs.first { $0["run_id"] as? String == run }?["status"] as? String ?? "unknown"
    }

    private func callbacks() -> [[String: Any]] {
        fake("GET", "/fake/state")["connection_callbacks"] as? [[String: Any]] ?? []
    }

    private func openSettings() {
        let settings = button("Настройки", exact: true)
        if !(settings.exists && settings.isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { settings.exists && settings.isHittable }
        }
        tap(settings)
        pause(1.5)
    }
}
