import XCTest

final class GroupsProbe: ProbeCase {
    private let build = "prj_build000000000000000000"
    private let shop = "prj_shop0000000000000000000"
    private let order = ["Тетрис", "Русские сезоны", "Шаховская", "Налоговая", "Метроном КВМ", "Молоково"]
    private let inBackground = "Работает в фоне"
    private let unread = "Не прочитано"
    private let expanded = "Развёрнуто"
    private let collapsed = "Свёрнуто"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set: run the probe through .github/scripts/ui-probe.sh")
        continueAfterFailure = true
    }

    func testGroupedProjectAndPlainProject() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen of «Магазин» did not open")
        _ = waitFor(15) { all("project.chat").count == 3 }
        note("shop: chats \(all("project.chat").map(\.label)); headers \(all("project.group").map(\.label))")
        XCTAssertEqual(all("project.chat").count, 3, "«Магазин» should list three chats")
        XCTAssertTrue(all("project.group").isEmpty, "A project without groups shows group headers: \(all("project.group").map(\.label))")
        XCTAssertFalse(byID("project.group.none").exists, "A project without groups shows «Без группы»")
        shot("plain-project")

        app.terminate()
        pause(1)
        launchHub(arguments: ["-AkaiOpenProject", build])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen of «Стройка» did not open")
        try require(waitFor(15) { all("project.group").count == order.count }, "«Стройка» shows \(all("project.group").count) group headers, expected \(order.count): \(all("project.group").map(\.label))")
        for name in order {
            setExpanded(name, true)
        }
        pause(1)
        let shown = all("project.group").sorted { $0.frame.minY < $1.frame.minY }.map(\.label)
        note("headers top to bottom: \(shown); values \(all("project.group").map { "\($0.label)=\(value(of: $0))" })")
        XCTAssertEqual(shown, order, "Groups are not ordered by their most recent chat")
        let none = byID("project.group.none")
        XCTAssertTrue(none.exists && none.label.contains("Без группы"), "No «Без группы» header for the chat outside groups")
        if none.exists, let first = all("project.group").map(\.frame.minY).min() {
            XCTAssertLessThan(none.frame.minY, first, "«Без группы» is not above the groups")
        }
        let advance = chat("Счёт на аванс")
        XCTAssertTrue(advance.exists && advance.frame.minY > none.frame.minY && advance.frame.minY < header("Тетрис").frame.minY, "The chat in no group is not under «Без группы»")
        let shakh = ["КС по Шаховской", "Объёмы Шаховская", "Редактируем ОПР"].map { chat($0).frame.minY }
        XCTAssertEqual(shakh, shakh.sorted(), "Chats inside «Шаховская» are not newest first: \(shakh)")
        XCTAssertGreaterThan(shakh.min() ?? 0, header("Шаховская").frame.minY, "«Шаховская» chats are not under their header")
        XCTAssertTrue(value(of: header("Шаховская")).contains("3"), "The «Шаховская» header does not count 3 chats: \(value(of: header("Шаховская")))")

        let glass = chat("Сумма за стеклопакеты")
        note("background row value «\(value(of: glass))»")
        XCTAssertEqual(value(of: glass), inBackground, "The row with background work should say «\(inBackground)»")
        XCTAssertFalse(app.images["terminal"].exists, "A terminal icon is still shown on the project screen")
        shot("grouped-project")
        darkShot("grouped-project-dark")
        swipe(.up, on: byID("project.screen"), speed: 600)
        pause(1)
        shot("grouped-project-bottom")
        darkShot("grouped-project-bottom-dark")
    }

    func testMenuMakesMovesRenamesAndDeletesGroups() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen of «Магазин» did not open")
        try require(waitFor(15) { all("project.chat").count == 3 }, "«Магазин» does not list three chats")

        try openGroupMenu(on: chat("Цены на зимнюю коллекцию"), label: "row-menu")
        let none = menuEntry("chat.group.none", "Без группы")
        let make = menuEntry("chat.group.new", "Новая группа…")
        note("submenu: none \(none.exists) value «\(value(of: none))», new \(make.exists)")
        shot("group-submenu-empty")
        try require(make.exists, "The «Группа» submenu has no «Новая группа…»")
        XCTAssertTrue(none.exists, "The «Группа» submenu has no «Без группы»")
        make.tap()
        try fillAlert("Закупки", confirm: "Создать")

        let created = waitFor(15) { (project(shop)?["groups"] as? [[String: Any]] ?? []).contains { $0["name"] as? String == "Закупки" } }
        let post = requests("POST", "/x/projects/\(shop)/groups").last
        note("after creating: groups \(project(shop)?["groups"] ?? "-"); request \(String(describing: post))")
        try require(created, "Fake hub: no group «Закупки» after «Новая группа…»")
        XCTAssertEqual((post?["body"] as? [String: Any])?["session_id"] as? String, "ses_prices", "POST did not send the chat")
        XCTAssertEqual(post?["status"] as? Int, 201, "POST /groups did not create the group")
        let groupID = group(shop, "Закупки")
        XCTAssertEqual(session("ses_prices")?["group_id"] as? String, groupID, "The chat is not in the new group on the server")
        try require(header("Закупки").waitForExistence(timeout: 10), "No «Закупки» header after making the group")
        XCTAssertTrue(byID("project.group.none").waitForExistence(timeout: 5), "No «Без группы» header for the other two chats")
        XCTAssertGreaterThan(chat("Цены на зимнюю коллекцию").frame.minY, header("Закупки").frame.minY, "The chat is not under its new header")
        XCTAssertLessThan(byID("project.group.none").frame.minY, header("Закупки").frame.minY, "«Без группы» is not on top")
        shot("group-created")
        darkShot("group-created-dark")

        try openGroupMenu(on: chat("Отчёт за 1–7 декабря"), label: "row-menu-second")
        let item = menuEntry("chat.group.item", "Закупки")
        try require(item.exists, "The «Группа» submenu does not list «Закупки»")
        item.tap()
        let moved = waitFor(15) { session("ses_weekly")?["group_id"] as? String == groupID }
        note("after moving in: \(String(describing: session("ses_weekly"))); header «\(value(of: header("Закупки")))»")
        XCTAssertTrue(moved, "Fake hub: «Отчёт» did not move into «Закупки»")
        XCTAssertTrue(waitFor(10) { value(of: header("Закупки")).contains("2") }, "The «Закупки» header does not count 2 chats: \(value(of: header("Закупки")))")
        XCTAssertGreaterThan(chat("Отчёт за 1–7 декабря").frame.minY, header("Закупки").frame.minY, "The moved chat is not under «Закупки»")
        shot("moved-into-group")

        try openGroupMenu(on: chat("Отчёт за 1–7 декабря"), label: "row-menu-in-group")
        let checked = menuEntry("chat.group.item", "Закупки")
        note("current group entry value «\(value(of: checked))» selected \(checked.isSelected)")
        shot("group-submenu-checked")
        let out = menuEntry("chat.group.none", "Без группы")
        try require(out.exists, "No «Без группы» in the submenu")
        out.tap()
        let left = waitFor(15) { session("ses_weekly")?["group_id"] is NSNull || session("ses_weekly")?["group_id"] == nil }
        let patch = requests("PATCH", "/api/sessions/ses_weekly").last
        note("after moving out: \(String(describing: session("ses_weekly"))); request \(String(describing: patch))")
        XCTAssertTrue(left, "Fake hub: «Отчёт» is still in a group after «Без группы»")
        XCTAssertTrue((patch?["body"] as? [String: Any])?["group_id"] is NSNull, "PATCH did not send group_id null")
        XCTAssertTrue(waitFor(10) { chat("Отчёт за 1–7 декабря").frame.maxY < header("Закупки").frame.minY }, "The chat moved out is not above the groups in «Без группы»")
        shot("moved-out-of-group")

        longPress(header("Закупки"))
        pause(1)
        shot("header-menu")
        let rename = menuEntry("group.rename", "Переименовать")
        try require(rename.exists, "The header menu has no «Переименовать»")
        XCTAssertTrue(menuEntry("group.delete", "Удалить группу").exists, "The header menu has no «Удалить группу»")
        rename.tap()
        try fillAlert("Поставки", confirm: "Сохранить", clear: true)
        let renamed = waitFor(15) { group(shop, "Поставки") == groupID }
        note("after renaming: \(project(shop)?["groups"] ?? "-"); request \(String(describing: requests("PATCH", "/x/projects/\(shop)/groups/").last))")
        XCTAssertTrue(renamed, "Fake hub: the group was not renamed to «Поставки»")
        XCTAssertTrue(header("Поставки").waitForExistence(timeout: 10), "The header does not show the new name «Поставки»")
        shot("group-renamed")

        longPress(header("Поставки"))
        pause(1)
        let delete = menuEntry("group.delete", "Удалить группу")
        try require(delete.exists, "The header menu has no «Удалить группу»")
        delete.tap()
        pause(1)
        shot("delete-group-confirm")
        XCTAssertTrue(shown("Удалить группу «Поставки»?"), "The confirmation does not name the group")
        XCTAssertTrue(shown("Без группы"), "The confirmation does not say the chats stay in «Без группы»")
        XCTAssertTrue(requests("DELETE", "/x/projects/\(shop)/groups/").isEmpty, "The group was deleted before confirming")
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Удалить группу")).allElementsBoundByIndex.last { $0.exists && $0.isHittable }
        try require(confirm != nil, "No «Удалить группу» button in the confirmation")
        confirm?.tap()
        let gone = waitFor(15) { (project(shop)?["groups"] as? [[String: Any]] ?? []).isEmpty }
        note("after deleting: \(project(shop)?["groups"] ?? "-"); sessions \(sessions().filter { $0["project_id"] as? String == shop }.map { "\($0["id"] ?? "?"):\($0["group_id"] ?? "-")" })")
        XCTAssertTrue(gone, "Fake hub still has the group after deleting it")
        XCTAssertNotNil(session("ses_prices"), "The chat of the deleted group is gone")
        XCTAssertTrue(waitFor(10) { all("project.group").isEmpty && !byID("project.group.none").exists }, "Group headers stay after the last group is deleted")
        XCTAssertTrue(waitFor(10) { all("project.chat").count == 3 }, "The project does not list its three chats after deleting the group")
        shot("group-deleted")
    }

    func testRenameConflictRollsBack() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", build])
        let tetris = header("Тетрис")
        try require(tetris.waitForExistence(timeout: 20), "No «Тетрис» header")
        longPress(tetris)
        pause(1)
        let rename = menuEntry("group.rename", "Переименовать")
        try require(rename.exists, "The header menu has no «Переименовать»")
        rename.tap()
        try fillAlert("шаховская", confirm: "Сохранить", clear: true)
        let refused = waitFor(15) { requests("PATCH", "/x/projects/\(build)/groups/grp_tetris").contains { $0["status"] as? Int == 409 } }
        XCTAssertTrue(refused, "Fake hub did not refuse the duplicate name with 409")
        XCTAssertTrue(waitFor(10) { shown("В проекте уже есть группа с таким названием.") }, "No failure card after the refused rename")
        XCTAssertTrue(waitFor(10) { header("Тетрис").exists }, "The header did not return to «Тетрис» after the refused rename")
        XCTAssertEqual(all("project.group").filter { $0.label.lowercased() == "шаховская" }.count, 1, "The refused name stays on a second header")
        XCTAssertEqual(group(build, "Тетрис"), "grp_tetris", "Fake hub renamed the group anyway")
        note("after the refused rename: \(project(build)?["groups"] ?? "-")")
        shot("rename-refused")
        darkShot("rename-refused-dark")
    }

    func testRegroupFromElsewhereShowsLive() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", build])
        try require(header("Налоговая").waitForExistence(timeout: 30), "No «Налоговая» header in «Стройка»")
        let reply = fake("PATCH", "/api/sessions/ses_tax", ["group_id": "grp_tetris"])
        note("moved elsewhere: \(reply["session"] ?? reply)")
        let tetris = waitFor(15) { value(of: header("Тетрис")).contains("3 чата") }
        XCTAssertTrue(tetris, "«Тетрис» did not count the chat moved elsewhere: \(value(of: header("Тетрис")))")
        let pruned = waitFor(15) { !header("Налоговая").exists }
        XCTAssertTrue(pruned, "The emptied «Налоговая» header stays after the hub dropped the group")
        note("headers after the live move: \(all("project.group").map { "\($0.label)=\(value(of: $0))" })")
        shot("regrouped-live")
    }

    func testCollapseSurvivesRelaunch() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", build])
        try require(header("Шаховская").waitForExistence(timeout: 30), "No «Шаховская» header")
        setExpanded("Шаховская", true)
        XCTAssertTrue(visible(chat("КС по Шаховской")), "«КС по Шаховской» is not shown with its group expanded")
        header("Шаховская").tap()
        let folded = waitFor(5) { value(of: header("Шаховская")).hasPrefix(collapsed) }
        note("after tapping: «\(value(of: header("Шаховская")))», row exists \(chat("КС по Шаховской").exists)")
        XCTAssertTrue(folded, "Tapping the header did not collapse «Шаховская»")
        XCTAssertTrue(waitFor(5) { !visible(chat("КС по Шаховской")) }, "The chats of a collapsed group are still shown")
        shot("collapsed")

        app.terminate()
        pause(2)
        launchHub(arguments: ["-AkaiOpenProject", build])
        try require(header("Шаховская").waitForExistence(timeout: 30), "No «Шаховская» header after the relaunch")
        pause(1)
        note("after relaunch: «\(value(of: header("Шаховская")))»")
        XCTAssertTrue(value(of: header("Шаховская")).hasPrefix(collapsed), "«Шаховская» is expanded again after a relaunch")
        XCTAssertFalse(visible(chat("КС по Шаховской")), "The chats of «Шаховская» are shown after a relaunch")
        shot("collapsed-after-relaunch")
        setExpanded("Шаховская", true)
        XCTAssertTrue(waitFor(5) { visible(chat("КС по Шаховской")) }, "Expanding «Шаховская» again did not show its chats")
    }

    func testCollapsedHeaderBadge() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", build])
        try require(header("Налоговая").waitForExistence(timeout: 30), "No «Налоговая» header")
        setExpanded("Налоговая", false)
        setExpanded("Тетрис", false)
        pause(1)
        note("collapsed: Налоговая «\(value(of: header("Налоговая")))», Тетрис «\(value(of: header("Тетрис")))»")
        XCTAssertTrue(value(of: header("Налоговая")).contains(unread), "The collapsed «Налоговая» with an unread chat has no badge")
        XCTAssertTrue(value(of: header("Тетрис")).contains(inBackground), "The collapsed «Тетрис» with background work has no badge")
        setExpanded("Русские сезоны", false)
        XCTAssertFalse(value(of: header("Русские сезоны")).contains(unread) || value(of: header("Русские сезоны")).contains("Claude"), "A quiet collapsed group shows a badge: \(value(of: header("Русские сезоны")))")
        shot("badges")
        darkShot("badges-dark")

        let finished = fake("POST", "/fake/background/finish", ["session_id": "ses_glass"])
        note("background finished: \(finished)")
        let ready = waitFor(45) { value(of: header("Тетрис")).contains(unread) }
        note("after the wake answer: «\(value(of: header("Тетрис")))»")
        shot("badge-ready")
        XCTAssertTrue(ready, "The collapsed «Тетрис» does not show the ready badge after the background work finished")
        setExpanded("Тетрис", true)
        let row = chat("Сумма за стеклопакеты")
        XCTAssertTrue(waitFor(10) { value(of: row) == unread }, "The finished chat row should say «\(unread)», got «\(value(of: row))»")
        shot("row-ready")
        for name in ["Налоговая", "Русские сезоны"] {
            setExpanded(name, true)
        }
    }

    func testOpenChatMenuHasGroups() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", "ses_ks"])
        try require(composer.waitForExistence(timeout: 30), "The chat ses_ks did not open")
        pause(1)
        try openMore()
        let menu = menuEntry("chat.group", "Группа")
        try require(menu.exists, "The open chat's menu has no «Группа»")
        menu.tap()
        pause(1)
        let entries = all("chat.group.item").map(\.label)
        note("submenu of the open chat: \(entries); Шаховская value «\(value(of: menuEntry("chat.group.item", "Шаховская")))»")
        shot("chat-menu-groups")
        darkShot("chat-menu-groups-dark")
        XCTAssertEqual(entries, order, "The submenu does not list the project's groups in screen order")
        let target = menuEntry("chat.group.item", "Молоково")
        try require(target.exists, "No «Молоково» in the submenu")
        target.tap()
        let moved = waitFor(15) { session("ses_ks")?["group_id"] as? String == "grp_molokovo" }
        XCTAssertTrue(moved, "Fake hub: the open chat did not move into «Молоково»: \(String(describing: session("ses_ks")))")

        app.terminate()
        pause(1)
        launchHub(arguments: ["-AkaiOpenChat", "ses_trip"])
        try require(composer.waitForExistence(timeout: 30), "The chat ses_trip did not open")
        pause(1)
        try openMore()
        let outside = menuEntry("chat.group", "Группа")
        note("outside chat menu has Группа: \(outside.exists)")
        shot("outside-chat-menu")
        XCTAssertFalse(outside.exists, "A chat outside projects shows «Группа» in its menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
    }

    func testMoveToAnotherProjectDropsGroup() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", "ses_ks"])
        try require(composer.waitForExistence(timeout: 30), "The chat ses_ks did not open")
        pause(1)
        try openMore()
        let move = menuEntry("chat.move", "Переместить в проект")
        try require(move.exists, "No «Переместить в проект» in the chat menu")
        move.tap()
        let target = byID("move.project", label: "Магазин")
        try require(target.waitForExistence(timeout: 10), "The move list has no «Магазин»")
        target.tap()
        let moved = waitFor(15) { session("ses_ks")?["project_id"] as? String == shop }
        note("after moving: \(String(describing: session("ses_ks")))")
        try require(moved, "Fake hub: ses_ks did not move to «Магазин»")
        XCTAssertTrue(session("ses_ks")?["group_id"] is NSNull || session("ses_ks")?["group_id"] == nil, "The chat kept its old group after moving to another project")

        app.terminate()
        pause(1)
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try require(byID("project.screen").waitForExistence(timeout: 30), "The project screen of «Магазин» did not open")
        _ = waitFor(10) { all("project.chat").count == 4 }
        note("shop after the move: chats \(all("project.chat").map(\.label)); headers \(all("project.group").map(\.label))")
        XCTAssertTrue(chat("КС по Шаховской").exists, "The moved chat is not on the «Магазин» screen")
        XCTAssertTrue(all("project.group").isEmpty, "«Магазин» shows group headers after the move")
        shot("moved-to-shop")

        app.terminate()
        pause(1)
        launchHub(arguments: ["-AkaiOpenProject", build])
        if !byID("project.screen").waitForExistence(timeout: 20) {
            note("-AkaiOpenProject left the home screen; opening «Стройка» from its card")
            let card = button("Стройка")
            if card.waitForExistence(timeout: 5) {
                card.tap()
            }
        }
        try require(header("Шаховская").waitForExistence(timeout: 30), "No «Шаховская» header in «Стройка»")
        setExpanded("Шаховская", true)
        XCTAssertTrue(value(of: header("Шаховская")).contains("2"), "«Шаховская» should count 2 chats after the move: \(value(of: header("Шаховская")))")
        XCTAssertFalse(chat("КС по Шаховской").exists, "The moved chat is still listed in «Стройка»")
    }

    func testBackgroundMarkInSidebar() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenProject", build, "-AkaiShowSidebar", "1", "-sidebar.openProjects", build])
        let row = sidebarRow("ses_glass")
        try require(waitFor(30) { row.exists }, "No sidebar row for ses_glass under «Стройка»")
        _ = waitFor(10) { value(of: row) == inBackground }
        note("sidebar row value «\(value(of: row))»; terminal images \(app.images.matching(identifier: "terminal").count)")
        XCTAssertEqual(value(of: row), inBackground, "The sidebar row with background work should say «\(inBackground)»")
        XCTAssertFalse(app.images["terminal"].exists, "A terminal icon is still shown in the sidebar")
        shot("sidebar-background")
        darkShot("sidebar-background-dark")
    }

    func testStartScreenListsProjects() throws {
        let empty = fake("POST", "/fake/reset", ["scenario": "probe"])
        try require(empty["scenario"] as? String == "probe", "Fake hub did not reset to probe: \(empty)")
        launchHub()
        pause(3)
        XCTAssertTrue(all("start.project").isEmpty, "The start screen lists projects the person does not have: \(all("start.project").map(\.label))")

        app.terminate()
        try resetFake()
        launchHub()
        let listed = waitFor(15) { all("start.project").count == 4 }
        note("start screen: \(all("start.project").map { "\($0.label)=\(value(of: $0))" })")
        XCTAssertTrue(listed, "The start screen shows \(all("start.project").count) projects, expected 4")
        let greeting = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Привет")).firstMatch
        XCTAssertTrue(greeting.exists, "The greeting is gone from the start screen")
        shot("start-projects")
        darkShot("start-projects-dark")

        let field = app.textFields.firstMatch
        try require(field.exists, "No message field on the start screen")
        field.tap()
        pause(1.5)
        let left = all("start.project")
        note("with the keyboard: \(left.map(\.label)), field at \(field.frame.minY), rows end at \(left.map(\.frame.maxY).max() ?? 0), greeting \(greeting.frame)")
        XCTAssertFalse(left.contains { $0.frame.maxY > field.frame.minY }, "A project row is under the composer while the keyboard is up")
        XCTAssertTrue(greeting.exists, "The greeting is gone while the keyboard is up")
        shot("start-keyboard")

        app.terminate()
        pause(1)
        launchHub()
        let target = byID("start.project", label: "Магазин")
        try require(target.waitForExistence(timeout: 15), "No «Магазин» on the start screen")
        target.tap()
        XCTAssertTrue(byID("project.screen").waitForExistence(timeout: 10), "Tapping a project on the start screen did not open it")
        shot("start-opened")
    }

    private func header(_ name: String) -> XCUIElement {
        byID("project.group", label: name)
    }

    private func chat(_ title: String) -> XCUIElement {
        byID("project.chat", label: title)
    }

    private func sidebarRow(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        return found.exists ? found : app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func setExpanded(_ name: String, _ open: Bool) {
        let target = header(name)
        guard target.waitForExistence(timeout: 10) else {
            note("no header «\(name)» to set expanded=\(open)")
            return
        }
        let now = value(of: target).hasPrefix(expanded)
        guard now != open else { return }
        reveal(target)
        target.tap()
        _ = waitFor(5) { value(of: header(name)).hasPrefix(open ? expanded : collapsed) }
        pause(0.5)
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<4 where !visible(element) {
            swipe(element.frame.minY > screen.height / 2 ? .up : .down, on: byID("project.screen"), speed: 500)
            pause(0.8)
        }
    }

    private func openGroupMenu(on row: XCUIElement, label: String) throws {
        try require(row.waitForExistence(timeout: 10), "No row to open the menu on: \(row)")
        reveal(row)
        longPress(row)
        pause(1)
        shot(label)
        let group = menuEntry("chat.group", "Группа")
        if !group.exists {
            tree(label)
        }
        try require(group.exists, "The row menu has no «Группа»")
        XCTAssertTrue(menuEntry("chat.move", "Переместить в проект").exists, "The row menu has no «Переместить в проект»")
        XCTAssertTrue(button("Переименовать", exact: true).exists, "The row menu has no «Переименовать»")
        XCTAssertTrue(button("Удалить", exact: true).exists, "The row menu has no «Удалить»")
        XCTAssertTrue(button("Закрепить", exact: true).exists || button("Открепить", exact: true).exists, "The row menu has no «Закрепить»")
        group.tap()
        pause(1)
    }

    private func menuEntry(_ id: String, _ label: String) -> XCUIElement {
        let byIdentifier = byID(id, label: label)
        if byIdentifier.waitForExistence(timeout: 2) {
            return byIdentifier
        }
        return menuItem(label)
    }

    private func fillAlert(_ text: String, confirm: String, clear: Bool = false) throws {
        let alert = app.alerts.firstMatch
        try require(alert.waitForExistence(timeout: 10), "No alert to type the group name in")
        let field = alert.textFields.firstMatch
        try require(field.waitForExistence(timeout: 5), "The alert has no text field")
        field.tap()
        pause(0.5)
        if clear, let current = field.value as? String, !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        field.typeText(text)
        pause(0.5)
        shot("alert-\(confirm)")
        let ok = alert.buttons[confirm]
        try require(ok.exists, "The alert has no «\(confirm)» button")
        ok.tap()
        pause(1)
    }

    private func openMore() throws {
        let more = button("Ещё", exact: true)
        try require(more.waitForExistence(timeout: 10), "No «Ещё» button in the chat header")
        more.tap()
        pause(1)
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

    private func visible(_ element: XCUIElement) -> Bool {
        element.exists && element.isHittable && element.frame.height > 0
    }

    private func value(of element: XCUIElement) -> String {
        guard element.exists else { return "<missing>" }
        guard let value = element.value else { return "" }
        return "\(value)"
    }

    private func darkShot(_ label: String) {
        setAppearance(.dark)
        pause(1.5)
        shot(label)
        setAppearance(.light)
        pause(1)
    }

    private func shown(_ text: String) -> Bool {
        guard let root = try? app.snapshot() else { return false }
        var found = false
        func visit(_ node: XCUIElementSnapshot) {
            if found {
                return
            }
            if node.frame.height > 0, node.label.contains(text) || ((node.value as? String)?.contains(text) ?? false) {
                found = true
                return
            }
            node.children.forEach(visit)
        }
        visit(root)
        return found
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "projects-shots"])
        try require(state["scenario"] as? String == "projects-shots", "Fake hub did not reset to projects-shots: \(state)")
    }

    private func world() -> [String: Any] {
        fake("GET", "/fake/projects")
    }

    private func project(_ id: String) -> [String: Any]? {
        (world()["projects"] as? [[String: Any]] ?? []).first { $0["id"] as? String == id }
    }

    private func group(_ projectID: String, _ name: String) -> String? {
        (project(projectID)?["groups"] as? [[String: Any]] ?? []).first { $0["name"] as? String == name }?["id"] as? String
    }

    private func sessions() -> [[String: Any]] {
        world()["sessions"] as? [[String: Any]] ?? []
    }

    private func session(_ id: String) -> [String: Any]? {
        sessions().first { $0["id"] as? String == id }
    }

    private func requests(_ method: String, _ prefix: String) -> [[String: Any]] {
        (world()["requests"] as? [[String: Any]] ?? []).filter { $0["method"] as? String == method && ($0["path"] as? String ?? "").hasPrefix(prefix) }
    }
}
