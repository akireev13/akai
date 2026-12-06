import XCTest
#if canImport(UIKit)
import UIKit
#endif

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

        enterChat(chatA)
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
        let back = waitFor(30) { stepLabels().contains { !$0.contains("slow query") } }
        let replayed = waitFor(3) { stepTotal() >= beforeTotal }
        let early = stepLabels()
        let earlyTotal = stepTotal()
        note("steps after relaunch: \(earlyTotal) total, shown \(early); fake steps \(steps(run))")
        shot("after-relaunch")
        try require(back, "No steps of the running answer after relaunch")
        XCTAssertEqual(Set(early).count, early.count, "Tool steps are shown twice after relaunch: \(early)")
        XCTAssertTrue(replayed, "Fewer steps after relaunch (\(earlyTotal)) than before it (\(beforeTotal)): the run was not replayed from the start")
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

        enterChat(chatA)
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
        enterChat(chatA)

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

    func testJoinWhileWorking() throws {
        try resetFake(join: true)
        let run = send(chatA, "Проверь все логи за месяц, это долго")
        try require(waitFor(15) { status(run) == "running" }, "Fake hub: the run is not running")
        holdJoins(true)

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try require(waitFor(30) { !stepLabels().isEmpty }, "No tool-step rows in the opened chat")
        let text = "Also check the 502 errors"
        let ack = "Учту и это"
        let runsBefore = allRuns().count
        try enter(text)
        try tapSend()
        let caption = joiningCaption
        let joining = caption.waitForExistence(timeout: 10)
        let pending = waitFor(10) { pendingJoins() == 1 }
        note("after send: joining caption=\(joining) label=«\(caption.exists ? caption.label : "-")» queued caption=\(queuedCaption.exists) pending joins \(pendingJoins()); fake: \(summary())")
        shot("joining")
        XCTAssertTrue(joining, "The message sent while Claude works has no «Claude прочтёт после текущего шага» caption")
        if joining {
            XCTAssertTrue(caption.label.contains("Claude прочтёт"), "Joining caption label is «\(caption.label)»")
        }
        XCTAssertFalse(queuedCaption.exists, "A message that joined the running answer says «В очереди»")
        XCTAssertTrue(pending, "Fake hub: the message did not join the running answer")
        XCTAssertEqual(allRuns().count, runsBefore, "Fake hub: the message started a separate run instead of joining: \(summary())")
        darkShot("joining-dark")

        holdJoins(false)
        let read = waitGone(caption, timeout: 20)
        let continued = waitFor(20) { occurrences(ack) >= 1 }
        pause(1)
        let order = layout(bubble: text, below: ack)
        let drawn = painted(ack)
        note("after Claude read it: caption gone=\(read) continued=\(continued) steps above=\(order.stepsAbove) text below=\(order.textBelow) drawn=\(drawn)")
        shot("joined")
        XCTAssertTrue(read, "The joining caption stayed after Claude read the message")
        XCTAssertTrue(continued, "The answer did not continue after the joined message")
        XCTAssertTrue(order.stepsAbove, "The answer so far is not above the joined message")
        XCTAssertTrue(order.textBelow, "The continued answer is not below the joined message")
        XCTAssertTrue(drawn, "The continued answer is laid out but not drawn on screen")

        release(run: run)
        let finished = waitFor(40) { status(run) == "completed" }
        let answer = marker(run)
        let shown = waitFor(25) { occurrences(answer) >= 1 }
        pause(3)
        let final = layout(bubble: text, below: ack)
        note("finished: answer «\(answer)» x\(occurrences(answer)), bubble x\(bubbles(text)), steps above=\(final.stepsAbove) text below=\(final.textBelow); fake: \(summary())")
        shot("joined-answer")
        darkShot("joined-answer-dark")
        XCTAssertTrue(finished, "Fake hub: the run did not finish")
        XCTAssertTrue(shown, "The answer is not shown after the run finished")
        XCTAssertEqual(bubbles(text), 1, "The joined message is shown \(bubbles(text)) times")
        XCTAssertEqual(occurrences(ack), 1, "The continued answer is shown \(occurrences(ack)) times")
        XCTAssertTrue(final.stepsAbove && final.textBelow, "The order broke when the run finished")
        XCTAssertFalse(joiningCaption.exists, "The joining caption is still shown after the run ended")

        app.terminate()
        pause(3)
        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let back = waitFor(30) { occurrences(ack) >= 1 }
        pause(1)
        let again = layout(bubble: text, below: ack)
        note("after relaunch: shown=\(back) bubble x\(bubbles(text)) steps above=\(again.stepsAbove) text below=\(again.textBelow)")
        shot("joined-after-relaunch")
        XCTAssertTrue(back, "The continued answer is missing after relaunch")
        XCTAssertEqual(bubbles(text), 1, "The joined message is shown \(bubbles(text)) times after relaunch")
        XCTAssertTrue(again.stepsAbove && again.textBelow, "The history order differs after relaunch")
    }

    private func painted(_ text: String) -> Bool {
        guard let node = nodes({ $0.label.contains(text) && $0.frame.height > 0 }).first else { return false }
        let image = XCUIScreen.main.screenshot().image
        guard let picture = image.cgImage, image.size.width > 0 else { return false }
        let scale = CGFloat(picture.width) / image.size.width
        let bounds = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let area = CGRect(x: node.frame.minX * scale, y: node.frame.minY * scale, width: node.frame.width * scale, height: node.frame.height * scale).integral.intersection(bounds)
        guard !area.isEmpty, let crop = picture.cropping(to: area) else { return false }
        let width = crop.width
        let height = crop.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return false }
        var darkest = 255
        var lightest = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let level = (Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])) / 3
            darkest = min(darkest, level)
            lightest = max(lightest, level)
        }
        return lightest - darkest > 80
    }

    private func bubbles(_ text: String) -> Int {
        var frames: [CGRect] = []
        for node in nodes({ $0.label.contains(text) && !$0.label.contains("«\(text)»") && $0.frame.height > 0 }) where !frames.contains(where: { $0.intersects(node.frame) }) {
            frames.append(node.frame)
        }
        return frames.count
    }

    func testOpenAfterJoin() throws {
        try resetFake(join: true)
        let run = send(chatA, "Проверь все логи за месяц, это долго")
        try require(waitFor(15) { status(run) == "running" }, "Fake hub: the run is not running")
        let text = "Also check the 502 errors"
        let ack = "Учту и это"
        note("fake join: \(fake("POST", "/fake/join", ["session_id": chatA, "text": text]))")
        try require(waitFor(15) { pendingJoins() == 0 }, "Fake hub did not read the joined message: \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        let shown = waitFor(30) { occurrences(ack) >= 1 }
        let early = layout(bubble: text, below: ack)
        note("opened: continued=\(shown) bubble x\(bubbles(text)) steps above=\(early.stepsAbove) text below=\(early.textBelow) caption=\(joiningCaption.exists)")
        shot("opened")
        tree("opened")
        pause(6)
        let later = layout(bubble: text, below: ack)
        let steps = nodes { $0.identifier == "tool-step" && $0.frame.height > 0 }.map { "\(Int($0.frame.minY)):\($0.label)" }
        let drawn = painted(ack)
        note("later: steps above=\(later.stepsAbove) text below=\(later.textBelow) drawn=\(drawn) steps \(steps)")
        shot("later")
        darkShot("later-dark")
        XCTAssertTrue(shown, "The answer after the joined message is not shown when the chat opens")
        XCTAssertEqual(bubbles(text), 1, "The joined message is shown \(bubbles(text)) times")
        XCTAssertTrue(later.stepsAbove, "The answer so far is not above the joined message")
        XCTAssertTrue(later.textBelow, "The continued answer is not below the joined message")
        XCTAssertTrue(drawn, "The continued answer is laid out but not drawn on screen")
        XCTAssertFalse(joiningCaption.exists, "A message Claude already read says «Claude прочтёт после текущего шага»")

        release(run: run)
        let finished = waitFor(40) { status(run) == "completed" }
        let answer = marker(run)
        let done = waitFor(25) { occurrences(answer) >= 1 }
        pause(2)
        note("finished: \(finished) answer «\(answer)» shown=\(done) x\(occurrences(answer))")
        shot("finished")
        XCTAssertTrue(done, "The answer is not shown after the run finished")
        XCTAssertEqual(occurrences(answer), 1, "The answer is shown \(occurrences(answer)) times")
    }

    func testJoinQueuedTurn() throws {
        try resetFake(join: true)
        let holds = ["ses_two", "ses_three", "", ""].map { send($0, "Проверь все логи за месяц, это долго") }
        try require(waitFor(15) { holds.allSatisfy { status($0) == "running" } }, "Fake hub: the four slot runs are not running: \(summary())")

        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try require(composer.waitForExistence(timeout: 30), "The chat did not open")
        pause(2)
        try enter("Разбери логи сервера за неделю, это долго")
        try tapSend()
        let run = waitForRun(in: chatA)
        let waiting = waitFor(15) { status(run) == "queued" } && queuedCaption.waitForExistence(timeout: 15)
        note("fifth chat: run \(run) status \(status(run)) queued caption=\(queuedCaption.exists) joining caption=\(joiningCaption.exists)")
        shot("fifth-chat-queued")
        XCTAssertEqual(status(run), "queued", "Fake hub: the fifth chat's run should wait for a free slot: \(summary())")
        XCTAssertTrue(waiting, "The fifth chat's message has no «В очереди» caption")

        let text = "Also check the 502 errors"
        let ack = "Учту и это"
        let runsBefore = allRuns().count
        try enter(text)
        try tapSend()
        let pending = waitFor(10) { pendingJoins() == 1 }
        let both = waitFor(10) { queuedCaptions.count == 2 }
        note("after send to a queued turn: queued captions \(queuedCaptions.count) joining caption=\(joiningCaption.exists) pending joins \(pendingJoins()); fake: \(summary())")
        shot("joined-queued")
        darkShot("joined-queued-dark")
        XCTAssertTrue(pending, "Fake hub: the message did not join the queued turn")
        XCTAssertEqual(allRuns().count, runsBefore, "Fake hub: the message started a separate run instead of joining: \(summary())")
        XCTAssertTrue(both, "Both messages of the queued turn should say «В очереди», found \(queuedCaptions.count)")
        XCTAssertFalse(joiningCaption.exists, "A message joined to a queued turn says «Claude прочтёт после текущего шага»")

        app.terminate()
        pause(2)
        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        let rowA = row(chatA)
        try require(rowA.waitForExistence(timeout: 30), "No sidebar row chat-row-\(chatA)")
        let queuedRow = waitFor(20) { value(of: row(chatA)) == "В очереди" }
        note("sidebar row of the queued chat: «\(value(of: rowA))»; busy chat: «\(value(of: row("ses_two")))»")
        shot("sidebar-queued")
        darkShot("sidebar-queued-dark")
        XCTAssertTrue(queuedRow, "The queued chat's row should say «В очереди», got «\(value(of: rowA))»")
        XCTAssertEqual(value(of: row("ses_two")), working, "A chat with a running answer should say «\(working)»")
        enterChat(chatA)
        let again = waitFor(20) { queuedCaptions.count == 2 }
        note("after relaunch: queued captions \(queuedCaptions.count) bubble x\(bubbles(text))")
        shot("joined-queued-relaunch")
        XCTAssertTrue(again, "After relaunch both messages of the queued turn should say «В очереди», found \(queuedCaptions.count)")
        XCTAssertEqual(bubbles(text), 1, "The joined message is shown \(bubbles(text)) times after relaunch")

        release(run: holds[0])
        let started = waitFor(20) { status(run) == "running" }
        let read = waitFor(20) { pendingJoins() == 0 && occurrences(ack) >= 1 }
        let gone = waitFor(10) { queuedCaptions.count == 0 && !joiningCaption.exists }
        pause(1)
        let order = layout(bubble: text, below: ack)
        note("after the turn started: started=\(started) read=\(read) captions gone=\(gone) text below=\(order.textBelow) drawn=\(painted(ack))")
        shot("queued-turn-started")
        XCTAssertTrue(started, "Fake hub: the queued run did not start")
        XCTAssertTrue(read, "The answer did not take in the joined message when the turn started")
        XCTAssertTrue(gone, "Captions stayed after the turn started and read the message")
        XCTAssertTrue(order.textBelow, "The answer is not below the joined message")
        XCTAssertTrue(painted(ack), "The answer below the joined message is laid out but not drawn")

        release(run: run)
        let finished = waitFor(40) { status(run) == "completed" }
        let answer = marker(run)
        let shown = waitFor(25) { occurrences(answer) >= 1 }
        pause(2)
        note("finished: \(finished) answer «\(answer)» x\(occurrences(answer)) bubble x\(bubbles(text))")
        shot("queued-turn-finished")
        XCTAssertTrue(shown, "The answer is not shown after the run finished")
        XCTAssertEqual(bubbles(text), 1, "The joined message is shown \(bubbles(text)) times")
        for hold in holds.dropFirst() {
            release(run: hold)
        }
    }

    private var queuedCaptions: [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: "message-queued").allElementsBoundByIndex.filter(\.exists)
    }

    func testSecondMessageInNewChat() throws {
        try resetFake(join: true)
        let before = Set(sessions().map(\.id))
        note("fake delay: \(fake("POST", "/fake/delay", ["new_chat_seconds": 4])["start_delay"] ?? "?")")
        launchHub()
        try require(composer.waitForExistence(timeout: 30), "No composer in a new chat")
        shot("new-chat")
        let first = "Разбери логи сервера за неделю, это долго"
        let second = "И добавь итог одной строкой"
        try enter(first)
        try tapSend()
        try enter(second)
        try tapSend()
        note("fake delay off: \(fake("POST", "/fake/delay", ["new_chat_seconds": 0])["start_delay"] ?? "?")")
        let settled = waitFor(25) {
            let fresh = sessions().filter { !before.contains($0.id) }
            return fresh.count == 1 && fresh[0].texts.count == 2
        }
        let fresh = sessions().filter { !before.contains($0.id) }
        note("new chats: \(fresh.map { "\($0.id): \($0.texts)" }); fake: \(summary())")
        shot("both-sent")
        XCTAssertEqual(fresh.count, 1, "The two messages of a new chat went to \(fresh.count) chats: \(fresh.map(\.texts))")
        XCTAssertTrue(settled, "The new chat does not hold both messages: \(fresh.map(\.texts))")
        XCTAssertEqual(fresh.first?.texts, [first, second], "The new chat has the messages \(fresh.first?.texts ?? []) in the wrong order")
        XCTAssertEqual(bubbles(first), 1, "The first message is shown \(bubbles(first)) times")
        XCTAssertEqual(bubbles(second), 1, "The second message is shown \(bubbles(second)) times")
        if let chat = fresh.first?.id {
            release(session: chat)
        }
    }

    private func sessions() -> [(id: String, texts: [String])] {
        let list = fake("GET", "/fake/state")["sessions"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            return (id, item["user_texts"] as? [String] ?? [])
        }
    }

    func testShotsScenario() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "shots", "join": true])
        try require(state["scenario"] as? String == "shots", "Fake hub did not reset to shots: \(state)")
        launchHub(arguments: ["-AkaiOpenChat", "ses_work"])
        let ack = "Да, я тут"
        var drawn = false
        for second in stride(from: 3, through: 18, by: 3) {
            pause(3)
            drawn = painted(ack)
            let below = layout(bubble: "алё, ты тут?", below: ack)
            note("\(second) s: drawn=\(drawn) shown=\(occurrences(ack)) text below=\(below.textBelow) steps above=\(below.stepsAbove)")
            shot("at-\(second)s")
            if second == 9 {
                tree("at-9s")
            }
        }
        XCTAssertTrue(drawn, "The answer after «алё, ты тут?» is not drawn in the shots scenario")
    }

    private var joiningCaption: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message-joining").firstMatch
    }

    private func layout(bubble text: String, below ack: String) -> (stepsAbove: Bool, textBelow: Bool) {
        let bubbles = nodes { $0.label.contains(text) && $0.frame.height > 0 }
        guard let bubble = bubbles.min(by: { $0.frame.height < $1.frame.height }) else { return (false, false) }
        let above = nodes { $0.identifier == "tool-step" && $0.frame.height > 0 && !$0.label.contains("slow query") }.contains { $0.frame.maxY <= bubble.frame.minY + 2 }
        let below = nodes { $0.label.contains(ack) && $0.frame.height > 0 }.contains { $0.frame.minY >= bubble.frame.maxY - 2 }
        return (above, below)
    }

    private func holdJoins(_ hold: Bool) {
        note("fake joins hold=\(hold): \(fake("POST", "/fake/joins", ["hold": hold]))")
    }

    private func pendingJoins() -> Int {
        fake("GET", "/fake/state")["pending_joins"] as? Int ?? -1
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
        enterChat(session)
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

    private func resetFake(join: Bool = false) throws {
        let state = fake("POST", "/fake/reset", ["scenario": "probe", "join": join])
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
