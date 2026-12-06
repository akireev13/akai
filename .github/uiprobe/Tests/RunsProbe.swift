import XCTest

final class RunsProbe: ProbeCase {
    private struct Stop: Error, CustomStringConvertible {
        let description: String
    }

    private final class Reply: @unchecked Sendable {
        var object: [String: Any] = [:]
    }

    private let chatA = "ses_one"
    private let chatB = "ses_two"
    private let working = "Claude работает"
    private let waiting = "Ждёт вашего ответа"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testQueuedAndAttachOnOpen() throws {
        try resetFake()
        let first = send(chatA, "Разбери логи сервера за неделю, это долго")
        let second = send(chatA, "И добавь итог одной строкой")
        let ready = waitFor(15) { status(first) == "running" && status(second) == "queued" }
        note("fake before launch: \(summary())")
        try require(ready, "Fake hub: the first run should be running and the second queued")

        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        let rowA = row(chatA)
        try require(rowA.waitForExistence(timeout: 30), "No sidebar row chat-row-\(chatA)")
        let busy = waitFor(20) { value(of: row(chatA)) == working }
        note("row value with running + queued runs: «\(value(of: rowA))»")
        shot("sidebar-working")
        XCTAssertTrue(busy, "Row should say «\(working)», got «\(value(of: rowA))»")
        darkShot("sidebar-working-dark")

        row(chatA).tap()
        pause(1.5)
        let attached = waitFor(30) { !stepLabels().isEmpty }
        let early = stepLabels()
        let earlyTotal = stepTotal()
        note("steps after opening: \(earlyTotal) total, shown \(early); fake steps \(steps(first))")
        shot("attached")
        try require(attached, "No tool-step rows after opening a chat with a running run")
        XCTAssertEqual(Set(early).count, early.count, "Tool steps are shown twice: \(early)")
        let growing = grew(from: early, total: earlyTotal, timeout: 25)
        let later = stepLabels()
        note("steps later: \(stepTotal()) total, shown \(later)")
        shot("steps-grew")
        XCTAssertTrue(growing, "tool-step rows did not grow while the run kept going")

        let caption = queuedCaption
        let queued = caption.waitForExistence(timeout: 15)
        note("queued caption: exists=\(queued) label=«\(caption.exists ? caption.label : "-")»")
        shot("queued")
        XCTAssertTrue(queued, "The second bubble has no «В очереди» caption")
        if queued {
            XCTAssertTrue(caption.label.contains("В очереди"), "Queued caption label is «\(caption.label)»")
        }
        darkShot("queued-dark")

        release(run: first)
        let gone = waitGone(caption, timeout: 40)
        note("caption gone after release: \(gone); fake: \(summary())")
        shot("released")
        XCTAssertTrue(gone, "«В очереди» stayed after the first run finished")

        let finished = waitFor(45) { status(second) == "completed" }
        XCTAssertTrue(finished, "Fake hub: the second run did not finish: \(summary())")
        let firstAnswer = marker(first)
        let secondAnswer = marker(second)
        let firstShown = waitFor(25) { occurrences(firstAnswer) >= 1 }
        let secondShown = waitFor(25) { occurrences(secondAnswer) >= 1 }
        pause(2)
        note("answers: «\(firstAnswer)» x\(occurrences(firstAnswer)), «\(secondAnswer)» x\(occurrences(secondAnswer))")
        shot("both-answers")
        XCTAssertTrue(firstShown, "The first run's answer is not shown")
        XCTAssertTrue(secondShown, "The queued run's answer is not shown")
        XCTAssertEqual(occurrences(firstAnswer), 1, "The first answer is shown more than once")
        XCTAssertEqual(occurrences(secondAnswer), 1, "The second answer is shown more than once")
        XCTAssertFalse(queuedCaption.exists, "A «В очереди» caption is still shown after both runs ended")

        openDrawer(showing: chatA)
        let idle = waitFor(25) { value(of: row(chatA)).isEmpty }
        note("row value after the runs: «\(value(of: row(chatA)))»")
        shot("sidebar-idle")
        XCTAssertTrue(idle, "Row value should be empty after the runs end, got «\(value(of: row(chatA)))»")
    }

    func testAttachAfterRelaunch() throws {
        try resetFake()
        let run = send(chatA, "Собери сводку по ошибкам за неделю, это долго")
        try require(waitFor(15) { status(run) == "running" }, "Fake hub: the run is not running: \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let attached = waitFor(30) { !stepLabels().isEmpty }
        let before = stepLabels()
        let beforeTotal = stepTotal()
        note("steps before relaunch: \(beforeTotal) total, shown \(before); fake steps \(steps(run))")
        shot("before-relaunch")
        try require(attached, "No tool-step rows in the chat opened with -AkaiOpenChat")

        app.terminate()
        pause(4)
        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let back = waitFor(30) { !stepLabels().isEmpty }
        let early = stepLabels()
        let earlyTotal = stepTotal()
        note("steps after relaunch: \(earlyTotal) total, shown \(early); fake steps \(steps(run))")
        shot("after-relaunch")
        try require(back, "No tool-step rows after relaunch")
        XCTAssertEqual(Set(early).count, early.count, "Tool steps are shown twice after relaunch: \(early)")
        XCTAssertGreaterThanOrEqual(earlyTotal, beforeTotal, "Fewer steps after relaunch than before it: the run was not replayed from the start")
        let growing = grew(from: early, total: earlyTotal, timeout: 25)
        note("steps later: \(stepTotal()) total, shown \(stepLabels())")
        shot("growing")
        XCTAssertTrue(growing, "tool-step rows did not grow after relaunch")
        darkShot("after-relaunch-dark")

        release(run: run)
        let finished = waitFor(30) { status(run) == "completed" }
        let answer = marker(run)
        let shown = waitFor(25) { occurrences(answer) >= 1 }
        pause(4)
        let count = occurrences(answer)
        note("answer «\(answer)» shown \(count) times; fake: \(summary())")
        shot("answer")
        XCTAssertTrue(finished, "Fake hub: the run did not finish")
        XCTAssertTrue(shown, "The answer is not shown after release")
        XCTAssertEqual(count, 1, "The answer is shown \(count) times")
    }

    func testTwoChatsAtOnce() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try enter("Collect the weekly report, hold")
        try tapSend()
        let runA = waitForRun(in: chatA)
        let startedA = waitFor(30) { !stepLabels().isEmpty }
        let leftA = stepLabels()
        let leftTotal = stepTotal()
        note("chat A: run \(runA) steps \(leftTotal), shown \(leftA); fake: \(summary())")
        shot("chat-a-working")
        try require(startedA, "No tool-step rows in chat A after sending a hold message")

        openChat(chatB)
        try enter("Check the build logs, hold")
        try tapSend()
        let runB = waitForRun(in: chatB)
        let startedB = waitFor(30) { !stepLabels().isEmpty }
        note("chat B: run \(runB) steps \(stepLabels().count)")
        shot("chat-b-working")
        XCTAssertTrue(startedB, "No tool-step rows in chat B after sending a hold message")

        let parallel = waitFor(15) { status(runA) == "running" && status(runB) == "running" }
        note("both running: \(parallel); fake: \(summary())")
        XCTAssertTrue(parallel, "Fake hub: both runs should be running at once")

        openDrawer(showing: chatA)
        let rowsBusy = waitFor(20) { value(of: row(chatA)) == working && value(of: row(chatB)) == working }
        note("rows: A «\(value(of: row(chatA)))» B «\(value(of: row(chatB)))»")
        shot("sidebar-both-working")
        XCTAssertTrue(rowsBusy, "Both rows should say «\(working)»")
        darkShot("sidebar-both-working-dark")

        row(chatA).tap()
        pause(1.5)
        let moreA = grew(from: leftA, total: leftTotal, timeout: 25)
        note("chat A on return: \(stepTotal()) steps, shown \(stepLabels()) (left with \(leftTotal)); fake steps \(steps(runA))")
        shot("chat-a-again")
        XCTAssertTrue(moreA, "Chat A shows no new steps after coming back to it")

        release(session: chatA)
        release(session: chatB)
        let done = waitFor(40) { status(runA) == "completed" && status(runB) == "completed" }
        XCTAssertTrue(done, "Fake hub: the runs did not finish: \(summary())")
        let answerA = marker(runA)
        let answerB = marker(runB)
        let shownA = waitFor(25) { occurrences(answerA) >= 1 }
        note("chat A answer «\(answerA)» x\(occurrences(answerA)), chat B answer here x\(occurrences(answerB))")
        shot("chat-a-answer")
        XCTAssertTrue(shownA, "Chat A does not show its answer")
        XCTAssertEqual(occurrences(answerB), 0, "Chat B's answer leaked into chat A")

        openChat(chatB)
        let shownB = waitFor(25) { occurrences(answerB) >= 1 }
        note("chat B answer «\(answerB)» x\(occurrences(answerB))")
        shot("chat-b-answer")
        XCTAssertTrue(shownB, "Chat B does not show its answer")
        XCTAssertEqual(occurrences(answerB), 1, "Chat B's answer is shown more than once")
        XCTAssertEqual(occurrences(answerA), 0, "Chat A's answer leaked into chat B")
    }

    func testQuestionFromEarlierRun() throws {
        try resetFake()
        let first = send(chatA, "Подготовь отчёт по логам, но сначала задай вопрос про формат")
        let second = send(chatA, "И пришли итог одной строкой")
        let asked = waitFor(15) { status(first) == "waiting_for_approval" && status(second) == "queued" }
        note("fake before launch: \(summary())")
        try require(asked, "Fake hub: the first run should wait on a question while the second is queued")
        let card = pendingQuestion(first)
        try require(!card.question.isEmpty && !card.choices.isEmpty, "Fake hub reported no pending question")

        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        let rowA = row(chatA)
        try require(rowA.waitForExistence(timeout: 30), "No sidebar row chat-row-\(chatA)")
        let asking = waitFor(20) { value(of: row(chatA)) == waiting }
        note("row value while a question is open: «\(value(of: rowA))»")
        shot("sidebar-waiting")
        XCTAssertTrue(asking, "Row should say «\(waiting)», got «\(value(of: rowA))»")
        row(chatA).tap()
        pause(1.5)

        let question = element(card.question)
        let visible = question.waitForExistence(timeout: 30)
        let choice = button(card.choices[0], exact: true)
        let answerable = choice.waitForExistence(timeout: 10)
        note("card: question=\(visible) choice «\(card.choices[0])»=\(answerable) queued caption=\(queuedCaption.exists)")
        shot("card")
        darkShot("card-dark")
        try require(visible, "The earlier run's question «\(card.question)» is not shown")
        try require(answerable, "No button «\(card.choices[0])» on the question card")

        choice.tap()
        let firstDone = waitFor(30) { status(first) == "completed" }
        let secondDone = waitFor(40) { status(second) == "completed" }
        note("after answering: \(summary())")
        XCTAssertTrue(firstDone, "Fake hub: the first run did not finish after the answer")
        XCTAssertTrue(secondDone, "Fake hub: the queued run did not run after the first one")
        let firstAnswer = marker(first)
        let secondAnswer = marker(second)
        let shownFirst = waitFor(25) { occurrences(firstAnswer) >= 1 }
        let shownSecond = waitFor(25) { occurrences(secondAnswer) >= 1 }
        pause(2)
        note("answers: «\(firstAnswer)» x\(occurrences(firstAnswer)), «\(secondAnswer)» x\(occurrences(secondAnswer))")
        shot("answered")
        XCTAssertTrue(shownFirst, "The answered run's reply is not shown")
        XCTAssertTrue(shownSecond, "The queued run's reply is not shown")
        XCTAssertFalse(choice.exists && choice.isHittable, "The question card still offers its choices after the answer")
    }

    func testSendWhileWorking() throws {
        try resetFake()
        let run = send(chatA, "Проверь все логи за месяц, это долго")
        try require(waitFor(15) { status(run) == "running" }, "Fake hub: the run is not running")

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try require(waitFor(30) { !stepLabels().isEmpty }, "No tool-step rows in the opened chat")
        try enter("Add a one-line summary at the end")
        let stop = stopButton
        let sendButton = button("Отправить", exact: true)
        let both = waitFor(5) { stop.exists && sendButton.exists }
        note("while working with text: stop=\(stop.exists) send=\(sendButton.exists)")
        shot("typing-while-working")
        darkShot("typing-while-working-dark")
        XCTAssertTrue(stop.exists, "No stop button («Остановить» / «Стоп») while Claude works")
        XCTAssertTrue(sendButton.exists, "No «Отправить» while Claude works and text is typed")
        try require(both, "Stop and Send are not both shown")

        sendButton.tap()
        let caption = queuedCaption
        let queued = caption.waitForExistence(timeout: 15)
        let follow = waitForRun(in: chatA, after: run)
        note("after send: caption=\(queued) follow-up run \(follow) status \(status(follow)); fake: \(summary())")
        shot("queued-bubble")
        XCTAssertTrue(queued, "The new bubble has no «В очереди» caption")
        XCTAssertEqual(status(follow), "queued", "Fake hub: the message sent while working should be queued")
        XCTAssertTrue(element("Add a one-line summary").exists, "The sent text is not shown as a bubble")

        release(run: run)
        let finished = waitFor(45) { status(follow) == "completed" }
        let gone = waitGone(caption, timeout: 30)
        let answer = marker(follow)
        let shown = waitFor(25) { occurrences(answer) >= 1 }
        note("after release: caption gone=\(gone) answer «\(answer)» x\(occurrences(answer))")
        shot("follow-up-answer")
        XCTAssertTrue(finished, "Fake hub: the follow-up run did not finish")
        XCTAssertTrue(gone, "«В очереди» stayed after the follow-up started")
        XCTAssertTrue(shown, "The follow-up answer is not shown")
    }

    private var queuedCaption: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message-queued").firstMatch
    }

    private var stopButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Остановить", "Стоп")).firstMatch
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

    private func openChat(_ session: String) {
        openDrawer(showing: session)
        tap(row(session))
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

    private func grew(from before: [String], total: Int, timeout: TimeInterval) -> Bool {
        waitFor(timeout) {
            let now = stepLabels()
            return stepTotal() > total || now.count > before.count || now.contains { !before.contains($0) }
        }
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

    private func waitFor(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() {
                return true
            }
            pause(0.5)
        } while Date() < deadline
        return condition()
    }

    private func require(_ condition: Bool, _ message: String) throws {
        guard condition else {
            note("STOP \(message)")
            tree("stop")
            shot("stop")
            throw Stop(description: message)
        }
    }

    @discardableResult
    private func fake(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> [String: Any] {
        guard let base = hubURL, let url = URL(string: base + path) else { return [:] }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let done = DispatchSemaphore(value: 0)
        let reply = Reply()
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                reply.object = object
            } else if let error {
                reply.object = ["transport_error": error.localizedDescription]
            }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 20)
        return reply.object
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(state["scenario"] as? String == "probe", "Fake hub did not reset: \(state)")
    }

    private func send(_ session: String, _ text: String) -> String {
        let started = fake("POST", "/fake/send", ["session_id": session, "text": text])
        let run = started["run_id"] as? String ?? ""
        note("fake send to \(session): «\(text)» → \(run) \(started["status"] ?? "?")")
        return run
    }

    private func release(run: String) {
        note("fake release \(run): \(fake("POST", "/fake/release", ["run_id": run])["released"] ?? "?")")
    }

    private func release(session: String) {
        note("fake release \(session): \(fake("POST", "/fake/release", ["session_id": session])["released"] ?? "?")")
    }

    private func allRuns() -> [[String: Any]] {
        fake("GET", "/fake/state")["runs"] as? [[String: Any]] ?? []
    }

    private func runInfo(_ run: String) -> [String: Any] {
        allRuns().first { $0["run_id"] as? String == run } ?? [:]
    }

    private func status(_ run: String) -> String {
        runInfo(run)["status"] as? String ?? "unknown"
    }

    private func steps(_ run: String) -> Int {
        runInfo(run)["steps"] as? Int ?? -1
    }

    private func marker(_ run: String) -> String {
        let output = runInfo(run)["output"] as? String ?? ""
        let line = output.split(separator: "\n").first.map(String.init) ?? ""
        return String(line.prefix(40))
    }

    private func pendingQuestion(_ run: String) -> (question: String, choices: [String]) {
        let pending = runInfo(run)["pending"] as? [[String: Any]] ?? []
        let card = pending.first ?? [:]
        return (card["question"] as? String ?? "", card["choices"] as? [String] ?? [])
    }

    private func waitForRun(in session: String, after previous: String? = nil) -> String {
        var found = ""
        _ = waitFor(15) {
            let runs = allRuns().filter { $0["session_id"] as? String == session }
            let ids = runs.compactMap { $0["run_id"] as? String }
            if let previous, let index = ids.firstIndex(of: previous) {
                found = ids.count > index + 1 ? ids[ids.count - 1] : ""
            } else {
                found = ids.last ?? ""
            }
            return !found.isEmpty
        }
        return found
    }

    private func summary() -> String {
        allRuns().map { item in
            let session = item["session_id"] as? String ?? "?"
            let status = item["status"] as? String ?? "?"
            let behaviour = item["behaviour"] as? String ?? "?"
            let steps = item["steps"] as? Int ?? 0
            return "\(session):\(behaviour):\(status):\(steps)"
        }.joined(separator: " ")
    }
}
