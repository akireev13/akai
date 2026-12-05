import XCTest

final class VoiceProbe: ProbeCase {
    private let lisbon = "Планирование поездки в Лиссабон"
    private let longModel = "andrei-kireev-extended-thinking-model"

    private var voiceButton: XCUIElement {
        button("Голос", exact: true)
    }

    private var endButton: XCUIElement {
        button("Завершить", exact: true)
    }

    func testLongTitle() {
        continueAfterFailure = true
        launch("chat", arguments: ["-AkaiTitle", lisbon])
        wait(voiceButton, timeout: 20)
        pause(1.5)
        let width = screen.width
        var broken: [String] = []
        if measure("scrolled to the end", width: width) {
            broken.append("end")
        }
        for _ in 0..<4 {
            drag(width / 2, screen.height * 0.3, to: width / 2, screen.height * 0.8, speed: 3000)
            pause(0.4)
        }
        pause(1)
        if measure("scrolled to the top", width: width) {
            broken.append("top")
        }
        for _ in 0..<4 {
            drag(width / 2, screen.height * 0.8, to: width / 2, screen.height * 0.3, speed: 3000)
            pause(0.4)
        }
        pause(1)
        if measure("back at the end", width: width) {
            broken.append("back")
        }
        if voiceCycle(1, width: width) {
            broken.append("after voice")
        }
        note("RESULT long title: wider than the screen in [\(broken.joined(separator: ", "))]")
        XCTAssertTrue(broken.isEmpty, "Layout is wider than the screen with a long chat title: \(broken)")
    }

    func testLongModelLargeText() {
        continueAfterFailure = true
        launch("chat", arguments: ["-AkaiTitle", lisbon, "-AkaiLevel", longModel, "-textScale", "1.5"])
        wait(voiceButton, timeout: 20)
        pause(1.5)
        let width = screen.width
        let broken = measure("long model, text 150%", width: width)
        note("RESULT long model: wider than the screen \(broken)")
        XCTAssertFalse(broken, "Layout is wider than the screen with a long model name and large text")
    }

    func testWithMessages() {
        cycles("chat", times: 3)
    }

    func testWithoutMessages() {
        cycles("new", times: 2)
    }

    private func cycles(_ demo: String, times: Int) {
        continueAfterFailure = true
        launch(demo)
        wait(voiceButton, timeout: 20)
        pause(1)
        let width = screen.width
        note("screen \(screen)")
        _ = measure("before", width: width)
        var broken = 0
        for index in 1...times where voiceCycle(index, width: width) {
            broken += 1
        }
        note("RESULT \(demo): wider than the screen after \(broken) of \(times) cycles")
        XCTAssertEqual(broken, 0, "Layout is wider than the screen after leaving voice mode")
    }

    private func voiceCycle(_ index: Int, width: CGFloat) -> Bool {
        tap(voiceButton)
        for _ in 0..<5 {
            pause(1)
            allowAlerts()
        }
        _ = measure("voice \(index)", width: width)
        guard endButton.waitForExistence(timeout: 10) else {
            tree("no-end-\(index)")
            XCTFail("No End button in cycle \(index)")
            return true
        }
        endButton.tap()
        pause(0.4)
        shot("leaving-\(index)")
        pause(2.6)
        let broken = measure("after voice \(index)", width: width)
        if !voiceButton.waitForExistence(timeout: 10) {
            tree("no-voice-\(index)")
            XCTFail("No Voice button after cycle \(index)")
        }
        pause(1)
        return broken
    }

    private func allowAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            guard alert.exists else { return }
            let buttons = alert.buttons.allElementsBoundByIndex
            let deny = ["Не разрешать", "Don’t Allow", "Don't Allow"]
            let choice = buttons.first(where: { !deny.contains($0.label) }) ?? buttons.last
            note("alert \(alert.label) -> \(choice?.label ?? "none")")
            choice?.tap()
            pause(1)
        }
    }

    private struct Item {
        var key: String
        var frame: CGRect
    }

    private func layout() -> [Item] {
        guard let root = try? app.snapshot() else { return [] }
        var items: [Item] = []
        var seen: [String: Int] = [:]
        let kinds: [XCUIElement.ElementType] = [.button, .staticText, .textField, .textView, .image, .scrollView]
        func visit(_ node: XCUIElementSnapshot) {
            if kinds.contains(node.elementType), node.frame.width > 0, node.frame.height > 0 {
                let name = node.label.isEmpty ? node.identifier : node.label
                let base = "\(node.elementType.rawValue):\(name.prefix(32))"
                let count = seen[base, default: 0]
                seen[base] = count + 1
                items.append(Item(key: count == 0 ? base : "\(base)#\(count)", frame: node.frame))
            }
            for child in node.children {
                visit(child)
            }
        }
        visit(root)
        return items
    }

    private func measure(_ label: String, width: CGFloat) -> Bool {
        shot(label)
        let current = layout()
        var outside: [String] = []
        for item in current {
            let frame = item.frame
            guard frame.maxX > 0.5, frame.minX < width - 0.5 else { continue }
            if frame.minX < -0.5 || frame.maxX > width + 0.5 {
                outside.append("\(item.key) \(Int(frame.minX))…\(Int(frame.maxX))")
            }
        }
        func find(_ suffix: String) -> String {
            current.first(where: { $0.key.hasSuffix(suffix) }).map { "\(Int($0.frame.minX))…\(Int($0.frame.maxX))" } ?? "-"
        }
        let list = current.first(where: { $0.key.hasPrefix("\(XCUIElement.ElementType.scrollView.rawValue):") }).map { "\(Int($0.frame.minX))…\(Int($0.frame.maxX))" } ?? "-"
        note("\(label): chats \(find(":Чаты")) more \(find(":Ещё")) model \(find(":Модель")) voice \(find(":Голос")) list \(list) elements \(current.count)")
        note("\(label): outside \(outside.count)\(outside.isEmpty ? "" : ": " + outside.prefix(25).joined(separator: "; "))")
        if !outside.isEmpty {
            tree(label)
        }
        return !outside.isEmpty
    }
}
