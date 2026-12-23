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
        let download = app.buttons["Download"]
        if download.waitForExistence(timeout: 3) {
            download.tap()
            // The voice model has to be ready before words can appear.
            for label in ["Downloading the", "Getting the"] {
                let step = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
                _ = step.waitForExistence(timeout: 5)
                XCTAssertTrue(step.waitForNonExistence(timeout: 300), "\(label) never finished")
            }
        }

        let field = app.descendants(matching: .any)["try"].firstMatch
        for _ in 0..<4 where !field.isHittable { app.swipeUp() }
        field.tap()
        switchKeyboard(toOurs: false)
        shot("2-apple-keyboard-capitals")
        app.buttons["shift"].firstMatch.tap()
        shot("3-apple-keyboard")
        app.buttons["shift"].firstMatch.tap()
        let apple = ["Q", "L", "M"].map { app.keys[$0].firstMatch.frame }
        switchKeyboard(toOurs: true)
        shot("4-thumbless")
        let ours = ["Q", "L", "M"].map { app.keys[$0].firstMatch.frame }
        print("KEYS: Apple", apple, "Thumbless", ours)
        for (a, u) in zip(apple, ours) {
            XCTAssertEqual(a.midX, u.midX, accuracy: 3)
            XCTAssertEqual(a.midY, u.midY, accuracy: 3)
            XCTAssertGreaterThan(u.height, 42, "The rows are squeezed")
        }
        let dictate = app.descendants(matching: .any)["Dictate with Thumbless"].firstMatch
        XCTAssertTrue(dictate.waitForExistence(timeout: 5), "Can't see Thumbless's keys")

        dictate.tap()
        var seen: [String] = []
        let stop = app.descendants(matching: .any)["Stop dictation"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        for i in 0..<60 where !(seen.last ?? "").contains("elephant") {   // the last word of the speech
            Thread.sleep(forTimeInterval: 1)
            let text = field.value as? String ?? ""
            if text != seen.last { seen.append(text) }
            if i == 6 { shot("5-talking") }
        }
        print("LIVE:", seen)
        stop.tap()
        Thread.sleep(forTimeInterval: 12)
        let final = field.value as? String ?? ""
        print("FINAL:", final)
        shot("6-finished")
        XCTAssertGreaterThan(seen.count, 3, "Words should build up while talking")
        for word in ["GitHub", "restaurant", "budget", "elephant"] {   // start, middle and end
            XCTAssertTrue(final.localizedCaseInsensitiveContains(word), "Lost \(word): \(final)")
        }
        XCTAssertFalse(final.hasSuffix("."))

        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        shot("7-landscape")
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
        let field = app.descendants(matching: .any)["try"].firstMatch
        for _ in 0..<4 where !field.isHittable { app.swipeUp() }
        field.tap()
        switchKeyboard(toOurs: false)
        shot("11-apple-keyboard-dark")
        switchKeyboard(toOurs: true)
        shot("12-thumbless-dark")
        print(app.debugDescription)
    }

    /// iOS opens whichever keyboard was used last. Only Apple's has a "Typing Predictions" bar.
    @MainActor
    private func switchKeyboard(toOurs: Bool) {
        let next = app.buttons["Next keyboard"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        let apple = app.otherElements["Typing Predictions"].firstMatch
        if apple.waitForExistence(timeout: 2) == toOurs { next.tap() }
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(apple.exists, !toOurs)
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
