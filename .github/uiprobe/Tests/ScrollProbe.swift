import XCTest

final class ScrollProbe: ProbeCase {
    private let chatA = "ses_scroll_a"
    private let chatB = "ses_scroll_b"
    private let lastA = "Абзац А16.3"
    private let lastB = "Абзац Б12.6"
    private let chatC = "ses_scroll_c"

    private struct Paragraph {
        let label: String
        let frame: CGRect
    }

    func testMemoryAndButton() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1.5)
        note("opened: button=\(jump.exists) composer=\(composerFrame) top=\(viewTop)")
        shot("a-bottom")
        XCTAssertFalse(jump.exists, "The scroll-to-bottom button shows while the chat is at the bottom")

        scrollUp(times: 4)
        pause(1.5)
        let shown = jump.waitForExistence(timeout: 5)
        let before = paragraphs()
        note("scrolled: button=\(shown) frame=\(jump.exists ? jump.frame : .zero) composer=\(composerFrame) attach=\(attachFrame) gap to composer controls=\(gap())")
        note("before: \(describe(before))")
        shot("a-scrolled")
        try require(shown, "No scroll-to-bottom button after scrolling up")
        try require(!before.isEmpty, "No paragraphs on screen after scrolling up")
        XCTAssertFalse(visible(lastA), "The chat is still at the bottom after scrolling up")
        XCTAssertEqual(jump.frame.midX, screen.midX, accuracy: 2, "The button is not centred")
        XCTAssertGreaterThan(gap(), 0, "The button overlaps the composer")
        darkShot("a-scrolled-dark")

        openChat(chatB)
        let atBottom = waitFor(10) { visible(lastB) }
        note("chat B: last visible=\(atBottom) button=\(jump.exists)")
        shot("b")
        XCTAssertTrue(atBottom, "Chat B did not open at its last paragraph")
        XCTAssertFalse(jump.exists, "The button shows in chat B, which is at the bottom")

        openChat(chatA)
        pause(1)
        let after = paragraphs()
        note("after: \(describe(after))")
        shot("a-back")
        let shifts = before.compactMap { old in after.first { $0.label == old.label }.map { $0.frame.minY - old.frame.minY } }
        note("shifts: \(shifts.map { String(format: "%.1f", $0) })")
        XCTAssertFalse(shifts.isEmpty, "None of the paragraphs seen before switching are on screen after coming back")
        XCTAssertTrue(shifts.allSatisfy { abs($0) <= 2 }, "Chat A came back at another position: shifts \(shifts)")
        XCTAssertTrue(jump.waitForExistence(timeout: 3), "The button is gone after coming back to a scrolled chat")

        tap(jump)
        let latest = waitFor(5) { visible(lastA) && !jump.exists }
        note("jumped: last visible=\(visible(lastA)) button=\(jump.exists)")
        shot("a-latest")
        XCTAssertTrue(latest, "The button did not bring the chat to its last paragraph")

        openChat(chatB)
        openChat(chatA)
        let stays = waitFor(5) { visible(lastA) }
        note("left at the bottom, back: last visible=\(stays) button=\(jump.exists)")
        shot("a-bottom-again")
        XCTAssertTrue(stays, "A chat left at the bottom did not reopen at the bottom")
        XCTAssertFalse(jump.exists, "The button shows in a chat reopened at the bottom")
    }

    func testStreamingFollow() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1.5)
        try enter("Расскажи подробно, по шагам")
        try tapSend()
        try require(waitFor(15) { newestStreamed() != nil }, "The answer did not start streaming")

        var followed: [String] = []
        for index in 1...5 {
            pause(2)
            let newest = newestStreamed()
            let ok = newest.map { visible($0) } ?? false
            followed.append("\(newest ?? "-"):\(ok):\(jump.exists)")
            if index == 2 {
                shot("streaming-follows")
            }
            XCTAssertFalse(jump.exists, "The button shows while the chat follows the answer")
            XCTAssertTrue(ok, "The newest streamed paragraph \(newest ?? "-") is not on screen")
        }
        note("following: \(followed)")

        scrollUp(times: 2)
        pause(1)
        let shown = jump.waitForExistence(timeout: 4)
        let held = paragraphs()
        pause(4)
        let later = paragraphs()
        let shifts = held.compactMap { old in later.first { $0.label == old.label }.map { $0.frame.minY - old.frame.minY } }
        note("scrolled up while streaming: button=\(shown) newest=\(newestStreamed() ?? "-") shifts \(shifts.map { String(format: "%.1f", $0) })")
        shot("streaming-scrolled")
        XCTAssertTrue(shown, "No button after scrolling up during streaming")
        XCTAssertFalse(shifts.isEmpty, "The paragraphs on screen changed while the chat was scrolled up")
        XCTAssertTrue(shifts.allSatisfy { abs($0) <= 2 }, "The chat moved while scrolled up during streaming: \(shifts)")

        tap(jump)
        let caught = waitFor(5) { !jump.exists && (newestStreamed().map { visible($0) } ?? false) }
        note("after tap: newest=\(newestStreamed() ?? "-") visible=\(caught)")
        XCTAssertTrue(caught, "The button did not bring the streaming answer into view")
        let done = waitFor(120) { visible("Абзац Д1.14") }
        pause(2)
        note("finished: last visible=\(visible("Абзац Д1.14")) button=\(jump.exists)")
        shot("streaming-done")
        XCTAssertTrue(done, "The chat did not follow the answer to its end")
        XCTAssertFalse(jump.exists, "The button shows after following the answer to its end")
    }

    func testSendResponds() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { !paragraphs().isEmpty }, "Chat A did not open")
        pause(1.5)
        try enter("Расскажи подробно, по шагам")
        try tapSend()
        try require(waitFor(15) { newestStreamed() != nil }, "The answer did not start streaming")
        var samples: [String] = []
        for _ in 1...6 {
            pause(3)
            let started = Date()
            let newest = newestStreamed()
            samples.append("\(newest ?? "-")/\(String(format: "%.1f", Date().timeIntervalSince(started)))s")
            try require(newest != nil, "The app stopped answering while the answer streamed: \(samples)")
        }
        note("streaming: \(samples)")
        let done = waitFor(120) { !nodes { $0.label.hasPrefix("Абзац Д1.14") }.isEmpty }
        note("finished: \(done)")
        XCTAssertTrue(done, "The answer did not reach its last paragraph")
    }

    func testOpenFromSidebar() throws {
        try resetFake()
        _ = fake("POST", "/fake/delay", ["messages_seconds": 0.5, "files_seconds": 0.3])
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1)
        var rounds: [String] = []
        var moves = 0
        var newest = 12
        for round in 1...4 {
            if round > 1 {
                newest = fake("POST", "/fake/photo")["number"] as? Int ?? newest
                pause(0.5)
            }
            openChat(chatC)
            pause(1.5)
            let atEnd = visible("Вопрос В\(newest):")
            shot("c-\(round)")
            let moved = motion(after: chatC, in: scrollLog("open-\(round)"))
            rounds.append("round \(round): newest В\(newest) at end \(atEnd), \(moved.text)")
            moves += max(0, moved.jumps)
            XCTAssertTrue(atEnd, "Chat C did not open at its newest answer В\(newest) in round \(round)")
            openChat(chatA)
        }
        note(rounds.joined(separator: "; "))
        XCTAssertEqual(moves, 0, "Chat C moved away from its end after reaching it: \(rounds)")
    }

    func testCodeBlocks() throws {
        for appearance in [Appearance.light, .dark] {
            try resetFake("code")
            launchHub(appearance: appearance, arguments: ["-AkaiOpenChat", "ses_code"])
            try require(waitFor(30) { hasText("Сверку за ноябрь") }, "The chat with short code did not open")
            pause(1.5)
            shot("short-\(appearance.rawValue)")
            app.terminate()
        }
    }

    func testLongCodeBlock() throws {
        try resetFake("code")
        launchHub(arguments: ["-AkaiOpenChat", "ses_block"])
        let opened = waitFor(30) { app.state != .runningForeground || hasText("Последняя строка блока") }
        note("opened \(opened), app state \(app.state.rawValue)")
        try require(app.state == .runningForeground, "The app died on a chat with a long code block")
        try require(opened, "The long code block did not appear")
        pause(1.5)
        shot("opened")
        try enter("Пришли ещё раз одним блоком")
        try tapSend()
        let streamed = waitFor(60) { app.state != .runningForeground || nodes { $0.label.contains("Последняя строка блока") }.count > 1 }
        pause(3)
        note("streamed \(streamed), app state \(app.state.rawValue)")
        try require(app.state == .runningForeground, "The app died while a long code block streamed")
        XCTAssertTrue(streamed, "The streamed code block did not reach its last line")
        shot("streamed")
    }

    private func hasText(_ part: String) -> Bool {
        !nodes { $0.label.contains(part) }.isEmpty
    }

    private func scrollLog(_ name: String) -> String {
        host("scrolllog", "\(probeName)/\(name)")
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"] else { return "" }
        return (try? String(contentsOfFile: "\(folder)/\(probeName)/\(name).txt", encoding: .utf8)) ?? ""
    }

    private struct Motion {
        var jumps = 0
        var text = ""
    }

    private func motion(after chat: String, in log: String) -> Motion {
        let lines = log.split(separator: "\n").map(String.init)
        guard let start = lines.lastIndex(where: { $0.contains("position \(chat) ") }) else {
            return Motion(jumps: -1, text: "no position line in the scroll log (\(lines.count) lines)")
        }
        func value(_ key: String, _ line: String) -> Double? {
            guard let range = line.range(of: " \(key)=") else { return nil }
            return Double(line[range.upperBound...].prefix { $0 != " " })
        }
        var top: Double?
        var viewport: Double?
        var bottom: Double?
        var last: String?
        var samples: [(time: Double, id: String, place: Double)] = []
        for line in lines[start...] {
            let words = line.split(separator: " ")
            guard let time = Double(words.first ?? "") else { continue }
            if line.contains(" geo ") {
                top = value("t", line)
                viewport = value("v", line)
            } else if line.contains(" last "), words.count > 2 {
                last = String(words[2])
                bottom = value("max", line)
            } else {
                continue
            }
            guard let top, let viewport, let bottom, let last, viewport > 0 else { continue }
            let place = bottom - top - viewport
            if let previous = samples.last, previous.id == last, abs(previous.place - place) < 0.5 {
                continue
            }
            samples.append((time, last, place))
        }
        guard let final = samples.last else {
            return Motion(jumps: 1, text: "no samples")
        }
        var arrived: Int?
        for (index, sample) in samples.enumerated() where sample.id == final.id && abs(sample.place - final.place) <= 4 {
            if arrived == nil {
                arrived = index
            }
        }
        guard let first = arrived else {
            return Motion(jumps: 1, text: "never at its final place")
        }
        var jumps = 0
        var away: [String] = []
        for index in first..<samples.count {
            let sample = samples[index]
            let lasts = index + 1 < samples.count ? samples[index + 1].time - sample.time : 1
            guard abs(sample.place - final.place) > 40 || sample.id != final.id, lasts >= 0.016 else { continue }
            jumps += 1
            away.append(String(format: "+%.2fs %.0f pt for %.0f ms", sample.time - samples[first].time, sample.place - final.place, lasts * 1000))
        }
        let summary = "\(samples.count) samples over \(String(format: "%.2f", final.time - samples[0].time)) s, final place \(Int(final.place)), \(jumps) moves away after reaching it \(away.prefix(10))"
        return Motion(jumps: jumps, text: summary)
    }

    private var jump: XCUIElement {
        app.buttons.matching(identifier: "chat.scrollToBottom").firstMatch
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

    private var composerFrame: CGRect {
        composer.exists ? composer.frame : .zero
    }

    private var attachFrame: CGRect {
        let attach = button("Прикрепить", exact: true)
        return attach.exists ? attach.frame : .zero
    }

    private var viewTop: CGFloat {
        let menu = button("Чаты", exact: true)
        return menu.exists ? menu.frame.maxY + 4 : 110
    }

    private var viewBottom: CGFloat {
        let field = composerFrame
        return field.minY > 0 ? field.minY - 8 : screen.maxY - 120
    }

    private func gap() -> CGFloat {
        guard jump.exists else { return -1 }
        let field = composerFrame
        let attach = attachFrame
        let top = [field.minY, attach.minY].filter { $0 > 0 }.min() ?? screen.maxY
        return top - jump.frame.maxY
    }

    private func row(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        if found.exists {
            return found
        }
        return app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func openChat(_ session: String) {
        let target = row(session)
        if !(target.exists && target.isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { row(session).exists && row(session).isHittable }
            pause(0.5)
        }
        for attempt in 1...3 {
            tap(row(session))
            if waitFor(4, { !(row(session).exists && row(session).isHittable) }) {
                break
            }
            note("chat \(session) did not open after tap \(attempt)")
        }
        pause(1.5)
    }

    private func scrollUp(times: Int) {
        let x = screen.midX
        for _ in 0..<times {
            drag(x, screen.height * 0.3, to: x, screen.height * 0.72, speed: 500, press: 0.05, hold: 0.4)
            pause(0.4)
        }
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
        pause(0.5)
    }

    private func resetFake(_ scenario: String = "scroll") throws {
        let state = fake("POST", "/fake/reset", ["scenario": scenario])
        try require(state["scenario"] as? String == scenario, "Fake hub did not reset: \(state)")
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

    private func paragraphs() -> [Paragraph] {
        let top = viewTop
        let bottom = viewBottom
        var seen: [String: CGRect] = [:]
        for node in nodes({ $0.label.hasPrefix("Абзац ") || $0.label.hasPrefix("Вопрос ") }) {
            let frame = node.frame
            guard frame.height > 0, frame.minY >= top, frame.maxY <= bottom else { continue }
            let key = String(node.label.prefix(14))
            if seen[key] == nil {
                seen[key] = frame
            }
        }
        return seen.map { Paragraph(label: $0.key, frame: $0.value) }.sorted { $0.frame.minY < $1.frame.minY }
    }

    private func visible(_ prefix: String) -> Bool {
        let top = viewTop
        let bottom = viewBottom
        return nodes { $0.label.hasPrefix(prefix) }.contains { node in
            node.frame.height > 0 && node.frame.maxY > top && node.frame.minY < bottom
        }
    }

    private func newestStreamed() -> String? {
        let numbers = nodes { $0.label.hasPrefix("Абзац Д1.") }.compactMap { node -> Int? in
            let rest = node.label.dropFirst("Абзац Д1.".count)
            return Int(rest.prefix { $0.isNumber })
        }
        return numbers.max().map { "Абзац Д1.\($0):" }
    }

    private func describe(_ list: [Paragraph]) -> String {
        list.map { "\($0.label)@\(Int($0.frame.minY))" }.joined(separator: " ")
    }
}
