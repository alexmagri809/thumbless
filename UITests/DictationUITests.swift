import XCTest

/// Run through scripts/ui_test.sh, which turns the Thumbless keyboard on and makes the speech file.
final class DictationUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testWordsAppearWhileTalking() throws {
        app.launchEnvironment["TEST_AUDIO"] = "/tmp/speech.wav"
        app.launch()
        shot("1-home")
        getVoiceModel()

        let field = openField()
        switchKeyboard(toOurs: true)
        dictate.tap()
        var seen: [String] = [], times: [Int] = []
        let start = Date()
        let stop = app.descendants(matching: .any)["Stop dictation"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        for _ in 0..<60 where !(seen.last ?? "").contains("elephant") {   // the last word of the speech
            Thread.sleep(forTimeInterval: 1)
            let text = field.value as? String ?? ""
            guard text != seen.last else { continue }
            seen.append(text)
            times.append(Int(Date().timeIntervalSince(start)))
            if seen.count == 3 { shot("5-talking") }
        }
        print("LIVE:", zip(times, seen).map { "\($0)s \($1)" })
        stop.tap()
        _ = app.staticTexts["Finishing up"].waitForExistence(timeout: 3)
        XCTAssertTrue(app.staticTexts["Finishing up"].waitForNonExistence(timeout: 90), "Never finished")
        Thread.sleep(forTimeInterval: 2)
        let final = field.value as? String ?? ""
        print("FINAL:", final)
        shot("6-finished")
        XCTAssertGreaterThan(seen.count, 3, "Words should build up while talking")
        for text in seen + [final] {
            XCTAssertLessThanOrEqual(text.components(separatedBy: "push the fix").count, 2, "Said once, written twice: \(text)")
        }
        for word in ["GitHub", "restaurant", "budget", "elephant"] {   // start, middle and end
            XCTAssertTrue(final.localizedCaseInsensitiveContains(word), "Lost \(word): \(final)")
        }
        XCTAssertFalse(final.hasSuffix("."))
    }

    /// Upright and sideways, every row sits where Apple's does.
    @MainActor
    func testKeysMatchApple() {
        app.launch()
        openField()
        for way in ["upright", "sideways"] {
            XCUIDevice.shared.orientation = way == "upright" ? .portrait : .landscapeLeft
            Thread.sleep(forTimeInterval: 2)
            switchKeyboard(toOurs: false)
            shot("2-apple-\(way)")
            let apple = ["Q", "L", "M"].map { app.keys[$0].firstMatch.frame }
            app.buttons["shift"].firstMatch.tap()
            shot("3-apple-\(way)-small")
            app.buttons["shift"].firstMatch.tap()
            switchKeyboard(toOurs: true)
            shot("4-thumbless-\(way)")
            let ours = ["Q", "L", "M"].map { app.keys[$0].firstMatch.frame }
            print("KEYS", way, "Apple", apple, "Thumbless", ours, "window", app.frame)
            for line in app.debugDescription.split(separator: "\n") where line.contains("'inputView'") { print("KEYS", way, line) }
            keys["shift"].firstMatch.tap()
            shot("5-thumbless-\(way)-small")
            keys["shift"].firstMatch.tap()
            for (a, u) in zip(apple, ours) {
                XCTAssertEqual(a.midX, u.midX, accuracy: 3, way)
                XCTAssertEqual(a.minY, u.minY, accuracy: 5, way)   // iOS keeps other keyboards a few points higher
            }
            XCTAssertEqual(apple[2].minY - apple[0].minY, ours[2].minY - ours[0].minY, accuracy: 2, "\(way): rows squeezed")
        }
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testStyleChangesTheSample() {
        app.launch()
        app.buttons["Style"].firstMatch.tap()
        let sample = app.staticTexts["sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        shot("8-style")
        app.buttons["Formal"].tap()
        XCTAssertTrue(sample.label.hasSuffix("know."), sample.label)
        app.buttons["Very casual"].tap()
        XCTAssertTrue(sample.label.hasPrefix("hey are"), sample.label)
        app.buttons["Casual"].tap()
        XCTAssertTrue(sample.label.hasSuffix("know"), sample.label)
        app.buttons["Words"].firstMatch.tap()
        shot("9-words")
    }

    /// scripts/ui_test.sh runs this one with the simulator in dark mode.
    @MainActor
    func testDarkKeyboards() {
        app.launch()
        shot("10-home-dark")
        openField()
        switchKeyboard(toOurs: false)
        shot("11-apple-keyboard-dark")
        switchKeyboard(toOurs: true)
        shot("12-thumbless-dark")
    }

    /// The voice model has to be ready before words can appear. A failed download is reported, then tried again.
    @MainActor
    private func getVoiceModel() {
        let busy = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Downloading the' OR label BEGINSWITH 'Getting the'")).firstMatch
        let button = app.buttons.matching(NSPredicate(format: "label IN {'Download', 'Try again'}")).firstMatch
        for _ in 0..<4 where button.waitForExistence(timeout: 5) {
            if button.label == "Try again" { print("MODEL failed:", app.staticTexts.allElementsBoundByIndex.map(\.label)) }
            button.tap()
            let start = Date()
            while busy.waitForExistence(timeout: 8) { _ = busy.waitForNonExistence(timeout: 300) }
            print("MODEL took", Date().timeIntervalSince(start))
        }
        XCTAssertFalse(button.exists, "No voice model")
    }

    @MainActor private var keys: XCUIElementQuery { app.descendants(matching: .any) }
    @MainActor private var dictate: XCUIElement { keys["Dictate with Thumbless"].firstMatch }

    @MainActor @discardableResult
    private func openField() -> XCUIElement {
        let field = keys["try"].firstMatch
        for _ in 0..<4 where !field.isHittable { app.swipeUp() }
        field.tap()
        return field
    }

    /// iOS opens whichever keyboard was used last. On a busy test Mac ours can take so long to start the first time
    /// that iOS puts Apple's back, so this tries again.
    @MainActor
    private func switchKeyboard(toOurs: Bool) {
        let next = app.buttons["Next keyboard"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        for attempt in 1...6 {
            if dictate.waitForExistence(timeout: 8) == toOurs { break }
            next.tap()
            let start = Date()
            let done = toOurs ? dictate.waitForExistence(timeout: 30) : dictate.waitForNonExistence(timeout: 15)
            print("SWITCH to", toOurs ? "Thumbless" : "Apple", "try", attempt, done, Date().timeIntervalSince(start), "tapped", start)
            if !done { shot("0-not-switched") }
        }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(dictate.exists, toOurs)
    }

    @MainActor
    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let device = UIDevice.current.name.replacingOccurrences(of: " ", with: "-")
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? png.write(to: dir.appendingPathComponent("\(device)-\(name).png"))
    }
}
