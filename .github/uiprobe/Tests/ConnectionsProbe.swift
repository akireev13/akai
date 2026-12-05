import XCTest

final class ConnectionsProbe: ProbeCase {
    func testConfirmSwitch() {
        continueAfterFailure = true
        launch("connections")
        let first = app.switches.firstMatch
        wait(first, timeout: 30)
        pause(1.5)
        shot("connections")
        let values = (0..<app.switches.count).map { "\(app.switches.element(boundBy: $0).value ?? "nil")" }
        note("switches \(app.switches.count): \(values.joined(separator: ","))")
        let rows = Set((0..<app.switches.count).map { app.switches.element(boundBy: $0).frame.midY.rounded() })
        XCTAssertEqual(rows.count, 5, "One switch per connection")
        let notion = app.switches.element(boundBy: 2)
        let before = "\(notion.value ?? "nil")"
        at(notion, 0.75, 0.5).tap()
        pause(1.2)
        let after = "\(notion.value ?? "nil")"
        note("RESULT Notion switch \(before) → \(after)")
        XCTAssertNotEqual(before, after, "The switch did not change")
        shot("after tap")
    }

    func testAlwaysAllowCard() {
        continueAfterFailure = true
        launch("approval", appearance: .dark)
        let always = button("Всегда разрешать в Slack", exact: true)
        wait(always, timeout: 30)
        pause(1)
        shot("card")
        tap(always)
        pause(1.5)
        shot("answered")
        let folded = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Всегда разрешено в Slack")).firstMatch
        let found = folded.waitForExistence(timeout: 5)
        note("RESULT folded row found: \(found)")
        XCTAssertTrue(found, "The answered card does not read Всегда разрешено в Slack")
    }
}
