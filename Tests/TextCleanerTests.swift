import XCTest

final class TextCleanerTests: XCTestCase {
    func testDropsTrailingPeriodAndFillers() {
        var p = Prefs()
        XCTAssertEqual(TextCleaner.clean("Um, so we ship it on Friday.", p), "So we ship it on Friday")
        XCTAssertEqual(TextCleaner.clean("Is it done?", p), "Is it done?")
        XCTAssertEqual(TextCleaner.clean("  It works...  ", p), "It works")
        p.trailingPeriod = true
        XCTAssertEqual(TextCleaner.clean("We ship, uh, Friday.", p), "We ship, Friday.")
    }

    func testKeepsWordsThatLookLikeFillers() {
        let p = Prefs()
        XCTAssertEqual(TextCleaner.clean("The drum and the hum", p), "The drum and the hum")
        XCTAssertEqual(TextCleaner.clean("Ahead of schedule", p), "Ahead of schedule")
    }

    func testLowercaseStyle() {
        var p = Prefs()
        p.lowercase = true
        XCTAssertEqual(TextCleaner.clean("Hello There.", p), "hello there")
    }

    func testReplacements() {
        var p = Prefs()
        p.replacements = [Replacement(spoken: "chat gpt", written: "ChatGPT")]
        XCTAssertEqual(TextCleaner.clean("open chat gpt now", p), "Open ChatGPT now")
    }

    func testJoining() {
        XCTAssertEqual(TextCleaner.joining("hi", after: nil), "hi")
        XCTAssertEqual(TextCleaner.joining("hi", after: "Hey"), " hi")
        XCTAssertEqual(TextCleaner.joining("hi", after: "Hey "), "hi")
        XCTAssertEqual(TextCleaner.joining(", ok", after: "Hey"), ", ok")
        XCTAssertEqual(TextCleaner.joining("hi", after: "(") , "hi")
    }

    func testLongDictationSplitsAtThePause() throws {
        XCTAssertNil(LiveTranscript.cut(in: [Float](repeating: 0.1, count: 17 * 16_000)))
        var audio = [Float](repeating: 0.1, count: 26 * 16_000)
        for i in (13 * 16_000)..<(14 * 16_000) { audio[i] = 0 }   // a pause at 13 seconds
        let cut = try XCTUnwrap(LiveTranscript.cut(in: audio))
        XCTAssertTrue((13 * 16_000...14 * 16_000).contains(cut))
        var t = LiveTranscript()
        t.settle(" First part.", samples: cut)
        XCTAssertEqual(t.offset, cut)
        XCTAssertEqual(t.joined(" Second part."), "First part. Second part.")
        XCTAssertEqual(t.joined(""), "First part.")
        XCTAssertEqual(t.joined("and more."), "First part and more.")
        XCTAssertEqual(t.joined("iPhone next."), "First part. iPhone next.")
        t.settle("See you at 3 p.m.", samples: 1)
        XCTAssertEqual(t.joined("or later."), "First part. See you at 3 p.m. or later.")
    }

    func testPrefsSurviveNewFields() throws {
        let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"lowercase":true,"engine":"cloud","commas":"unknown"}"#.utf8))
        XCTAssertTrue(p.lowercase)
        XCTAssertFalse(p.trailingPeriod)
        XCTAssertEqual(p.commas, .auto)
    }

    func testSignedGroupFromProfile() throws {
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "Entitlements": ["com.apple.security.application-groups": ["group.com.alexmagri.utter.ABC123"]]
        ], format: .xml, options: 0)
        let profile = Data([0x30, 0x82, 0xFF]) + plist + Data([0x00, 0xFF])
        XCTAssertEqual(AppGroup.signedGroup(in: profile), "group.com.alexmagri.utter.ABC123")
        XCTAssertNil(AppGroup.signedGroup(in: Data([0x30, 0x82])))
    }

    func testWordHintsStayShort() {
        XCTAssertLessThan(Prefs.vocabulary.count, 200)   // more would eat into the text Whisper can write
        var p = Prefs()
        p.dictionary = ["Kowalczyk"]
        XCTAssertTrue(p.prompt.hasSuffix("Kowalczyk"))
    }

    func testStyles() {
        func styled(_ s: Style) -> String { TextCleaner.clean(Style.sample, s.apply(to: Prefs())) }
        let formal = "Hey, are you free for lunch? That place was great! I can do noon, or one if that's easier. Let me know."
        XCTAssertEqual(styled(.formal), formal)
        XCTAssertEqual(styled(.casual), String(formal.dropLast()))
        XCTAssertEqual(styled(.veryCasual),
                       "hey are you free for lunch? that place was great! i can do noon or one if that's easier. let me know")
        XCTAssertEqual(Style.current(Prefs()), .casual)
        var custom = Prefs()
        custom.periods = .newLine
        XCTAssertNil(Style.current(custom))
    }

    func testPunctuationOnlyWhereSpoken() {
        var p = Prefs()
        p.commas = .spoken
        p.periods = .spoken
        XCTAssertEqual(TextCleaner.clean("Well, I paid 1,000 dollars. It was, like, a lot.", p),
                       "Well I paid 1,000 dollars It was like a lot")
        XCTAssertEqual(TextCleaner.clean("Hi Sam, comma, the build is done, period. Call me, exclamation point.", p),
                       "Hi Sam, the build is done. Call me!")
    }

    func testSpokenMarksAndNewLines() {
        var p = Prefs()
        XCTAssertEqual(TextCleaner.clean("Is it done question mark", p), "Is it done?")
        XCTAssertEqual(TextCleaner.clean("First item, new line, second item. New paragraph. The end.", p),
                       "First item\nSecond item\n\nThe end")
        XCTAssertEqual(TextCleaner.clean("The trial period. It needs a comma. We have a new line of shoes.", p),
                       "The trial period. It needs a comma. We have a new line of shoes")
        XCTAssertEqual(TextCleaner.clean("During that period we shipped a comma separated file.", p),
                       "During that period we shipped a comma separated file")
        p.periods = .newLine
        XCTAssertEqual(TextCleaner.clean("See Dr. Lee at 5. Is Next.js up? Tell me.", p),
                       "See Dr. Lee at 5\nIs Next.js up?\nTell me")
    }

    func testQuestionAndExclamationMarksCanBeOff() {
        var p = Prefs()
        p.questionMarks = false
        p.exclamations = false
        XCTAssertEqual(TextCleaner.clean("Wow! Are you sure?", p), "Wow. Are you sure")
        XCTAssertEqual(TextCleaner.clean("iPhone works", p), "iPhone works")
    }
}
