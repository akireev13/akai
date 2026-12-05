import XCTest

final class SidebarDragProbe: ProbeCase {
    private var menuButton: XCUIElement {
        button("Чаты", exact: true)
    }

    private var row: XCUIElement {
        button(startingWith: "Почему небо голубое")
    }

    private var chatX: CGFloat {
        menuButton.frame.minX - 16
    }

    private var openX: CGFloat {
        (screen.width * 0.84).rounded()
    }

    private var midY: CGFloat {
        screen.height * 0.45
    }

    private func start(slowMotion: Int = 1) {
        launch("chat", arguments: slowMotion > 1 ? ["-AkaiSlowMotion", String(slowMotion)] : [])
        wait(menuButton)
        pause(0.5)
        shot("start")
        note("start chatX=\(chatX) openX=\(openX) screen=\(screen.size)")
    }

    private func openWithButton() {
        tap(menuButton)
        pause(1)
        note("opened with button chatX=\(chatX)")
    }

    private func assertOpen(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        pause(0.8)
        let x = chatX
        note("\(step): chatX=\(x)")
        shot(step)
        XCTAssertEqual(x, openX, accuracy: 3, "\(step): sidebar should be open", file: file, line: line)
    }

    private func assertClosed(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        pause(0.8)
        let x = chatX
        note("\(step): chatX=\(x)")
        shot(step)
        XCTAssertEqual(x, 0, accuracy: 3, "\(step): sidebar should be closed", file: file, line: line)
    }

    func testSlowDragOpen() {
        start()
        drag(10, midY, to: 10 + openX * 0.75, midY, speed: 250, press: 0.05, hold: 0.3)
        assertOpen("slow-drag-open")
    }

    func testDragOpenFromMiddle() {
        start()
        drag(110, midY, to: 110 + openX * 0.7, midY, speed: 400, press: 0.05, hold: 0.3)
        assertOpen("middle-drag-open")
    }

    func testPartialDragSnapsBack() {
        start()
        drag(10, midY, to: 10 + openX * 0.3, midY, speed: 250, press: 0.05, hold: 0.3)
        assertClosed("partial-drag-snap-back")
    }

    func testFlickOpen() {
        start()
        drag(10, midY, to: 110, midY, speed: 2000, press: 0.05, hold: 0)
        assertOpen("flick-open")
    }

    func testSlowDragClose() {
        start()
        openWithButton()
        drag(openX - 30, midY, to: openX * 0.2, midY, speed: 250, press: 0.05, hold: 0.3)
        assertClosed("slow-drag-close")
    }

    func testFlickClose() {
        start()
        openWithButton()
        drag(screen.width - 20, midY, to: screen.width - 120, midY, speed: 2000, press: 0.05, hold: 0)
        assertClosed("flick-close")
    }

    func testTapDimmedChatCloses() {
        start()
        openWithButton()
        tap(screen.width - 24, midY)
        assertClosed("tap-dimmed-close")
    }

    func testVerticalScrollKeepsSidebarClosed() {
        start()
        let message = element("А если весь день будет дождь?")
        let before = message.exists ? message.frame.minY : -1
        drag(screen.width / 2, screen.height * 0.3, to: screen.width / 2 + 24, screen.height * 0.7, speed: 800, press: 0.05, hold: 0.2)
        pause(0.8)
        let after = message.exists ? message.frame.minY : -1
        note("vertical scroll: message y \(before) -> \(after)")
        assertClosed("vertical-scroll-down")
        drag(screen.width / 2, screen.height * 0.7, to: screen.width / 2 + 24, screen.height * 0.3, speed: 800, press: 0.05, hold: 0.2)
        assertClosed("vertical-scroll-up")
    }

    func testLongPressRowOpensMenu() {
        start()
        openWithButton()
        wait(row)
        longPress(row, seconds: 1.2)
        pause(0.8)
        shot("row-menu")
        let rename = menuItem("Переименовать")
        note("row menu: rename exists=\(rename.exists)")
        XCTAssertTrue(rename.exists, "long press on a sidebar row should open its menu")
    }

    func testMotionButtonOpenTapClose() {
        start(slowMotion: 8)
        tap(menuButton)
        pause(3.5)
        assertOpen("button-open")
        tap(screen.width - 24, midY)
        pause(3.5)
        assertClosed("tap-close")
    }

    func testMotionDragOpenDragClose() {
        start(slowMotion: 8)
        drag(10, midY, to: 10 + openX * 0.75, midY, speed: 250, press: 0.05, hold: 0.2)
        pause(3.5)
        assertOpen("drag-open")
        drag(openX - 20, midY, to: 40, midY, speed: 250, press: 0.05, hold: 0.2)
        pause(3.5)
        assertClosed("drag-close")
    }
}
