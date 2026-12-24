import UIKit

enum ShiftState {
    case off, on, locked
}

protocol KeyboardViewDelegate: AnyObject {
    func keyboardKeyDown()
    func keyboardInsert(_ text: String)
    func keyboardDelete(word: Bool)
    func keyboardSpace()
    func keyboardReturn()
    func keyboardMic()
    func keyboardMoveCursor(_ offset: Int)
}

/// The key area. Touches are handled here (not per key) so gaps between keys still hit the
/// nearest key, rolling taps commit in order, and slides work like the stock keyboard.
final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?
    /// A real control so the system's input-mode menu works (tap: next keyboard, hold: list).
    let globeButton = UIButton(type: .custom)

    var metrics = KeyMetrics.portrait { didSet { if oldValue != metrics { rebuild() } } }
    var palette = Palette.light { didSet { if oldValue != palette { keyViews.forEach { $0.palette = palette } } } }
    var page: KeyboardPage = .letters { didSet { if oldValue != page { rebuild() } } }
    var shift: ShiftState = .off { didSet { if oldValue != shift { relabel() } } }
    var showsGlobe = false { didSet { if oldValue != showsGlobe { rebuild() } } }
    var returnType: UIReturnKeyType = .default { didSet { if oldValue != returnType { relabel() } } }
    var micActive = false { didSet { if oldValue != micActive { relabel() } } }
    var popupsEnabled = true

    private var keyViews: [KeyView] = []
    private var active: [UITouch: TouchState] = [:]
    private var lastShiftTap: CFTimeInterval = 0
    private let popup = KeyPopupView()

    private final class TouchState {
        var key: KeyView
        var point: CGPoint
        var timer: Timer?
        var trackpad = false
        var trackX: CGFloat = 0
        var alternates: AlternatesView?
        var viaPageKey = false
        var repeats = 0
        init(key: KeyView, point: CGPoint) { self.key = key; self.point = point }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        globeButton.accessibilityLabel = "Next keyboard"
        addSubview(globeButton)
        popup.isHidden = true
        addSubview(popup)
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Layout

    private func currentSlots() -> [KeySlot] {
        KeyLayout.slots(page: page, width: bounds.width > 0 ? bounds.width : 375, metrics: metrics, showGlobe: showsGlobe)
    }

    private func rebuild() {
        hidePopup()
        keyViews.forEach { $0.removeFromSuperview() }
        keyViews = currentSlots().map { slot -> KeyView in
            let v = KeyView(kind: slot.kind)
            v.palette = palette
            v.layer.cornerRadius = metrics.cornerRadius
            v.frame = slot.frame
            insertSubview(v, belowSubview: globeButton)
            return v
        }
        relabel()
        // Fingers still down now point at whatever key is under them on the new page.
        for (touch, st) in active {
            if let k = key(at: st.point) { st.key = k } else { active[touch] = nil }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let slots = currentSlots()
        if slots.map(\.kind) != keyViews.map(\.kind) { rebuild() }
        for (v, s) in zip(keyViews, slots) { v.frame = s.frame }
        if let g = keyViews.first(where: { $0.kind == .globe }) {
            globeButton.frame = g.frame
            globeButton.isHidden = false
        } else {
            globeButton.isHidden = true
        }
        bringSubviewToFront(globeButton)
        bringSubviewToFront(popup)
    }

    private func relabel() {
        for v in keyViews {
            v.accent = nil
            v.alpha = micActive && v.kind != .mic ? 0.4 : 1   // while dictating, any key just finishes
            switch v.kind {
            case .char(let c):
                let capital = page != .letters || shift != .off
                v.setText(display(c), size: metrics.letterSize + (capital ? 0 : 2), lift: metrics.letterLift + (capital ? 0 : 1.5))
            case .shift:
                v.setSymbol(shift == .locked ? "capslock.fill" : shift == .on ? "shift.fill" : "shift")
            case .delete:
                v.setSymbol("delete.left")
            case .space:
                v.setText("", size: 16)   // stock leaves it blank
            case .returnKey:
                let (title, blue) = Self.returnTitle(returnType)
                if title == "return" { v.setSymbol("return.left") } else { v.setText(title, size: 17) }
                v.accent = blue ? .systemBlue : nil
            case .mic:
                v.setSymbol(micActive ? "stop.fill" : "mic")
                v.accent = micActive ? .systemRed : nil
            case .globe:
                v.setSymbol("globe")
            case .page(let p):
                v.setText(p == .letters ? "ABC" : p == .numbers ? "123" : "#+=", size: 17)
            }
            v.accessibilityLabel = spoken(v.kind)
        }
    }

    private func spoken(_ kind: KeyKind) -> String {
        switch kind {
        case .char(let c): return display(c)
        case .shift: return "shift"
        case .delete: return "delete"
        case .space: return "space"
        case .returnKey: return Self.returnTitle(returnType).0
        case .mic: return micActive ? "Stop dictation" : "Dictate with Thumbless"
        case .globe: return "Next keyboard"
        case .page(let p): return p == .letters ? "letters" : p == .numbers ? "numbers" : "symbols"
        }
    }

    private func display(_ c: String) -> String { page == .letters && shift != .off ? c.uppercased() : c }

    static func returnTitle(_ type: UIReturnKeyType) -> (String, Bool) {
        switch type {
        case .go: return ("go", true)
        case .google, .yahoo, .search: return ("search", true)
        case .join: return ("join", true)
        case .next: return ("next", false)
        case .route: return ("route", true)
        case .send: return ("send", true)
        case .done: return ("done", true)
        case .emergencyCall: return ("SOS", true)
        case .continue: return ("continue", true)
        default: return ("return", false)
        }
    }

    /// Nearest key, so the gaps between keys never swallow a tap.
    private func key(at p: CGPoint) -> KeyView? {
        var best: KeyView?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for v in keyViews {
            let f = v.frame
            let dx = max(f.minX - p.x, 0, p.x - f.maxX)
            let dy = max(f.minY - p.y, 0, p.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestDistance { bestDistance = d; best = v }
        }
        return bestDistance < 40 * 40 ? best : nil
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self)
            guard let k = key(at: p) else { continue }
            // Rolling typing: a new finger commits any character still held by another.
            for (other, st) in active where st.alternates == nil && !st.trackpad {
                if case .char = st.key.kind {
                    commit(st)
                    finish(st)
                    active[other] = nil
                }
            }
            let st = TouchState(key: k, point: p)
            active[t] = st
            begin(st)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let st = active[t] else { continue }
            let p = t.location(in: self)
            st.point = p
            if st.trackpad {
                let steps = Int((p.x - st.trackX) / 9)
                if steps != 0 {
                    delegate?.keyboardMoveCursor(steps)
                    st.trackX += CGFloat(steps) * 9
                }
                continue
            }
            if let alternates = st.alternates {
                alternates.select(x: convert(p, to: alternates).x)
                continue
            }
            var slidable = st.viaPageKey
            if case .char = st.key.kind { slidable = true }
            guard slidable, let k = key(at: p), k !== st.key, case .char = k.kind else { continue }
            st.timer?.invalidate()
            st.timer = nil
            unpress(st.key)
            st.key = k
            press(k)
            scheduleAlternates(st)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard let st = active.removeValue(forKey: t) else { continue }
            commit(st)
            finish(st)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if let st = active.removeValue(forKey: t) { finish(st) }
        }
    }

    private func begin(_ st: TouchState) {
        delegate?.keyboardKeyDown()
        switch st.key.kind {
        case .char:
            press(st.key)
            scheduleAlternates(st)
        case .delete:
            st.key.isPressed = true
            delegate?.keyboardDelete(word: false)
            st.timer = after(0.45) { [weak self] in self?.startRepeat(st) }
        case .shift:
            tapShift()
        case .page(let p):
            page = p   // switches on touch down, like stock, so you can slide onto a symbol
            st.viaPageKey = true
            if let k = key(at: st.point) { st.key = k }
        case .space:
            st.key.isPressed = true
            st.timer = after(0.5) { [weak self] in self?.startTrackpad(st) }
        case .returnKey, .mic:
            st.key.isPressed = true
        case .globe:
            break
        }
    }

    private func commit(_ st: TouchState) {
        if st.trackpad { return }
        if let alternates = st.alternates {
            if let s = alternates.selected { delegate?.keyboardInsert(s) }
            return
        }
        switch st.key.kind {
        case .char(let c):
            delegate?.keyboardInsert(display(c))
            // Stock returns to letters after a slide from 123, or after an apostrophe.
            if page != .letters, st.viaPageKey || c == "'" { page = .letters }
        case .space:
            delegate?.keyboardSpace()
        case .returnKey:
            delegate?.keyboardReturn()
        case .mic:
            delegate?.keyboardMic()
        default:
            break
        }
    }

    private func finish(_ st: TouchState) {
        st.timer?.invalidate()
        st.timer = nil
        if st.trackpad { keyViews.forEach { $0.contentHidden = false } }
        st.alternates?.removeFromSuperview()
        st.alternates = nil
        unpress(st.key)
    }

    private func press(_ k: KeyView) {
        if popupsEnabled, case .char(let c) = k.kind {
            popup.show(over: k.frame, text: display(c), in: bounds, palette: palette)
            popup.owner = k
            popup.isHidden = false
            bringSubviewToFront(popup)
        } else {
            k.isPressed = true
        }
    }

    private func unpress(_ k: KeyView) {
        k.isPressed = false
        if popup.owner === k { hidePopup() }
    }

    private func hidePopup() {
        popup.isHidden = true
        popup.owner = nil
    }

    private func after(_ seconds: TimeInterval, _ f: @escaping () -> Void) -> Timer {
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in f() }
    }

    private func tapShift() {
        let now = CACurrentMediaTime()
        switch shift {
        case .locked: shift = .off
        case .on: shift = now - lastShiftTap < 0.35 ? .locked : .off
        case .off: shift = .on
        }
        lastShiftTap = now
    }

    /// Hold delete: characters every 0.1s, then whole words after about two seconds.
    private func startRepeat(_ st: TouchState) {
        st.timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            st.repeats += 1
            if st.repeats <= 20 {
                self?.delegate?.keyboardDelete(word: false)
            } else if st.repeats % 2 == 0 {
                self?.delegate?.keyboardDelete(word: true)
            }
        }
    }

    /// Hold space: the keyboard turns into a trackpad that moves the cursor.
    private func startTrackpad(_ st: TouchState) {
        st.trackpad = true
        st.trackX = st.point.x
        st.key.isPressed = false
        keyViews.forEach { $0.contentHidden = true }
        delegate?.keyboardKeyDown()
    }

    private func scheduleAlternates(_ st: TouchState) {
        guard case .char(let c) = st.key.kind, Alternates.map[c.lowercased()] != nil else { return }
        st.timer = after(0.45) { [weak self] in self?.showAlternates(st) }
    }

    private func showAlternates(_ st: TouchState) {
        guard case .char(let c) = st.key.kind, let options = Alternates.map[c.lowercased()] else { return }
        let shown = options.map { display($0) }
        hidePopup()
        st.key.isPressed = false
        let cell = max(st.key.frame.width, 30)
        let width = AlternatesView.width(count: shown.count, cell: cell)
        let x = min(max(st.key.frame.midX - cell / 2 - 4, 0), bounds.width - width)
        let v = AlternatesView(options: shown, cell: cell, palette: palette)
        v.frame = CGRect(x: x, y: st.key.frame.minY - 54, width: width, height: 48)
        addSubview(v)
        st.alternates = v
        v.select(x: convert(st.point, to: v).x)
        delegate?.keyboardKeyDown()
    }

    /// Shows the press bubble for a character key. Used by the snapshot tests.
    func simulatePress(_ char: String) {
        layoutIfNeeded()
        if let k = keyViews.first(where: { $0.kind == .char(char) }) { press(k) }
    }
}
