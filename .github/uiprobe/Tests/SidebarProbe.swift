import XCTest

final class SidebarProbe: ProbeCase {
    private let title = "Тренировки на неделю"

    private var pinnedHeader: XCUIElement {
        button("Закреплено")
    }

    private var recentHeader: XCUIElement {
        button("Недавние")
    }

    private var row: XCUIElement {
        button(startingWith: title)
    }

    private func isPinned() -> Bool {
        guard pinnedHeader.exists, row.exists else { return false }
        let rowY = row.frame.minY
        let recentY = recentHeader.exists ? recentHeader.frame.minY : .greatestFiniteMagnitude
        return rowY > pinnedHeader.frame.minY && rowY < recentY
    }

    private func isRecent() -> Bool {
        guard recentHeader.exists, row.exists else { return false }
        return row.frame.minY > recentHeader.frame.minY
    }

    private func openMenu(_ step: String) {
        longPress(row, seconds: 1.2)
        pause(0.8)
        shot("\(step)-menu")
    }

    private func state(_ step: String) {
        note("\(step): pinnedHeader=\(pinnedHeader.exists) rowY=\(row.frame.minY) pinnedY=\(pinnedHeader.exists ? pinnedHeader.frame.minY : -1) recentY=\(recentHeader.exists ? recentHeader.frame.minY : -1)")
    }

    private func unpin(_ step: String) {
        openMenu(step)
        let item = menuItem("Открепить")
        if !item.exists {
            tree("\(step)-menu")
            note("\(step): menu has no Unpin, Pin present=\(menuItem("Закрепить").exists)")
        }
        tap(item)
        pause(1.2)
        shot("\(step)-done")
        state(step)
        XCTAssertTrue(isRecent(), "row should move back to Recent after \(step)")
    }

    func testPinThenUnpin() {
        launch("chat")
        tap(button("Чаты", exact: true))
        pause(1)
        wait(row)
        shot("sidebar")
        XCTAssertTrue(isRecent(), "row should start in Recent")

        openMenu("pin")
        tap(menuItem("Закрепить"))
        pause(1.2)
        shot("pinned")
        state("after pin")
        XCTAssertTrue(isPinned(), "row should move to Pinned")

        unpin("unpin")

        openMenu("pin-again")
        tap(menuItem("Закрепить"))
        pause(1.2)
        state("after second pin")
        XCTAssertTrue(isPinned(), "row should move to Pinned again")

        unpin("unpin-again")
    }

    func testUnpinPinnedFromData() {
        launch("sidebar", arguments: ["-AkaiPinned", "c5,c2"])
        wait(row)
        shot("sidebar")
        state("start")
        XCTAssertTrue(isPinned(), "row should start in Pinned")
        unpin("unpin")
    }

    func testLongPressWithFingerDrift() {
        launch("sidebar", appearance: .dark, arguments: ["-AkaiPinned", "c5"])
        wait(row)
        let start = at(row, 0.4, 0.5)
        drag(from: start, to: start.withOffset(CGVector(dx: 6, dy: 3)), speed: 40, press: 0.9, hold: 0.6)
        pause(0.8)
        shot("menu")
        let item = menuItem("Открепить")
        XCTAssertTrue(item.exists, "menu should open even when the finger drifts a few points")
        tap(item)
        pause(1.2)
        state("after unpin")
        XCTAssertTrue(isRecent(), "row should move to Recent")
    }

    func testEdgeSwipeDark() {
        launch("chat", appearance: .dark)
        edgeSwipe(to: 320, speed: 500)
        pause(1)
        wait(row)
        shot("open")
        drag(300, screen.height / 2, to: 40, screen.height / 2, speed: 1200)
        pause(1)
        shot("closed")
    }
}
