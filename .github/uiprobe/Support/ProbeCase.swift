import XCTest

enum Appearance: String {
    case light, dark
}

enum SwipeDirection {
    case left, right, up, down
}

class ProbeCase: XCTestCase {
    private struct Stop: Error, CustomStringConvertible {
        let description: String
    }

    private final class Reply: @unchecked Sendable {
        var object: [String: Any] = [:]
    }

    static let bundleIdentifier = "dev.kireyeu.akai"
    private static let session = String(Int(Date().timeIntervalSince1970 * 1000))
    private static var sequence = 0
    private static var hostSilent = false

    let app = XCUIApplication(bundleIdentifier: ProbeCase.bundleIdentifier)
    private var shots = 0

    var testName: String {
        let parts = name.split(separator: " ")
        guard parts.count > 1 else { return name }
        return String(parts[1].dropLast())
    }

    var probeName: String {
        "\(String(describing: type(of: self)))/\(testName)"
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        shots = 0
        host("record", probeName)
    }

    override func tearDownWithError() throws {
        if app.state == .runningForeground {
            shot("end")
        }
        pause(0.5)
        host("stop")
        app.terminate()
        try super.tearDownWithError()
    }

    func launch(_ demo: String = "chat", appearance: Appearance = .light, language: String = "ru", claude: Bool = true, arguments: [String] = []) {
        setAppearance(appearance)
        app.launchArguments = [
            "-AkaiDemo", demo,
            "-AkaiClaude", claude ? "on" : "off",
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language == "ru" ? "ru_RU" : "en_US",
        ] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "Akai did not come to the foreground")
        pause(1.5)
    }

    var hubURL: String? {
        ProcessInfo.processInfo.environment["PROBE_HUB"]
    }

    func launchHub(appearance: Appearance = .light, language: String = "ru", arguments: [String] = []) {
        setAppearance(appearance)
        app.launchArguments = [
            "-AkaiHubURL", hubURL ?? "http://127.0.0.1:8765",
            "-AkaiHubKey", "probe",
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language == "ru" ? "ru_RU" : "en_US",
        ] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "Akai did not come to the foreground")
        pause(1.5)
    }

    func setAppearance(_ appearance: Appearance) {
        host("appearance", appearance.rawValue)
    }

    func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    func note(_ message: String) {
        print("PROBE \(probeName): \(message)")
        append("\(message)\n", to: "\(probeName)/notes.txt")
    }

    func element(_ label: String, exact: Bool = false) -> XCUIElement {
        let predicate = exact ? NSPredicate(format: "label == %@", label) : NSPredicate(format: "label CONTAINS %@", label)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    func button(_ label: String, exact: Bool = false) -> XCUIElement {
        let predicate = exact ? NSPredicate(format: "label == %@", label) : NSPredicate(format: "label CONTAINS %@", label)
        return app.buttons.matching(predicate).firstMatch
    }

    func button(startingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func menuItem(_ label: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label == %@", label)
        let candidates = [app.buttons.matching(predicate).firstMatch, app.menuItems.matching(predicate).firstMatch, app.descendants(matching: .any).matching(predicate).firstMatch]
        for _ in 0..<20 {
            if let found = candidates.first(where: { $0.exists && $0.isHittable }) {
                return found
            }
            pause(0.25)
        }
        return candidates[0]
    }

    @discardableResult
    func wait(_ element: XCUIElement, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: timeout) {
            tree("missing")
            XCTFail("Not found: \(element)", file: file, line: line)
        }
        return element
    }

    func waitGone(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while element.exists {
            if Date() > deadline {
                return false
            }
            pause(0.2)
        }
        return true
    }

    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func at(fraction x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    func at(_ element: XCUIElement, _ x: CGFloat = 0.5, _ y: CGFloat = 0.5) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    var screen: CGRect {
        app.frame
    }

    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        wait(element, file: file, line: line).tap()
    }

    func tap(_ x: CGFloat, _ y: CGFloat) {
        at(x, y).tap()
    }

    func longPress(_ element: XCUIElement, seconds: TimeInterval = 1.2, file: StaticString = #filePath, line: UInt = #line) {
        wait(element, file: file, line: line).press(forDuration: seconds)
    }

    func longPress(_ x: CGFloat, _ y: CGFloat, seconds: TimeInterval = 1.2) {
        at(x, y).press(forDuration: seconds)
    }

    func drag(from start: XCUICoordinate, to end: XCUICoordinate, speed: CGFloat = 600, press: TimeInterval = 0.1, hold: TimeInterval = 0) {
        start.press(forDuration: press, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: speed), thenHoldForDuration: hold)
    }

    func drag(_ x1: CGFloat, _ y1: CGFloat, to x2: CGFloat, _ y2: CGFloat, speed: CGFloat = 600, press: TimeInterval = 0.1, hold: TimeInterval = 0) {
        drag(from: at(x1, y1), to: at(x2, y2), speed: speed, press: press, hold: hold)
    }

    func swipe(_ direction: SwipeDirection, on target: XCUIElement? = nil, speed: CGFloat = 1500) {
        let element = target ?? app
        let velocity = XCUIGestureVelocity(rawValue: speed)
        switch direction {
        case .left: element.swipeLeft(velocity: velocity)
        case .right: element.swipeRight(velocity: velocity)
        case .up: element.swipeUp(velocity: velocity)
        case .down: element.swipeDown(velocity: velocity)
        }
    }

    func edgeSwipe(to x: CGFloat = 300, speed: CGFloat = 800) {
        let y = screen.height / 2
        drag(6, y, to: x, y, speed: speed, press: 0.05)
    }

    func waitFor(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() {
                return true
            }
            pause(0.5)
        } while Date() < deadline
        return condition()
    }

    func require(_ condition: Bool, _ message: String) throws {
        guard condition else {
            note("STOP \(message)")
            host("sample", "\(probeName)/stop-sample", timeout: 45)
            tree("stop")
            shot("stop")
            throw Stop(description: message)
        }
    }

    @discardableResult
    func fake(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> [String: Any] {
        guard let base = hubURL, let url = URL(string: base + path) else { return [:] }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("Bearer probe", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let done = DispatchSemaphore(value: 0)
        let reply = Reply()
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                reply.object = object
            } else if let error {
                reply.object = ["transport_error": error.localizedDescription]
            }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 20)
        return reply.object
    }

    func shot(_ label: String) {
        shots += 1
        let name = String(format: "%02d-%@", shots, clean(label))
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        write(image.pngRepresentation, to: "\(probeName)/\(name).png")
    }

    func tree(_ label: String) {
        let text = app.debugDescription
        let attachment = XCTAttachment(string: text)
        attachment.name = "tree-\(clean(label))"
        attachment.lifetime = .keepAlways
        add(attachment)
        write(Data(text.utf8), to: "\(probeName)/tree-\(clean(label)).txt")
    }

    func host(_ command: String, _ argument: String = "", timeout: TimeInterval = 20) {
        guard !ProbeCase.hostSilent, let channel = ProcessInfo.processInfo.environment["PROBE_CHANNEL"] else { return }
        ProbeCase.sequence += 1
        let id = "\(ProbeCase.session)-\(String(format: "%05d", ProbeCase.sequence))"
        let folder = URL(fileURLWithPath: channel)
        let temporary = folder.appendingPathComponent("\(id).tmp")
        do {
            try "\(command) \(argument)\n".write(to: temporary, atomically: false, encoding: .utf8)
            try FileManager.default.moveItem(at: temporary, to: folder.appendingPathComponent("\(id).req"))
        } catch {
            print("PROBE host channel unavailable: \(error)")
            ProbeCase.hostSilent = true
            return
        }
        let done = folder.appendingPathComponent("\(id).done").path
        let deadline = Date().addingTimeInterval(timeout)
        while !FileManager.default.fileExists(atPath: done) {
            if Date() > deadline {
                print("PROBE host did not answer \(command)")
                ProbeCase.hostSilent = true
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func clean(_ label: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return String(label.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
    }

    private func write(_ data: Data, to relative: String) {
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent(relative)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    private func append(_ text: String, to relative: String) {
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent(relative)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }
}
