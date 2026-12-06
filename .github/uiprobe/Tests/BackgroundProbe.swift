import XCTest

final class BackgroundProbe: ProbeCase {
    private let chatA = "ses_one"
    private let chatB = "ses_two"
    private let inBackground = "Работает в фоне"
    private let working = "Claude работает"
    private let unread = "Не прочитано"
    private let started = "Запустил в фоне"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testWakeInOpenChat() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try enter("Собери проект в фоне")
        try tapSend()

        let shown = line.waitForExistence(timeout: 25)
        let answered = waitFor(20) { occurrences(started) >= 1 }
        note("line after the answer: exists=\(shown) label=«\(line.exists ? line.label : "-")»; fake: \(summary())")
        shot("background-line")
        try require(shown, "No background line after Claude started a command in the background")
        XCTAssertTrue(answered, "The answer that started the background command is not shown")
        XCTAssertTrue(line.label.contains("В фоне · Сборка проекта"), "Line label is «\(line.label)»")
        darkShot("background-line-dark")

        let wake = finish(chatA, hold: true)
        let live = waitFor(25) { stepLabels().contains { $0.contains("Проверяю результат") } }
        let gone = waitGone(line, timeout: 15)
        let caption = wakeCaption.waitForExistence(timeout: 10)
        note("wake \(wake): live steps=\(live) \(stepLabels()), line gone=\(gone), caption=\(caption)")
        shot("wake-live")
        XCTAssertTrue(live, "The wake run's steps are not shown live in the open chat")
        XCTAssertTrue(gone, "The background line stayed after the command finished")
        XCTAssertTrue(caption, "The wake answer has no «Фоновая работа завершена» caption")
        XCTAssertTrue(stopButton.exists, "The composer shows no stop button while Claude answers after waking up")

        release(run: wake)
        let finished = waitFor(30) { status(wake) == "completed" }
        let answer = marker(wake)
        let drawn = waitFor(25) { occurrences(answer) >= 1 }
        pause(3)
        let count = occurrences(answer)
        let order = layout(before: started, caption: wakeCaption, after: answer)
        let read = waitFor(10) { session(chatA)["unread"] as? Bool == false }
        note("wake answer «\(answer)» x\(count), order=\(order), unread cleared=\(read); fake: \(summary())")
        shot("wake-done")
        XCTAssertTrue(finished, "Fake hub: the wake run did not finish")
        XCTAssertTrue(drawn, "The wake answer is not shown")
        XCTAssertEqual(count, 1, "The wake answer is shown \(count) times")
        XCTAssertTrue(order, "The wake answer is not a separate message after the answer that started the command")
        XCTAssertTrue(read, "The open chat stayed unread on the server after the wake answer")
        darkShot("wake-done-dark")
    }

    func testWakeInClosedChat() throws {
        try resetFake()
        let first = send(chatA, "Собери проект в фоне")
        try require(waitFor(20) { status(first) == "completed" && tasks(chatA).count == 1 }, "Fake hub: no background command in \(chatA): \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatB])
        openDrawer(showing: chatA)
        let marked = waitFor(20) { value(of: row(chatA)) == inBackground }
        note("row with background work: «\(value(of: row(chatA)))»")
        shot("sidebar-background")
        XCTAssertTrue(marked, "Row should say «\(inBackground)», got «\(value(of: row(chatA)))»")
        darkShot("sidebar-background-dark")

        let wake = finish(chatA, hold: true)
        let busy = waitFor(20) { value(of: row(chatA)) == working }
        note("row while the closed chat's wake run works: «\(value(of: row(chatA)))»")
        shot("sidebar-wake-working")
        XCTAssertTrue(busy, "Row should say «\(working)» while Claude answers after waking up, got «\(value(of: row(chatA)))»")

        release(run: wake)
        let finished = waitFor(30) { status(wake) == "completed" }
        let flagged = waitFor(20) { value(of: row(chatA)) == unread }
        note("row after the wake answer: «\(value(of: row(chatA)))»; fake: \(summary())")
        shot("sidebar-unread")
        XCTAssertTrue(finished, "Fake hub: the wake run did not finish")
        XCTAssertTrue(flagged, "Row should say «\(unread)» after Claude answered in a closed chat, got «\(value(of: row(chatA)))»")
        darkShot("sidebar-unread-dark")

        enterChat(chatA)
        let answer = marker(wake)
        let drawn = waitFor(20) { occurrences(answer) >= 1 }
        let caption = wakeCaption.waitForExistence(timeout: 10)
        let order = layout(before: started, caption: wakeCaption, after: answer)
        let read = waitFor(10) { session(chatA)["unread"] as? Bool == false }
        note("history: answer x\(occurrences(answer)), caption=\(caption), order=\(order), unread cleared=\(read)")
        shot("wake-history")
        XCTAssertTrue(drawn, "The wake answer is not in the chat's history")
        XCTAssertEqual(occurrences(answer), 1, "The wake answer is shown more than once")
        XCTAssertTrue(caption, "The wake answer from history has no caption")
        XCTAssertTrue(order, "The wake answer from history is not a separate message after the answer that started the command")
        XCTAssertTrue(read, "Opening the chat did not clear unread on the server")
        XCTAssertFalse(line.exists, "A background line is shown although the command finished")
        darkShot("wake-history-dark")
    }

    func testOpenDuringWake() throws {
        try resetFake()
        let first = send(chatA, "Собери проект в фоне")
        try require(waitFor(20) { status(first) == "completed" && tasks(chatA).count == 1 }, "Fake hub: no background command in \(chatA): \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatB])
        pause(2)
        let wake = finish(chatA, hold: true)
        try require(waitFor(15) { stepsOf(wake) >= 2 }, "Fake hub: the wake run made no steps: \(summary())")
        openDrawer(showing: chatA)
        _ = waitFor(15) { value(of: row(chatA)) == working }
        enterChat(chatA)

        let live = waitFor(25) { stepLabels().contains { $0.contains("Проверяю результат") } }
        let early = stepTotal()
        let grew = waitFor(20) { stepTotal() > early }
        note("opened during wake: steps \(early) → \(stepTotal()) \(stepLabels()), caption=\(wakeCaption.exists)")
        shot("opened-during-wake")
        XCTAssertTrue(live, "Opening the chat during the wake run shows none of its steps")
        XCTAssertTrue(grew, "The wake run's steps did not grow in the opened chat")
        XCTAssertTrue(wakeCaption.exists, "The live wake answer has no caption")

        release(run: wake)
        let answer = marker(wake)
        let drawn = waitFor(30) { status(wake) == "completed" && occurrences(marker(wake)) >= 1 }
        pause(3)
        note("answer «\(marker(wake))» x\(occurrences(marker(wake)))")
        shot("opened-during-wake-done")
        XCTAssertTrue(drawn, "The wake answer is not shown after release")
        XCTAssertEqual(occurrences(marker(wake)), 1, "The wake answer «\(answer)» is shown \(occurrences(marker(wake))) times")
    }

    func testStopBackground() throws {
        try resetFake()
        let first = send(chatA, "Собери проект в фоне")
        try require(waitFor(20) { status(first) == "completed" && tasks(chatA).count == 1 }, "Fake hub: no background command in \(chatA): \(summary())")
        fake("POST", "/fake/background", ["session_id": chatA, "description": "Прогон тестов (npm test)", "ago": 95])

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let shown = line.waitForExistence(timeout: 20)
        note("line with two commands: «\(line.exists ? line.label : "-")»")
        shot("two-commands")
        try require(shown, "No background line for two commands")
        XCTAssertTrue(line.label.contains("2 команды"), "Line label is «\(line.label)»")

        line.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "background-task")
        let listed = waitFor(10) { rows.count == 2 }
        note("sheet rows: \(rows.count)")
        shot("sheet")
        XCTAssertTrue(listed, "The background work sheet should list 2 commands, got \(rows.count)")
        darkShot("sheet-dark")

        let firstTask = tasks(chatA).first?["task_id"] as? String ?? ""
        tap(app.buttons.matching(identifier: "background-stop-\(firstTask)").firstMatch)
        let one = waitFor(10) { tasks(chatA).count == 1 && rows.count == 1 }
        note("after stopping \(firstTask): fake tasks \(tasks(chatA).count), rows \(rows.count)")
        shot("sheet-one-left")
        XCTAssertTrue(one, "Stopping one command should leave one in the hub and in the sheet")

        let done = button("Готово", exact: true)
        if done.waitForExistence(timeout: 5) {
            done.tap()
        }
        _ = waitFor(5) { line.exists && line.isHittable }
        XCTAssertTrue(line.label.contains("Прогон тестов"), "After stopping one, the line is «\(line.label)»")

        tap(app.buttons.matching(identifier: "background-stop").firstMatch)
        let gone = waitGone(line, timeout: 10)
        let cleared = waitFor(10) { tasks(chatA).isEmpty }
        pause(4)
        let wakes = allRuns().filter { $0["kind"] as? String == "wake" }.count
        note("after stopping all: line gone=\(gone), fake tasks \(tasks(chatA).count), wake runs \(wakes)")
        shot("stopped")
        XCTAssertTrue(gone, "The background line stayed after Stop")
        XCTAssertTrue(cleared, "The hub still has background commands after Stop")
        XCTAssertEqual(wakes, 0, "Stopping background work must not wake Claude")
    }

    func testStopTurnKeepsBackground() throws {
        try resetFake()
        let first = send(chatA, "Собери проект в фоне")
        try require(waitFor(20) { status(first) == "completed" && tasks(chatA).count == 1 }, "Fake hub: no background command in \(chatA): \(summary())")
        let turn = send(chatA, "Разбери логи сервера за неделю, это долго")
        try require(waitFor(15) { status(turn) == "running" }, "Fake hub: the turn is not running: \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let attached = waitFor(30) { !stepLabels().isEmpty && stopButton.exists }
        let shown = line.waitForExistence(timeout: 10)
        note("turn attached=\(attached), line=\(shown)")
        shot("turn-and-background")
        try require(attached, "The running turn is not shown")
        XCTAssertTrue(shown, "No background line while a turn runs")

        tap(stopButton)
        let cancelled = waitFor(15) { status(turn) == "cancelled" }
        pause(2)
        note("after Stop: turn \(status(turn)), fake tasks \(tasks(chatA).count), line=\(line.exists)")
        shot("turn-stopped")
        XCTAssertTrue(cancelled, "Fake hub: Stop did not cancel the turn")
        XCTAssertEqual(tasks(chatA).count, 1, "Stopping the turn stopped background work too")
        XCTAssertTrue(line.exists, "The background line disappeared after stopping the turn")
        darkShot("turn-stopped-dark")
    }

    private var line: XCUIElement {
        app.buttons.matching(identifier: "background-line").firstMatch
    }

    private var wakeCaption: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message-wake").firstMatch
    }

    private var stopButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", "Остановить")).firstMatch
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

    private func layout(before first: String, caption: XCUIElement, after answer: String) -> Bool {
        guard caption.exists else { return false }
        let top = nodes { $0.label.contains(first) && $0.frame.height > 0 }.map(\.frame.minY).min()
        let bottom = nodes { $0.label.contains(answer) && $0.frame.height > 0 }.map(\.frame.minY).max()
        guard let top, let bottom else { return false }
        let mark = caption.frame.minY
        return top < mark && mark < bottom
    }

    private func row(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        if found.exists {
            return found
        }
        return app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func value(of element: XCUIElement) -> String {
        guard element.exists else { return "<missing>" }
        guard let value = element.value else { return "" }
        return "\(value)"
    }

    private func openDrawer(showing session: String) {
        let target = row(session)
        if target.exists, target.isHittable {
            return
        }
        let menu = button("Чаты", exact: true)
        if menu.waitForExistence(timeout: 5), menu.isHittable {
            menu.tap()
        }
        _ = waitFor(5) { row(session).exists && row(session).isHittable }
        pause(0.5)
    }

    private func enterChat(_ session: String) {
        for attempt in 1...3 {
            tap(row(session))
            if waitFor(4, { !(row(session).exists && row(session).isHittable) }) {
                break
            }
            note("chat \(session) did not open after tap \(attempt)")
        }
        pause(1.5)
    }

    private func enter(_ text: String) throws {
        let field = composer
        try require(field.waitForExistence(timeout: 15), "No composer text field")
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.8)
    }

    private func tapSend() throws {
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

    private func nodes(_ match: (XCUIElementSnapshot) -> Bool) -> [XCUIElementSnapshot] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [XCUIElementSnapshot] = []
        func visit(_ node: XCUIElementSnapshot) {
            if match(node) {
                found.append(node)
            }
            for child in node.children {
                visit(child)
            }
        }
        visit(root)
        return found
    }

    private func stepLabels() -> [String] {
        var rows: [(y: CGFloat, label: String)] = []
        for node in nodes({ $0.identifier == "tool-step" }) where node.frame.height > 0 {
            if let index = rows.firstIndex(where: { abs($0.y - node.frame.midY) < 6 }) {
                if node.label.count > rows[index].label.count {
                    rows[index].label = node.label
                }
            } else {
                rows.append((y: node.frame.midY, label: node.label))
            }
        }
        return rows.sorted { $0.y < $1.y }.map { $0.label }
    }

    private func stepTotal() -> Int {
        let counter = try? NSRegularExpression(pattern: "(\\d+)\\s+(шаг|step)", options: [.caseInsensitive])
        var counted = 0
        for node in nodes({ !$0.label.isEmpty && $0.identifier != "tool-step" }) {
            let label = node.label
            let range = NSRange(label.startIndex..., in: label)
            guard let match = counter?.firstMatch(in: label, range: range), let digits = Range(match.range(at: 1), in: label) else { continue }
            counted = max(counted, Int(label[digits]) ?? 0)
        }
        return max(counted, stepLabels().count)
    }

    private func occurrences(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        let width = screen.width
        var frames: [CGRect] = []
        let found = nodes { node in
            node.label.contains(text) || ((node.value as? String)?.contains(text) ?? false)
        }
        for node in found where node.frame.height > 0 && node.frame.midX > 0 && node.frame.midX < width {
            if !frames.contains(where: { $0.intersects(node.frame) }) {
                frames.append(node.frame)
            }
        }
        return frames.count
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe", "join": true])
        try require(state["scenario"] as? String == "probe", "Fake hub did not reset: \(state)")
    }

    private func send(_ session: String, _ text: String) -> String {
        let started = fake("POST", "/fake/send", ["session_id": session, "text": text])
        let run = started["run_id"] as? String ?? ""
        note("fake send to \(session): «\(text)» → \(run) \(started["status"] ?? "?") \(started["behaviour"] ?? "?")")
        return run
    }

    private func finish(_ session: String, hold: Bool) -> String {
        let woke = fake("POST", "/fake/background/finish", ["session_id": session, "hold": hold])
        note("fake background finished in \(session): \(woke)")
        return woke["run_id"] as? String ?? ""
    }

    private func release(run: String) {
        note("fake release \(run): \(fake("POST", "/fake/release", ["run_id": run])["released"] ?? "?")")
    }

    private func state() -> [String: Any] {
        fake("GET", "/fake/state")
    }

    private func allRuns() -> [[String: Any]] {
        state()["runs"] as? [[String: Any]] ?? []
    }

    private func session(_ id: String) -> [String: Any] {
        (state()["sessions"] as? [[String: Any]] ?? []).first { $0["id"] as? String == id } ?? [:]
    }

    private func tasks(_ id: String) -> [[String: Any]] {
        session(id)["background"] as? [[String: Any]] ?? []
    }

    private func runInfo(_ run: String) -> [String: Any] {
        allRuns().first { $0["run_id"] as? String == run } ?? [:]
    }

    private func status(_ run: String) -> String {
        runInfo(run)["status"] as? String ?? "unknown"
    }

    private func stepsOf(_ run: String) -> Int {
        runInfo(run)["steps"] as? Int ?? -1
    }

    private func marker(_ run: String) -> String {
        let output = runInfo(run)["output"] as? String ?? ""
        let line = output.split(separator: "\n").first.map(String.init) ?? ""
        return String(line.prefix(40))
    }

    private func summary() -> String {
        allRuns().map { item in
            let session = item["session_id"] as? String ?? "?"
            let status = item["status"] as? String ?? "?"
            let kind = item["kind"] as? String ?? "?"
            return "\(session):\(kind):\(status)"
        }.joined(separator: " ")
    }
}
