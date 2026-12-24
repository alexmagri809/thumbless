import UIKit
import XCTest

@MainActor
final class KeyboardTests: XCTestCase {
    /// Every key fits on screen and no two keys overlap, on every iPhone width, including the Duo's.
    func testLayoutFitsAndNeverOverlaps() {
        for width: CGFloat in [320, 375, 390, 393, 430, 466, 669, 678, 932, 951] {   // the last few include the iPhone Duo
            for page in [KeyboardPage.letters, .numbers, .symbols] {
                for globe in [false, true] {
                    for m in [KeyMetrics.portrait, .large, .landscape] {
                        let slots = KeyLayout.slots(page: page, width: width, metrics: m, showGlobe: globe)
                        for (i, a) in slots.enumerated() {
                            XCTAssertGreaterThan(a.frame.width, 20, "\(a.kind) too narrow at \(width)")
                            XCTAssertGreaterThanOrEqual(a.frame.minX, 0)
                            XCTAssertLessThanOrEqual(a.frame.maxX, width + 0.5)
                            XCTAssertLessThanOrEqual(a.frame.maxY, m.keysHeight)
                            for b in slots[(i + 1)...] {
                                XCTAssertFalse(a.frame.insetBy(dx: 0.5, dy: 0.5).intersects(b.frame),
                                               "\(a.kind) overlaps \(b.kind) at \(width)")
                            }
                        }
                    }
                }
            }
        }
    }

    func testLetterRowsMatchStock() {
        let slots = KeyLayout.slots(page: .letters, width: 390, metrics: .portrait, showGlobe: false)
        let chars = slots.compactMap { s -> String? in if case .char(let c) = s.kind { return c }; return nil }
        XCTAssertEqual(chars.joined(), "qwertyuiopasdfghjklzxcvbnm")
        XCTAssertEqual(slots.filter { $0.kind == .space }.count, 1)
    }

    func testMicSitsRightOfSpace() {
        for globe in [false, true] {
            let row = KeyLayout.slots(page: .letters, width: 390, metrics: .portrait, showGlobe: globe).suffix(globe ? 5 : 4)
            XCTAssertEqual(row.map(\.kind).suffix(3), [.space, .mic, .returnKey])
            let letters = KeyLayout.slots(page: .letters, width: 390, metrics: .portrait, showGlobe: globe)
            let m = letters.first { $0.kind == .char("m") }!, mic = letters.first { $0.kind == .mic }!
            XCTAssertEqual(mic.frame.minX, m.frame.minX, accuracy: 0.01)
            XCTAssertEqual(mic.frame.width, m.frame.width, accuracy: 0.01)
        }
    }

    /// Whatever height iOS gives the keyboard, the bottom row stays inside it.
    func testShortKeyboardStillShowsEveryRow() {
        for height: CGFloat in [120, 160, 200, 212, 300] {
            let m = KeyMetrics.portrait.fitted(to: height)
            let slots = KeyLayout.slots(page: .letters, width: 390, metrics: m, showGlobe: false)
            XCTAssertLessThanOrEqual(slots.map(\.frame.maxY).max()!, height)
        }
        XCTAssertEqual(KeyMetrics.portrait.fitted(to: 300), .portrait)
        // With the 44 pt bar: Apple's height, less the 17 pt iOS 27 keeps below other keyboards upright.
        XCTAssertEqual([KeyMetrics.portrait, .large, .landscape].map { $0.keysHeight + 44 }, [253, 270, 189])
    }

    /// Renders the keyboard to PNGs (snapshots/) so the look can be checked without a phone.
    func testRenderSnapshots() throws {
        let cases: [(String, KeyboardPage, Bool, StatusBarView.Mode, ShiftState, Bool, String?)] = [
            ("1-letters-light", .letters, false, .suggestions(["\u{201C}teh\u{201D}", "the", "tech"]), .on, false, "g"),
            ("2-letters-dark", .letters, true, .suggestions([]), .off, false, nil),
            ("3-recording-light", .letters, false, .recording, .off, false, nil),
            ("4-numbers-light-globe", .numbers, false, .transcribing, .off, true, nil),
            ("5-symbols-dark", .symbols, true, .message("Turn on Allow Full Access for Thumbless to dictate. Tap to open Thumbless."), .off, false, nil),
            ("6-capslock-dark", .letters, true, .suggestions(["\u{201C}NASA\u{201D}"]), .locked, false, "q"),
        ]
        for c in cases {
            let image = render(width: 390, page: c.1, dark: c.2, bar: c.3, shift: c.4, globe: c.5, press: c.6)
            let data = try XCTUnwrap(image.pngData())
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = c.0
            attachment.lifetime = .keepAlways
            add(attachment)
            let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("snapshots")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: dir.appendingPathComponent(c.0 + ".png"))
        }
    }

    private func render(width: CGFloat, page: KeyboardPage, dark: Bool, bar mode: StatusBarView.Mode,
                        shift: ShiftState, globe: Bool, press: String?) -> UIImage {
        let m = KeyMetrics.portrait
        let barHeight: CGFloat = 44
        let palette: Palette = dark ? .dark : .light
        let container = UIView(frame: CGRect(x: 0, y: 0, width: width, height: barHeight + m.keysHeight))
        container.backgroundColor = palette.background
        container.overrideUserInterfaceStyle = dark ? .dark : .light

        let bar = StatusBarView(frame: CGRect(x: 0, y: 0, width: width, height: barHeight))
        bar.palette = palette
        bar.mode = mode
        if mode == .recording {
            for i in 0..<40 { bar.push(level: Float(abs(sin(Double(i) / 2.5))) * 0.08) }
        }
        container.addSubview(bar)

        let keys = KeyboardView(frame: CGRect(x: 0, y: barHeight, width: width, height: m.keysHeight))
        keys.metrics = m
        keys.palette = palette
        keys.showsGlobe = globe
        keys.page = page
        keys.shift = shift
        keys.micActive = mode == .recording
        keys.returnType = page == .letters ? .default : .send
        container.addSubview(keys)
        container.layoutIfNeeded()
        bar.layoutIfNeeded()
        keys.layoutIfNeeded()
        if let press { keys.simulatePress(press) }
        // Off-screen views haven't drawn yet; force their draw(_:) before rendering.
        func draw(_ v: UIView) { v.layer.displayIfNeeded(); v.subviews.forEach(draw) }
        draw(container)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: container.bounds.size, format: format).image { ctx in
            container.layer.render(in: ctx.cgContext)
        }
    }
}
