import XCTest
#if canImport(UIKit)
import UIKit
#endif

final class ProjectsProbe: ProbeCase {
    private let projectName = "Магазин"
    private let instructionLine = "Цены всегда в евро"
    private let skillTitle = "Weekly report"
    private let skillName = "weekly-report"
    private let skillDescription = "Еженедельный отчёт по продажам"
    private let folderName = "Shop"
    private let question = "Сколько стоит зерно?"
    private let outside = "ses_one"
    private let answerEnd = "Учту инструкции проекта и его скиллы."

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testCreateProjectAndChat() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        let add = byID("sidebar.projects.new")
        try require(add.waitForExistence(timeout: 30), "No «+» in the Projects section of the sidebar (sidebar.projects.new)")
        shot("sidebar-no-projects")
        add.tap()

        let name = byID("project.create.name")
        try require(name.waitForExistence(timeout: 10), "No name field in the new project form (project.create.name)")
        fill(projectName, into: name)
        let description = byID("project.create.description")
        if description.waitForExistence(timeout: 3) {
            fill("Сайт и склад", into: description)
        } else {
            note("no description field (project.create.description)")
        }
        shot("create-form")
        try tapID("project.create.save")

        let created = waitFor(15) { project(named: projectName) != nil }
        note("projects after save: \(projectSummary())")
        try require(created, "Fake hub: no project «\(projectName)» after saving the form")
        let projectID = project(named: projectName)?["id"] as? String ?? ""
        let create = requests("POST", "/x/projects").last
        XCTAssertEqual(create?["status"] as? Int, 201, "POST /x/projects did not succeed: \(String(describing: create))")
        XCTAssertEqual((create?["body"] as? [String: Any])?["name"] as? String, projectName, "POST /x/projects sent another name")
        XCTAssertEqual(project(named: projectName)?["description"] as? String, "Сайт и склад", "The description did not reach the server")

        try require(byID("project.screen").waitForExistence(timeout: 15), "The project screen did not open after creating the project (project.screen)")
        let title = byID("project.title")
        XCTAssertTrue(title.waitForExistence(timeout: 5) && title.label.contains(projectName), "project.title is «\(title.exists ? title.label : "-")», expected «\(projectName)»")
        shot("project-empty")
        darkShot("project-empty-dark")

        try tapID("project.instructions")
        let editor = byID("project.instructions.editor")
        try require(editor.waitForExistence(timeout: 10), "No instructions editor (project.instructions.editor)")
        fill("\(instructionLine)\nОтвечай коротко.", into: editor)
        shot("instructions-editor")
        try tapID("project.instructions.save")
        let saved = waitFor(15) { (project(named: projectName)?["instructions"] as? String ?? "").hasPrefix(instructionLine) }
        note("instructions on the server: «\(project(named: projectName)?["instructions"] as? String ?? "-")»")
        XCTAssertTrue(saved, "Fake hub: the instructions were not saved")
        XCTAssertTrue(byID("project.screen").waitForExistence(timeout: 10), "The project screen did not come back after saving the instructions")
        XCTAssertTrue(waitFor(10) { shown(instructionLine) }, "The project screen does not show the instructions «\(instructionLine)»")
        shot("instructions-saved")

        try tapID("project.skills.add")
        let skillField = byID("skill.title")
        try require(skillField.waitForExistence(timeout: 10), "No skill title field (skill.title)")
        fill(skillTitle, into: skillField)
        let skillAbout = byID("skill.description")
        try require(skillAbout.waitForExistence(timeout: 5), "No skill description field (skill.description)")
        fill(skillDescription, into: skillAbout)
        let skillBody = byID("skill.body")
        try require(skillBody.waitForExistence(timeout: 5), "No skill instructions field (skill.body)")
        fill("Собери выручку за неделю и топ-5 товаров.", into: skillBody)
        shot("skill-editor")
        try tapID("skill.save")
        let skillSaved = waitFor(15) { skills(of: projectName).contains { $0["name"] as? String == skillName } }
        note("skills on the server: \(skills(of: projectName).map { "\($0["name"] ?? "?"): \($0["description"] ?? "?")" })")
        XCTAssertTrue(skillSaved, "Fake hub: no skill «\(skillName)» made from the title «\(skillTitle)»")
        let skill = skills(of: projectName).first ?? [:]
        XCTAssertEqual(skill["description"] as? String, skillDescription, "The skill description did not reach the server")
        XCTAssertEqual(skill["body"] as? String, "Собери выручку за неделю и топ-5 товаров.", "The skill instructions did not reach the server")
        let put = requests("PUT", "/x/projects/\(projectID)/skills/").last
        XCTAssertEqual(put?["status"] as? Int, 200, "PUT of the skill did not succeed: \(String(describing: put))")
        XCTAssertTrue(byID("project.skill").waitForExistence(timeout: 10), "No skill row on the project screen (project.skill)")
        shot("skill-saved")

        try tapID("project.folders.add")
        let pick = byID("project.folders.pick")
        try require(pick.waitForExistence(timeout: 15), "No folder picker rows (project.folders.pick)")
        pause(1)
        let offered = all("project.folders.pick").map(\.label)
        note("folders offered: \(offered)")
        shot("folder-picker")
        for folder in ["Shop", "Договоры", "Ремонт"] {
            XCTAssertTrue(offered.contains { $0.contains(folder) }, "The picker does not offer the Mac folder «\(folder)»: \(offered)")
        }
        try tapID("project.folders.pick", label: folderName)
        pause(1)
        confirmPicker()
        let folderSaved = waitFor(15) { folders(of: projectName).contains { $0["folder"] as? String == "f1" && $0["mac"] as? String == "2" } }
        note("folders on the server: \(folders(of: projectName))")
        XCTAssertTrue(folderSaved, "Fake hub: the project has no folder f1 of Mac 2 after picking «\(folderName)»")
        XCTAssertEqual(folders(of: projectName).count, 1, "The project should have one folder")
        let folderRow = byID("project.folder", label: folderName)
        XCTAssertTrue(folderRow.waitForExistence(timeout: 10), "No folder row «\(folderName)» on the project screen (project.folder)")
        shot("project-filled")
        swipe(.up, on: byID("project.screen"), speed: 600)
        pause(1.5)
        XCTAssertTrue(visible(folderRow), "The folder row «\(folderName)» cannot be scrolled into view")
        shot("project-filled-bottom")
        darkShot("project-filled-bottom-dark")
        swipe(.down, on: byID("project.screen"), speed: 600)
        pause(1)

        let field = byID("project.newchat.field")
        try require(field.waitForExistence(timeout: 10), "No new chat field on the project screen (project.newchat.field)")
        fill(question, into: field)
        shot("project-question")
        try tapID("project.newchat.send")

        let chatID = waitForSession(with: question)
        note("chat made for the question: \(chatID); sessions: \(sessionSummary())")
        try require(!chatID.isEmpty, "Fake hub: no chat with «\(question)»")
        XCTAssertEqual(session(chatID)?["project_id"] as? String, projectID, "The new chat is not in the project on the server")
        let runs = requests("POST", "/v1/runs").filter { (($0["body"] as? [String: Any])?["input"] as? String)?.contains(question) == true }
        let made = requests("POST", "/api/sessions").last
        let viaRun = runs.contains { ($0["body"] as? [String: Any])?["project_id"] as? String == projectID }
        let viaSession = (made?["body"] as? [String: Any])?["project_id"] as? String == projectID
        note("run requests: \(runs.map { $0["body"] ?? "" }); session request: \(String(describing: made?["body"]))")
        XCTAssertTrue(viaRun || viaSession, "The app made the chat without project_id")

        let answer = waitFor(45) { shown("Проект «\(projectName)»") }
        _ = waitFor(20) { shown(answerEnd) }
        pause(1.5)
        note("answer on the server: \(answers(chatID))")
        shot("chat-answer")
        try require(answer, "The answer in the project chat does not show the project «\(projectName)»")
        XCTAssertTrue(shown("инструкции «\(instructionLine)»"), "The answer does not quote the instructions")
        XCTAssertTrue(shown(skillName), "The answer does not list the skill \(skillName)")
        XCTAssertTrue(shown("папки \(folderName)"), "The answer does not list the folder \(folderName)")
        XCTAssertTrue(shown(".projects/\(projectID)"), "The answer does not say it works in .projects/\(projectID)")
        let header = byID("chat.project")
        XCTAssertTrue(header.waitForExistence(timeout: 10) && header.label.contains(projectName), "The chat header does not name the project (chat.project: «\(header.exists ? header.label : "-")»)")
        darkShot("chat-answer-dark")

        openDrawer()
        try require(reveal(projectName), "No project row «\(projectName)» in the sidebar (sidebar.project)")
        let nested = expandIfNeeded(projectName, chat: chatID)
        shot("sidebar-nested")
        try require(nested, "The project chat \(chatID) is not shown under «\(projectName)» in the sidebar")
        checkNested(chatID, under: projectName)
        darkShot("sidebar-nested-dark")

        try tapID("sidebar.project.expand", label: projectName, fallbackID: "sidebar.project.expand")
        let hidden = waitFor(5) { !visible(chatRow(chatID)) }
        note("after collapsing: chat row visible \(visible(chatRow(chatID)))")
        shot("sidebar-collapsed")
        XCTAssertTrue(hidden, "The project chat stays in the sidebar with the project collapsed: it is listed outside the project too")
        XCTAssertTrue(visible(chatRow(outside)) || chatRow(outside).exists, "The chat outside projects \(outside) is not in the sidebar")

        try tapID("sidebar.project", label: projectName)
        try require(byID("project.screen").waitForExistence(timeout: 15), "Tapping the project row did not open the project screen")
        let chats = waitFor(10) { all("project.chat").contains { $0.label.contains(question) } }
        note("project.chat rows: \(all("project.chat").map(\.label))")
        shot("project-with-chat")
        XCTAssertTrue(chats, "The project screen does not list the chat «\(question)» (project.chat)")
        XCTAssertEqual(all("project.chat").count, 1, "The project screen should list one chat")
    }

    func testShotsProjectAndFile() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "projects-shots"])
        try require(state["scenario"] as? String == "projects-shots", "Fake hub did not reset to projects-shots: \(state)")
        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        try require(reveal("Магазин"), "No project «Магазин» in the sidebar")
        XCTAssertTrue(visible(byID("sidebar.project", label: "Ремонт квартиры")), "No project «Ремонт квартиры» in the sidebar")
        XCTAssertTrue(visible(byID("sidebar.project", label: "Английский")), "No project «Английский» in the sidebar")
        for chat in ["ses_prices", "ses_weekly", "ses_kitchen", "ses_smalltalk"] {
            XCTAssertFalse(visible(chatRow(chat)), "The project chat \(chat) is listed with its project folded")
        }
        for chat in ["ses_trip", "ses_gift", "ses_english"] {
            XCTAssertTrue(chatRow(chat).exists, "The chat outside projects \(chat) is not in the sidebar")
        }
        shot("shots-sidebar")
        _ = expandIfNeeded("Магазин", chat: "ses_prices")
        shot("shots-sidebar-open")
        try tapID("sidebar.project", label: "Магазин")
        try require(byID("project.screen").waitForExistence(timeout: 15), "The project screen of «Магазин» did not open")
        _ = waitFor(10) { all("project.chat").count == 3 }
        note("chats \(all("project.chat").map(\.label)); skills \(all("project.skill").map(\.label)); folders \(all("project.folder").map(\.label)); files \(all("project.file").map(\.label))")
        XCTAssertEqual(all("project.chat").count, 3, "«Магазин» should list three chats")
        XCTAssertEqual(all("project.skill").count, 2, "«Магазин» should list two skills")
        XCTAssertEqual(all("project.file").count, 3, "«Магазин» should list three files")
        XCTAssertTrue(byID("project.folder", label: "Shop").exists, "«Магазин» should list the folder Shop")
        shot("shots-project")
        let file = byID("project.file", label: "Логотип.png")
        try require(file.waitForExistence(timeout: 10), "No file row «Логотип.png»")
        for _ in 0..<4 where !visible(file) {
            swipe(.up, on: byID("project.screen"), speed: 600)
            pause(1)
        }
        shot("shots-project-files")
        file.tap()
        let fetched = waitFor(20) { !requests("GET", "/x/f/").isEmpty }
        pause(3)
        note("file requests: \(requests("GET", "/x/f/").map { "\($0["path"] ?? "?") \($0["status"] ?? "?")" })")
        shot("shots-file-viewer")
        tree("file-viewer")
        XCTAssertTrue(fetched, "Opening «Логотип.png» did not fetch its signed link from the hub")
        XCTAssertTrue(requests("GET", "/x/f/").contains { [200, 206, 304].contains($0["status"] as? Int ?? 0) }, "The signed link of the file did not answer 200")
    }

    func testMoveChatInAndOut() throws {
        try resetFake()
        let projectID = makeProject("Ремонт квартиры", instructions: "Бюджет — 1,2 млн ₽, всё сверх него согласуй со мной.")
        try require(!projectID.isEmpty, "Fake hub did not make the project: \(projectSummary())")

        launchHub(arguments: ["-AkaiOpenChat", outside])
        try require(composer.waitForExistence(timeout: 30), "The chat \(outside) did not open")
        pause(1)
        XCTAssertFalse(byID("chat.project").exists, "A chat outside projects shows a project in its header")
        shot("outside-chat")

        try openMoveList(for: outside)
        let target = byID("move.project", label: "Ремонт квартиры")
        try require(target.waitForExistence(timeout: 10), "The move list has no project «Ремонт квартиры» (move.project)")
        shot("move-list")
        target.tap()

        let moved = waitFor(15) { session(outside)?["project_id"] as? String == projectID }
        let patch = requests("PATCH", "/api/sessions/\(outside)").last
        note("after moving in: \(String(describing: session(outside))); request \(String(describing: patch))")
        try require(moved, "Fake hub: \(outside) is not in the project after choosing it")
        XCTAssertEqual((patch?["body"] as? [String: Any])?["project_id"] as? String, projectID, "PATCH did not send project_id")
        XCTAssertEqual(patch?["status"] as? Int, 200, "PATCH did not succeed")
        let header = byID("chat.project")
        XCTAssertTrue(header.waitForExistence(timeout: 10) && header.label.contains("Ремонт квартиры"), "The chat header does not show the project after the move")
        shot("moved-in")

        try enter("Что по бюджету?")
        try tapSend()
        let answered = waitFor(45) { shown("Проект «Ремонт квартиры»") }
        _ = waitFor(20) { shown(answerEnd) }
        pause(1.5)
        note("answers in \(outside): \(answers(outside))")
        shot("moved-in-answer")
        XCTAssertTrue(answered, "The next answer in the moved chat does not work with the project")
        XCTAssertTrue(shown("инструкции «Бюджет — 1,2 млн ₽"), "The answer in the moved chat does not quote the project instructions")
        let kept = session(outside)?["user_texts"] as? [String] ?? []
        XCTAssertTrue(kept.first?.contains("Почему ночью растёт время ответа") == true && kept.count == 2, "The moved chat lost its history: \(kept)")

        openDrawer()
        let nested = expandIfNeeded("Ремонт квартиры", chat: outside)
        shot("sidebar-moved-in")
        XCTAssertTrue(nested, "The moved chat is not under «Ремонт квартиры» in the sidebar")
        if nested {
            checkNested(outside, under: "Ремонт квартиры")
        }

        app.terminate()
        pause(2)
        launchHub(arguments: ["-AkaiOpenChat", outside, "-AkaiShowSidebar", "1"])
        let nestedAgain = expandIfNeeded("Ремонт квартиры", chat: outside)
        shot("sidebar-moved-in-relaunch")
        XCTAssertTrue(nestedAgain, "After a relaunch the moved chat is not under «Ремонт квартиры» in the sidebar")
        if nestedAgain {
            checkNested(outside, under: "Ремонт квартиры")
        }
        closeDrawer()
        try require(composer.waitForExistence(timeout: 15), "The chat \(outside) is not open after the relaunch")

        try openMoveList(for: outside)
        let none = byID("move.none")
        try require(none.waitForExistence(timeout: 10), "The move list has no «Убрать из проекта» (move.none)")
        shot("move-list-in-project")
        none.tap()
        let out = waitFor(15) { session(outside).map { $0["project_id"] is NSNull || $0["project_id"] == nil } ?? false }
        let back = requests("PATCH", "/api/sessions/\(outside)").last
        note("after moving out: \(String(describing: session(outside))); request \(String(describing: back))")
        XCTAssertTrue(out, "Fake hub: \(outside) is still in the project after «Убрать из проекта»")
        XCTAssertTrue((back?["body"] as? [String: Any])?["project_id"] is NSNull, "PATCH did not send project_id null: \(String(describing: back?["body"]))")
        XCTAssertTrue(waitFor(10) { !byID("chat.project").exists }, "The chat header still shows a project after moving out")
        shot("moved-out")

        openDrawer()
        let inRecent = waitFor(10) { visible(chatRow(outside)) }
        shot("sidebar-moved-out")
        XCTAssertTrue(inRecent, "The chat is not back among the chats outside projects")
        checkOutside(outside, of: "Ремонт квартиры")
    }

    func testMoveBusyChat() throws {
        try resetFake()
        let projectID = makeProject("Ремонт квартиры", instructions: "Бюджет — 1,2 млн ₽.")
        try require(!projectID.isEmpty, "Fake hub did not make the project")
        let started = fake("POST", "/fake/send", ["session_id": "ses_two", "text": "Собери сводку, это долго"])
        let run = started["run_id"] as? String ?? ""
        note("busy run \(run)")

        launchHub(arguments: ["-AkaiOpenChat", "ses_two"])
        try require(composer.waitForExistence(timeout: 30), "The chat ses_two did not open")
        pause(2)
        let move = try moveItem(for: "ses_two")
        shot("busy-menu")
        if !move.isEnabled {
            note("chat.move is disabled while Claude works")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        } else {
            move.tap()
            pause(1)
            let target = byID("move.project", label: "Ремонт квартиры")
            try require(target.waitForExistence(timeout: 10), "The move list has no project (move.project)")
            target.tap()
            pause(3)
            let patch = requests("PATCH", "/api/sessions/ses_two").last
            note("PATCH while busy: \(String(describing: patch))")
            XCTAssertTrue(patch == nil || patch?["status"] as? Int == 409, "Unexpected PATCH result while busy: \(String(describing: patch))")
        }
        shot("move-busy")
        tree("move-busy")
        let still = session("ses_two")?["project_id"]
        XCTAssertTrue(still == nil || still is NSNull, "The busy chat moved on the server")
        XCTAssertFalse(byID("chat.project").exists && byID("chat.project").label.contains("Ремонт"), "The header shows the project although the chat was not moved")
        fake("POST", "/fake/release", ["run_id": run])
    }

    func testDeleteProjectAsksFirst() throws {
        try resetFake()
        let name = "Ремонт квартиры"
        let projectID = makeProject(name, instructions: "Бюджет — 1,2 млн ₽.")
        try require(!projectID.isEmpty, "Fake hub did not make the project: \(projectSummary())")
        let moved = fake("PATCH", "/api/sessions/ses_two", ["project_id": projectID])
        note("ses_two moved: \(moved)")
        try require(session("ses_two")?["project_id"] as? String == projectID, "Fake hub did not move ses_two into the project: \(sessionSummary())")

        launchHub(arguments: ["-AkaiOpenProject", projectID])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen did not open (project.screen)")

        try openDelete()
        let asked = waitFor(10) { shown("Все чаты проекта") }
        shot("delete-confirm")
        try require(asked, "Delete Project did not ask first: no confirmation that names the project chats")
        XCTAssertTrue(shown("Удалить проект «\(name)»?"), "The confirmation does not name the project «\(name)»")
        XCTAssertTrue(requests("DELETE", "/x/projects/").isEmpty, "The project was deleted before the confirmation was answered")

        let cancel = button("Отменить", exact: true)
        if cancel.waitForExistence(timeout: 3), cancel.isHittable {
            cancel.tap()
        } else {
            note("no hittable «Отменить» in the confirmation; tapping outside it")
            tap(screen.width / 2, 60)
        }
        pause(1.5)
        XCTAssertTrue(waitFor(5) { !shown("Все чаты проекта") }, "The confirmation stayed after cancelling")
        XCTAssertTrue(requests("DELETE", "/x/projects/").isEmpty, "Cancelling the confirmation still deleted the project")
        XCTAssertNotNil(project(named: name), "The project is gone after cancelling the confirmation")
        XCTAssertNotNil(session("ses_two"), "The project chat is gone after cancelling the confirmation")
        XCTAssertTrue(byID("project.screen").exists, "The project screen closed after cancelling the confirmation")
        shot("delete-cancelled")

        try openDelete()
        try require(waitFor(10) { shown("Все чаты проекта") }, "The confirmation did not come back on the second try")
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Удалить проект")).allElementsBoundByIndex.last { $0.exists && $0.isHittable }
        try require(confirm != nil, "No «Удалить проект» button in the confirmation")
        confirm?.tap()

        let gone = waitFor(15) { project(named: name) == nil }
        let delete = requests("DELETE", "/x/projects/\(projectID)").last
        note("after confirming: \(projectSummary()); sessions \(sessionSummary()); request \(String(describing: delete))")
        XCTAssertTrue(gone, "Fake hub still has the project after confirming")
        XCTAssertEqual(delete?["status"] as? Int, 200, "DELETE /x/projects/\(projectID) did not succeed")
        XCTAssertNil(session("ses_two"), "The project chat survived deleting the project")
        XCTAssertTrue(waitFor(10) { !byID("project.screen").exists }, "The project screen stayed after deleting the project")
        shot("deleted")
    }

    private func openDelete() throws {
        try tapID("project.menu")
        let item = byID("project.delete")
        let target = item.waitForExistence(timeout: 5) ? item : menuItem("Удалить проект")
        try require(target.exists, "No «Удалить проект» in the project menu (project.delete)")
        target.tap()
        pause(1)
    }

    private func makeProject(_ name: String, instructions: String) -> String {
        let made = fake("POST", "/x/projects", ["name": name, "instructions": instructions])
        let project = made["project"] as? [String: Any] ?? [:]
        note("made project \(name): \(project["id"] ?? "-")")
        return project["id"] as? String ?? ""
    }

    private func byID(_ id: String, label: String? = nil) -> XCUIElement {
        let query: XCUIElementQuery
        if let label {
            query = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, label))
        } else {
            query = app.descendants(matching: .any).matching(identifier: id)
        }
        let candidates = query.allElementsBoundByIndex
        return candidates.first { $0.exists && $0.isHittable } ?? query.firstMatch
    }

    private func all(_ id: String) -> [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex.filter(\.exists)
    }

    private func tapID(_ id: String, label: String? = nil, fallbackID: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        var target = byID(id, label: label)
        if !target.waitForExistence(timeout: 10), let fallbackID {
            target = byID(fallbackID)
        }
        try require(target.waitForExistence(timeout: 5), "Not found: \(id)\(label.map { " «\($0)»" } ?? "")")
        if !target.isHittable {
            pause(1)
        }
        target.tap()
        pause(1)
    }

    private func fill(_ text: String, into field: XCUIElement) {
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.6)
    }

    private func confirmPicker() {
        guard byID("project.folders.pick").exists else { return }
        for label in ["Готово", "Добавить", "Done"] {
            let button = self.button(label, exact: true)
            if button.exists, button.isHittable {
                note("picker stayed open; tapping «\(label)»")
                button.tap()
                pause(1)
                return
            }
        }
    }

    private func chatRow(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        return found.exists ? found : app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func visible(_ element: XCUIElement) -> Bool {
        element.exists && element.isHittable && element.frame.height > 0
    }

    private func openDrawer() {
        if visible(byID("sidebar.projects.new")) {
            return
        }
        let menu = button("Чаты", exact: true)
        if menu.waitForExistence(timeout: 5), menu.isHittable {
            menu.tap()
        }
        _ = waitFor(5) { visible(byID("sidebar.projects.new")) }
        pause(0.8)
    }

    private func closeDrawer() {
        guard visible(byID("sidebar.projects.new")) else { return }
        swipe(.left)
        pause(1)
        if visible(byID("sidebar.projects.new")) {
            tap(screen.width - 20, screen.height / 2)
            pause(1)
        }
    }

    private func reveal(_ project: String) -> Bool {
        let row = byID("sidebar.project", label: project)
        if row.waitForExistence(timeout: 8), visible(row) {
            return true
        }
        let header = element("Проекты", exact: true)
        if header.exists, header.isHittable {
            note("project row hidden; tapping the Проекты header")
            header.tap()
            pause(1)
        }
        return waitFor(8) { visible(byID("sidebar.project", label: project)) }
    }

    private func expandIfNeeded(_ project: String, chat: String) -> Bool {
        _ = reveal(project)
        if waitFor(3, { visible(chatRow(chat)) }) {
            return true
        }
        let chevron = byID("sidebar.project.expand", label: project)
        let target = chevron.exists ? chevron : byID("sidebar.project.expand")
        if target.exists {
            target.tap()
        } else {
            byID("sidebar.project", label: project).tap()
        }
        pause(1)
        return waitFor(8) { visible(chatRow(chat)) }
    }

    private func checkNested(_ chat: String, under project: String) {
        let rows = app.descendants(matching: .any).matching(identifier: "chat-row-\(chat)").allElementsBoundByIndex.filter { $0.exists && $0.frame.height > 0 }
        let projectRow = byID("sidebar.project", label: project)
        let recent = element("Недавние", exact: true)
        note("rows for \(chat): \(rows.map { $0.frame }); project row \(projectRow.frame); Недавние \(recent.exists ? "\(recent.frame)" : "none")")
        XCTAssertEqual(Set(rows.map { Int($0.frame.minY) }).count, 1, "The chat \(chat) is listed \(rows.count) times in the sidebar")
        guard let row = rows.first else { return }
        XCTAssertGreaterThan(row.frame.minY, projectRow.frame.minY, "The chat row is not below its project row")
        XCTAssertGreaterThan(row.frame.minX, projectRow.frame.minX + 10, "The chat row under «\(project)» is not indented like a project chat: row \(row.frame), project \(projectRow.frame)")
        if recent.exists, recent.frame.minY > projectRow.frame.minY {
            XCTAssertLessThan(row.frame.minY, recent.frame.minY, "The project chat is listed in Недавние, not under its project")
        }
    }

    private func checkOutside(_ chat: String, of project: String, like other: String = "ses_two") {
        let row = chatRow(chat)
        let projectRow = byID("sidebar.project", label: project)
        let recent = element("Недавние", exact: true)
        let neighbour = chatRow(other)
        note("outside row \(row.frame); \(other) row \(neighbour.exists ? "\(neighbour.frame)" : "none"); project row \(projectRow.frame); Недавние \(recent.exists ? "\(recent.frame)" : "none")")
        if recent.exists, row.exists, recent.frame.minY > projectRow.frame.minY {
            XCTAssertGreaterThan(row.frame.minY, recent.frame.minY, "The chat moved out is not in Недавние")
        }
        guard row.exists else { return }
        if neighbour.exists, neighbour.frame.height > 0 {
            XCTAssertEqual(row.frame.minX, neighbour.frame.minX, accuracy: 1, "The chat moved out of «\(project)» is still indented like a project chat: row \(row.frame), \(other) \(neighbour.frame)")
        } else if projectRow.exists {
            XCTAssertLessThanOrEqual(row.frame.minX, projectRow.frame.minX + 10, "The chat moved out of «\(project)» is still indented like a project chat: row \(row.frame), project \(projectRow.frame)")
        }
    }

    private func openMoveList(for chat: String) throws {
        let move = try moveItem(for: chat)
        move.tap()
        pause(1)
    }

    private func moveItem(for chat: String) throws -> XCUIElement {
        let more = button("Ещё", exact: true)
        if more.waitForExistence(timeout: 5), more.isHittable {
            more.tap()
            pause(1)
            let move = byID("chat.move")
            if move.waitForExistence(timeout: 3) {
                shot("chat-menu")
                return move
            }
            note("no chat.move in the «Ещё» menu")
            tree("more-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
            pause(0.8)
        }
        openDrawer()
        let row = chatRow(chat)
        if !visible(row) {
            for project in (world()["projects"] as? [[String: Any]] ?? []).compactMap({ $0["name"] as? String }) {
                if expandIfNeeded(project, chat: chat) {
                    break
                }
            }
        }
        if visible(row) {
            longPress(row)
            pause(1)
            let move = byID("chat.move")
            if move.waitForExistence(timeout: 3) {
                shot("row-menu")
                return move
            }
            tree("row-menu")
        }
        try require(false, "No «Переместить» item (chat.move) in the chat menu or the sidebar row menu")
        return byID("chat.move")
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

    private func enter(_ text: String) throws {
        let field = composer
        try require(field.waitForExistence(timeout: 15), "No composer text field")
        fill(text, into: field)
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
        checkDarkComposer(label)
        setAppearance(.light)
        pause(1)
    }

    private func checkDarkComposer(_ label: String) {
        let project = byID("project.newchat.field")
        let field = project.exists ? project : composer
        guard field.exists else { return }
        let frame = field.frame
        let point = CGPoint(x: frame.maxX - 8, y: frame.midY)
        guard frame.height > 0, screen.contains(point), let value = brightness(at: point) else { return }
        note("\(label): composer brightness \(String(format: "%.2f", value)) at \(point)")
        XCTAssertLessThan(value, 0.4, "\(label): the message field stays light in the dark appearance (brightness \(String(format: "%.2f", value)))")
    }

    private func brightness(at point: CGPoint) -> CGFloat? {
        #if canImport(UIKit)
        let image = XCUIScreen.main.screenshot().image
        guard let cg = image.cgImage, image.size.width > 0 else { return nil }
        let scale = CGFloat(cg.width) / image.size.width
        let x = Int(point.x * scale)
        let y = Int(point.y * scale)
        guard x >= 0, y >= 0, x < cg.width, y < cg.height else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: -CGFloat(x), y: -CGFloat(cg.height - 1 - y), width: CGFloat(cg.width), height: CGFloat(cg.height)))
            return true
        }
        guard drawn else { return nil }
        return (0.299 * CGFloat(pixel[0]) + 0.587 * CGFloat(pixel[1]) + 0.114 * CGFloat(pixel[2])) / 255
        #else
        return nil
        #endif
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

    private func shown(_ text: String) -> Bool {
        let width = screen.width
        return nodes { node in
            node.frame.height > 0 && node.frame.midX > 0 && node.frame.midX < width
                && (node.label.contains(text) || ((node.value as? String)?.contains(text) ?? false))
        }.isEmpty == false
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "projects"])
        try require(state["scenario"] as? String == "projects", "Fake hub did not reset: \(state)")
    }

    private func world() -> [String: Any] {
        fake("GET", "/fake/projects")
    }

    private func project(named name: String) -> [String: Any]? {
        (world()["projects"] as? [[String: Any]] ?? []).first { $0["name"] as? String == name }
    }

    private func skills(of name: String) -> [[String: Any]] {
        project(named: name)?["skills"] as? [[String: Any]] ?? []
    }

    private func folders(of name: String) -> [[String: Any]] {
        project(named: name)?["folder_ids"] as? [[String: Any]] ?? []
    }

    private func sessions() -> [[String: Any]] {
        world()["sessions"] as? [[String: Any]] ?? []
    }

    private func session(_ id: String) -> [String: Any]? {
        sessions().first { $0["id"] as? String == id }
    }

    private func answers(_ id: String) -> [String] {
        session(id)?["answers"] as? [String] ?? []
    }

    private func waitForSession(with text: String) -> String {
        var found = ""
        _ = waitFor(20) {
            found = sessions().first { ($0["user_texts"] as? [String] ?? []).contains { $0.contains(text) } }?["id"] as? String ?? ""
            return !found.isEmpty
        }
        return found
    }

    private func requests(_ method: String, _ prefix: String) -> [[String: Any]] {
        (world()["requests"] as? [[String: Any]] ?? []).filter { $0["method"] as? String == method && ($0["path"] as? String ?? "").hasPrefix(prefix) }
    }

    private func projectSummary() -> String {
        (world()["projects"] as? [[String: Any]] ?? []).map { item in
            "\(item["name"] ?? "?")(\(item["id"] ?? "?"), chats \(item["chats"] ?? 0))"
        }.joined(separator: " ")
    }

    private func sessionSummary() -> String {
        sessions().map { "\($0["id"] ?? "?"):\($0["project_id"] as? String ?? "-")" }.joined(separator: " ")
    }
}
