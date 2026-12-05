import XCTest

final class TableProbe: ProbeCase {
    func testWideTableScrollsSideways() {
        sideways(.light)
    }

    func testWideTableScrollsSidewaysDark() {
        sideways(.dark)
    }

    private func sideways(_ appearance: Appearance) {
        continueAfterFailure = true
        launch("markdown", appearance: appearance)
        let width = screen.width
        let first = app.staticTexts["Ведомство"]
        let last = app.staticTexts["Особенности"]
        let after = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Если хотите")).firstMatch
        let voice = button("Голос", exact: true)
        wait(first, timeout: 20)
        wait(voice, timeout: 20)
        pause(1.5)
        let lastBefore = last.frame
        let firstBefore = first.frame
        let afterBefore = after.frame
        let voiceBefore = voice.frame
        note("screen \(screen)")
        note("before: first \(firstBefore) last \(lastBefore) text below \(afterBefore) voice \(voiceBefore)")
        shot("before")
        let y = firstBefore.midY
        drag(width * 0.85, y, to: width * 0.1, y, speed: 800)
        pause(1.2)
        let lastAfter = last.frame
        let firstAfter = first.frame
        let afterAfter = after.frame
        let voiceAfter = voice.frame
        note("after: first \(firstAfter) last \(lastAfter) text below \(afterAfter) voice \(voiceAfter)")
        shot("after swipe")
        let moved = firstBefore.minX - firstAfter.minX
        note("RESULT \(appearance.rawValue): table moved \(Int(moved)) pt, last column \(Int(lastBefore.minX))→\(Int(lastAfter.minX)), text below \(Int(afterBefore.minX))→\(Int(afterAfter.minX)), voice \(Int(voiceBefore.minX))→\(Int(voiceAfter.minX))")
        XCTAssertGreaterThan(lastBefore.maxX, width, "The wide table already fits the screen")
        XCTAssertGreaterThan(moved, 40, "The wide table did not scroll sideways")
        XCTAssertEqual(afterBefore.minX, afterAfter.minX, accuracy: 0.5, "The text below the table moved with it")
        XCTAssertEqual(voiceBefore.minX, voiceAfter.minX, accuracy: 0.5, "The composer moved")
        XCTAssertLessThanOrEqual(voiceAfter.maxX, width + 0.5, "The composer is wider than the screen")
        drag(width * 0.1, y, to: width * 0.85, y, speed: 800)
        pause(1)
        shot("back")
    }
}
