import XCTest
#if canImport(UIKit)
import UIKit
#endif

final class DraftsProbe: ProbeCase {
    private let chatA = "ses_one"
    private let chatB = "ses_two"
    private let textA = "Черновик А: проверить логи"
    private let textB = "Черновик Б: музеи в субботу"
    private let textHome = "Черновик главного экрана"
    private let textProject = "Черновик нового чата проекта"
    private let oldQuestion = "Почему ночью растёт время ответа API?"
    private let placeholders = ["Спросите AK.AI", "Новый чат в проекте"]
    private let lineLimit = 8

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testComposerGrowsAndShrinks() throws {
        try checkComposer()
    }

    private func checkComposer(arguments: [String] = []) throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", "ses_three"] + arguments)
        try require(composer.waitForExistence(timeout: 20), "No composer text field")
        pause(1)
        let empty = height()
        shot("empty")
        composer.tap()
        pause(0.8)
        var heights: [CGFloat] = []
        for line in 1...14 {
            composer.typeText(line == 1 ? "Строка 1" : "\nСтрока \(line)")
            pause(0.5)
            heights.append(height())
            if line == 6 || line == lineLimit || line == 14 {
                shot("lines-\(line)")
            }
            if line == 6 || line == 14 {
                darkShot("lines-\(line)-dark")
            }
        }
        let lines = typed().components(separatedBy: "\n").count
        clear()
        let cleared = height()
        shot("cleared")
        composer.typeText("Да, звучит неплохо. Давай попробуем такую симуляцию прогнать на один год и посмотрим, как поведут себя зонты, войны и сажа к концу года.")
        pause(0.6)
        let wrapped = height()
        shot("wrapped")
        clear()
        let pasted = paste((1...20).map { "Вставка \($0): длинный текст из буфера обмена" }.joined(separator: "\n"))
        shot("pasted")
        try tapSend()
        pause(1.5)
        let sent = height()
        shot("sent")
        darkShot("sent-dark")

        let one = heights[0]
        let line = heights[1] - heights[0]
        note("heights: empty \(empty), lines 1–14 \(heights.map { Int($0.rounded()) }), typed lines \(lines), line \(line), cleared \(cleared), long line \(wrapped), pasted \(pasted.map { "\($0)" } ?? "no paste"), after send \(sent)")
        XCTAssertEqual(lines, 14, "The field holds \(lines) lines, not 14")
        XCTAssertEqual(empty, one, accuracy: 2, "The empty field is not one line high: empty \(empty), one line \(one)")
        XCTAssertGreaterThan(line, 10, "The field did not grow on the second line: \(heights)")
        for index in 0..<lineLimit {
            XCTAssertEqual(heights[index], one + CGFloat(index) * line, accuracy: 3, "Line \(index + 1): field \(heights[index]) instead of \(one + CGFloat(index) * line)")
        }
        XCTAssertEqual(heights[13], heights[lineLimit - 1], accuracy: 2, "The field kept growing past \(lineLimit) lines: \(heights)")
        XCTAssertEqual(cleared, one, accuracy: 2, "Clearing did not bring the field back to one line: \(cleared)")
        XCTAssertGreaterThanOrEqual(wrapped, one + line - 2, "A long wrapped line did not make the field taller: \(wrapped)")
        if let pasted {
            XCTAssertEqual(pasted, heights[lineLimit - 1], accuracy: 2, "Pasting 20 lines did not grow the field to its limit at once: \(pasted)")
        }
        XCTAssertEqual(sent, one, accuracy: 2, "After sending the field is not one line again: \(sent)")
    }

    func testDraftsStayInTheirChats() throws {
        try resetFake()
        let projectID = makeProject("Ремонт кухни")
        try require(!projectID.isEmpty, "Fake hub did not make the project")

        launchHub(arguments: ["-AkaiOpenProject", projectID])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen did not open (project.screen)")
        let projectField = byID("project.newchat.field")
        try require(projectField.waitForExistence(timeout: 10), "No new chat field on the project screen")
        enter(textProject, into: projectField)
        shot("project-draft")

        newChat()
        pause(1.5)
        let home = typed()
        note("home new chat after the project draft: «\(home)»")
        shot("home-empty")
        XCTAssertEqual(home, "", "The home new chat shows «\(home)»: the project's draft followed")
        enter(textHome)

        openChat(chatA)
        let freshA = typed()
        note("chat A at first: «\(freshA)»")
        XCTAssertEqual(freshA, "", "Chat A shows «\(freshA)»: a new-chat draft followed")
        enter(textA)
        shot("chat-a-draft")

        openChat(chatB)
        let freshB = typed()
        note("chat B after typing in A: «\(freshB)»")
        shot("chat-b-empty")
        XCTAssertEqual(freshB, "", "Chat B shows «\(freshB)»: A's draft followed")
        enter(textB)

        openChat(chatA)
        let backA = typed()
        note("chat A after B: «\(backA)»")
        shot("chat-a-back")
        XCTAssertEqual(backA, textA, "Chat A lost its draft: «\(backA)»")
        let frame = composer.frame
        at(frame.maxX - 6, frame.midY).tap()
        pause(0.6)
        composer.typeText("!")
        pause(0.5)
        let appended = typed()
        note("typing after coming back to A: «\(appended)»")
        XCTAssertEqual(appended, textA + "!", "Typing after coming back did not continue at the end: «\(appended)»")
        composer.typeText(XCUIKeyboardKey.delete.rawValue)
        pause(0.5)

        let attached = attachImage()
        shot("chat-a-attachment")
        XCTAssertTrue(attached, "No attachment in chat A after pasting an image")
        openChat(chatB)
        let attachmentInB = attachment.exists
        let draftB = typed()
        note("chat B after attaching in A: attachment \(attachmentInB), text «\(draftB)»")
        shot("chat-b-no-attachment")
        XCTAssertFalse(attachmentInB, "Chat B shows the file attached in chat A")
        XCTAssertEqual(draftB, textB, "Chat B lost its draft: «\(draftB)»")
        openChat(chatA)
        let attachmentInA = attachment.waitForExistence(timeout: 5)
        note("chat A again: attachment \(attachmentInA), text «\(typed())»")
        XCTAssertTrue(attachmentInA, "Chat A lost its attachment")
        XCTAssertEqual(typed(), textA, "Chat A lost its text")

        let bubble = element(oldQuestion)
        if bubble.waitForExistence(timeout: 8) {
            bubble.press(forDuration: 1.2)
            pause(1)
            let edit = menuItem("Изменить")
            if edit.exists {
                edit.tap()
                pause(1)
                let editing = typed()
                note("composer while editing: «\(editing)»")
                shot("chat-a-editing")
                XCTAssertTrue(editing.contains("Почему ночью"), "Edit did not put the old message into the composer: «\(editing)»")
                openChat(chatB)
                let draftB = typed()
                note("chat B after leaving an edit in A: «\(draftB)»")
                XCTAssertEqual(draftB, textB, "The edit followed into chat B: «\(draftB)»")
                openChat(chatA)
                let afterEdit = typed()
                note("chat A after leaving its edit: «\(afterEdit)»")
                shot("chat-a-after-edit")
                XCTAssertEqual(afterEdit, textA, "Leaving the edit did not bring back chat A's draft: «\(afterEdit)»")
            } else {
                note("no «Изменить» in the message menu")
                tree("no-edit")
                XCTFail("No «Изменить» item for the old message")
                tap(screen.width / 2, 80)
            }
        } else {
            XCTFail("The old question «\(oldQuestion)» is not shown in chat A")
        }

        pause(1.5)
        app.terminate()
        pause(2)
        launchHub(arguments: ["-AkaiOpenChat", chatA])
        try require(composer.waitForExistence(timeout: 20), "No composer after relaunch")
        pause(1)
        let relaunchedA = typed()
        let relaunchedFile = attachment.waitForExistence(timeout: 5)
        note("after relaunch: chat A «\(relaunchedA)», attachment \(relaunchedFile)")
        shot("relaunch-chat-a")
        XCTAssertEqual(relaunchedA, textA, "Chat A's draft did not survive a relaunch: «\(relaunchedA)»")
        XCTAssertTrue(relaunchedFile, "Chat A's uploaded file did not survive a relaunch")
        openChat(chatB)
        let relaunchedB = typed()
        note("after relaunch: chat B «\(relaunchedB)»")
        XCTAssertEqual(relaunchedB, textB, "Chat B's draft did not survive a relaunch: «\(relaunchedB)»")
        newChat()
        pause(1.5)
        let relaunchedHome = typed()
        note("after relaunch: home «\(relaunchedHome)»")
        XCTAssertEqual(relaunchedHome, textHome, "The home new chat draft did not survive a relaunch: «\(relaunchedHome)»")

        openChat(chatA)
        try tapSend()
        let run = runRequest(input: textA)
        let paths = ((run?["body"] as? [String: Any])?["attachments"] as? [Any]) ?? []
        pause(1)
        let afterSend = typed()
        note("sent from A: request \(run != nil), attachments \(paths); composer after send «\(afterSend)», attachment shown \(attachment.exists)")
        shot("chat-a-sent")
        XCTAssertNotNil(run, "Sending from chat A did not send its draft text")
        XCTAssertEqual(paths.count, 1, "Sending from chat A did not send its file: \(paths)")
        XCTAssertEqual(afterSend, "", "Chat A's field is not empty after sending: «\(afterSend)»")
        XCTAssertFalse(attachment.exists, "Chat A still shows the sent file")
        openChat(chatB)
        let untouchedB = typed()
        note("chat B after sending from A: «\(untouchedB)»")
        shot("chat-b-after-a-sent")
        XCTAssertEqual(untouchedB, textB, "Sending from A changed chat B's draft: «\(untouchedB)»")
        clear()

        app.terminate()
        pause(2)
        launchHub(arguments: ["-AkaiOpenProject", projectID])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen did not open after relaunch")
        let projectAgain = byID("project.newchat.field")
        try require(projectAgain.waitForExistence(timeout: 10), "No new chat field on the project screen after relaunch")
        let relaunchedProject = typed(projectAgain)
        note("after relaunch: project new chat «\(relaunchedProject)»")
        shot("relaunch-project")
        XCTAssertEqual(relaunchedProject, textProject, "The project's new chat draft did not survive a relaunch: «\(relaunchedProject)»")
        let send = byID("project.newchat.send")
        try require(send.waitForExistence(timeout: 5), "No send button on the project screen")
        send.tap()
        let session = waitForSession(with: textProject)
        pause(3)
        let inNewChat = typed()
        note("new project chat \(session): composer «\(inNewChat)»")
        shot("project-chat-sent")
        XCTAssertFalse(session.isEmpty, "Sending from the project's new chat made no chat")
        XCTAssertEqual(inNewChat, "", "The sent project draft stayed in the chat it became: «\(inNewChat)»")
        newChat()
        pause(1.5)
        let homeAfter = typed()
        note("home after the project send: «\(homeAfter)»")
        shot("home-after-project-send")
        XCTAssertEqual(homeAfter, textHome, "The home draft changed after sending from the project: «\(homeAfter)»")
        clear()
        pause(1.5)
    }

    private var composer: XCUIElement {
        let project = app.descendants(matching: .any).matching(identifier: "project.newchat.field").firstMatch
        if project.exists {
            return project
        }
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

    private var attachment: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "composer.attachment").firstMatch
    }

    private func height() -> CGFloat {
        composer.frame.height.rounded()
    }

    private func typed(_ field: XCUIElement? = nil) -> String {
        let target = field ?? composer
        guard target.exists else { return "<no field>" }
        let value = target.value as? String ?? ""
        return placeholders.contains(value) ? "" : value
    }

    private func enter(_ text: String, into field: XCUIElement? = nil) {
        let target = field ?? composer
        target.tap()
        pause(0.6)
        target.typeText(text)
        pause(0.8)
    }

    private func clear() {
        let field = composer
        let count = typed(field).count
        guard count > 0 else { return }
        if (field.value(forKey: "hasKeyboardFocus") as? Bool) != true {
            let frame = field.frame
            at(frame.maxX - 6, frame.maxY - 8).tap()
            pause(0.6)
        }
        for _ in 0..<4 {
            let rest = typed().count
            guard rest > 0 else { break }
            composer.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: rest + 2))
            pause(0.8)
        }
        let left = typed()
        if !left.isEmpty {
            note("clear left «\(left)»")
        }
    }

    private func paste(_ text: String) -> CGFloat? {
        UIPasteboard.general.string = text
        let field = composer
        field.press(forDuration: 1.2)
        pause(0.8)
        let item = menuItem("Вставить")
        guard item.exists else {
            note("no «Вставить» in the text menu")
            tree("no-paste")
            return nil
        }
        item.tap()
        allowPaste()
        pause(0.6)
        let lines = typed().components(separatedBy: "\n").count
        note("pasted \(lines) lines")
        return height()
    }

    private func attachImage() -> Bool {
        let size = CGSize(width: 96, height: 96)
        UIPasteboard.general.image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let attach = button("Прикрепить", exact: true)
        guard attach.waitForExistence(timeout: 5) else {
            note("no «Прикрепить» button")
            return false
        }
        attach.tap()
        pause(0.8)
        let item = menuItem("Вставить")
        guard item.exists else {
            note("no «Вставить» in the attach menu")
            tree("no-attach-paste")
            return false
        }
        item.tap()
        allowPaste()
        let shown = attachment.waitForExistence(timeout: 15)
        pause(2)
        return shown
    }

    private func allowPaste() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<6 {
            for source in [springboard, app] {
                let allow = source.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Разрешить", "Allow Paste")).firstMatch
                if allow.exists, allow.isHittable {
                    note("paste alert: tapping «\(allow.label)»")
                    allow.tap()
                    pause(0.8)
                    return
                }
            }
            pause(0.5)
        }
    }

    private func newChat() {
        let query = app.buttons.matching(NSPredicate(format: "label == %@", "Новый чат"))
        _ = waitFor(5) { query.allElementsBoundByIndex.contains { $0.exists && $0.isHittable } }
        guard let target = query.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) else {
            note("no hittable «Новый чат» button")
            tree("no-new-chat")
            XCTFail("No «Новый чат» button")
            return
        }
        target.tap()
        pause(1.5)
    }

    private func tapSend() throws {
        let send = button("Отправить", exact: true)
        try require(send.waitForExistence(timeout: 8), "No «Отправить» button")
        send.tap()
        pause(1.5)
    }

    private func byID(_ id: String) -> XCUIElement {
        let query = app.descendants(matching: .any).matching(identifier: id)
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable } ?? query.firstMatch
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

    private func darkShot(_ label: String) {
        setAppearance(.dark)
        pause(1.5)
        shot(label)
        setAppearance(.light)
        pause(1)
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "projects"])
        try require(state["scenario"] as? String == "projects", "Fake hub did not reset: \(state)")
    }

    private func makeProject(_ name: String) -> String {
        let made = fake("POST", "/x/projects", ["name": name, "instructions": ""])
        let project = made["project"] as? [String: Any] ?? [:]
        note("made project \(name): \(project["id"] ?? "-")")
        return project["id"] as? String ?? ""
    }

    private func world() -> [String: Any] {
        fake("GET", "/fake/projects")
    }

    private func runRequest(input: String) -> [String: Any]? {
        var found: [String: Any]?
        _ = waitFor(10) {
            let all = world()["requests"] as? [[String: Any]] ?? []
            found = all.last { $0["method"] as? String == "POST" && $0["path"] as? String == "/v1/runs" && ($0["body"] as? [String: Any])?["input"] as? String == input }
            return found != nil
        }
        return found
    }

    private func waitForSession(with text: String) -> String {
        var found = ""
        _ = waitFor(20) {
            let sessions = world()["sessions"] as? [[String: Any]] ?? []
            found = sessions.first { ($0["user_texts"] as? [String] ?? []).contains { $0.contains(text) } }?["id"] as? String ?? ""
            return !found.isEmpty
        }
        return found
    }
}
