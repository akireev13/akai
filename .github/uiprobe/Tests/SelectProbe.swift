import XCTest

final class SelectProbe: ProbeCase {
    func testSelectTextSheetHasNoKeyboard() {
        sheet(.light, message: "Начало вопроса", expected: ["Начало вопроса", "Конец вопроса"], name: "user")
    }

    func testSelectTextSheetHasNoKeyboardDark() {
        sheet(.dark, message: "Начало ответа", expected: ["Начало ответа", "NIF", "curl -s", "Конец ответа"], name: "answer")
    }

    private func sheet(_ appearance: Appearance, message: String, expected: [String], name: String) {
        continueAfterFailure = true
        launch("select", appearance: appearance)
        let bubble = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", message)).firstMatch
        wait(bubble, timeout: 20)
        pause(1.5)
        shot("\(name)-chat")
        bubble.press(forDuration: 1.2)
        pause(1)
        let item = menuItem("Выбрать текст")
        shot("\(name)-menu")
        guard item.exists else {
            XCTFail("The long-press menu has no «Выбрать текст»")
            return
        }
        item.tap()
        let text = app.textViews["select-text"]
        wait(text, timeout: 10)
        pause(1.5)
        let value = (text.value as? String) ?? ""
        let keyboards = app.keyboards.count
        note("RESULT \(appearance.rawValue) \(name): keyboards \(keyboards), text «\(value.prefix(160))»")
        shot("\(name)-sheet")
        XCTAssertEqual(keyboards, 0, "The Select Text sheet opened the keyboard")
        for part in expected {
            XCTAssertTrue(value.contains(part), "The sheet text lacks «\(part)»")
        }
        XCTAssertFalse(value.contains("**"), "The sheet shows raw Markdown")
        XCTAssertFalse(value.contains("```"), "The sheet shows raw Markdown")
        text.doubleTap()
        pause(1)
        note("after double tap: keyboards \(app.keyboards.count)")
        shot("\(name)-sheet-selected")
        XCTAssertEqual(app.keyboards.count, 0, "Selecting a word in the sheet opened the keyboard")
    }
}
