import UIKit

/// Lets UIDevice.playInputClick() make the stock key click.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardViewController: UIInputViewController {
    private let sizer = UIView()   // fills the keyboard and carries its height
    private let bar = StatusBarView()
    private let keys = KeyboardView()
    private var heightConstraint: NSLayoutConstraint?
    private let barHeight: CGFloat = 44
    private var prefs = Prefs.load()
    private var awaitingResult = false
    private var isShowing = false
    /// Words being dictated, shown in the field as provisional (marked) text that each update replaces.
    private var liveText: String?
    private var liveContext: String?   // what was before the cursor when they started
    private var lastResultID: String?
    private var lastMessageID: String?
    private var lastSpace: CFTimeInterval = 0
    private var messageTimer: Timer?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    override func loadView() {
        super.loadView()
        // Copies the view iOS made. With a frame of our own, iOS 27 keeps that height and squeezes the keys.
        let system = inputView
        let v = KeyboardInputView(frame: system?.frame ?? .zero, inputViewStyle: .keyboard)
        v.allowsSelfSizing = true
        v.autoresizingMask = system?.autoresizingMask ?? []
        v.translatesAutoresizingMaskIntoConstraints = system?.translatesAutoresizingMaskIntoConstraints ?? true
        inputView = v
        if viewIfLoaded !== v { view = v }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // iOS 27 ignores a height set on the root view itself, but follows one on a view pinned inside it.
        sizer.translatesAutoresizingMaskIntoConstraints = false
        sizer.isUserInteractionEnabled = false
        view.addSubview(sizer)
        NSLayoutConstraint.activate([
            sizer.topAnchor.constraint(equalTo: view.topAnchor), sizer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sizer.leadingAnchor.constraint(equalTo: view.leadingAnchor), sizer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        view.addSubview(bar)
        view.addSubview(keys)   // above the bar, so key bubbles can overlap it
        bar.delegate = self
        keys.delegate = self
        keys.shift = prefs.autoCapitalize ? .on : .off   // most fields open empty; corrected once on screen
        keys.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        setHeight(barHeight + KeyMetrics.portrait.keysHeight)
        let d = AppGroup.defaults
        lastResultID = d.string(forKey: SharedKey.resultID)
        lastMessageID = d.string(forKey: SharedKey.messageID)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        prefs = Prefs.load()
        applyAppearance()
        haptic.prepare()
    }

    /// iOS 27 can crash a keyboard that reads the text field before it is on screen, and goes back to the previous
    /// keyboard when one is slow to draw, so everything else waits until here.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShowing = true
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }   // or keys near the edges lag
        if hasFullAccess { AppGroup.defaults.set(true, forKey: SharedKey.fullAccess) }
        // Here and not in viewDidLoad: one process can hold several keyboards, and signals go to the last to observe.
        DarwinBus.observe(.state) { [weak self] in self?.sessionChanged() }
        DarwinBus.observe(.result) { [weak self] in self?.resultArrived() }
        refreshAll()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShowing = false
        if liveText != nil {   // keep the words already in the field, and stop
            if SessionStatus.last == .recording { DarwinBus.post(.stop) }
            finishLive()
        }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keys.showsGlobe = needsInputModeSwitchKey
        let compact = traitCollection.verticalSizeClass == .compact
        keys.popupsEnabled = !compact   // stock shows no bubbles in landscape
        setHeight(barHeight + stockMetrics.keysHeight + view.safeAreaInsets.bottom)
    }

    private func setHeight(_ height: CGFloat) {
        if heightConstraint == nil {
            heightConstraint = sizer.heightAnchor.constraint(equalToConstant: height)
            heightConstraint?.priority = UILayoutPriority(999)
            heightConstraint?.isActive = true
        } else if heightConstraint?.constant == height { return }
        heightConstraint?.constant = height
        preferredContentSize.height = height
    }

    private var stockMetrics: KeyMetrics {
        let compact = traitCollection.verticalSizeClass == .compact
        var m = KeyMetrics.stock(width: view.bounds.inset(by: view.safeAreaInsets).width, compact: compact)
        if compact { return m }
        // iOS sets keyboards in from the edges of the iPhone Duo, so there the keys need no margin of their own.
        let outside = ((view.window?.screen.bounds.width ?? view.bounds.width) - view.bounds.width) / 2
        m.sideInset = max(0, m.sideInset - max(0, outside))
        return m
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The safe area keeps keys clear of the home indicator, rounded corners and the iPhone Duo's camera.
        let area = view.bounds.inset(by: view.safeAreaInsets)
        bar.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: barHeight)
        keys.frame = CGRect(x: area.minX, y: area.minY + barHeight, width: area.width, height: max(0, area.height - barHeight))
        keys.metrics = stockMetrics.fitted(to: keys.frame.height)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        if isShowing { refreshAll() }
    }

    private func refreshAll() {
        applyAppearance()
        keys.returnType = textDocumentProxy.returnKeyType ?? .default
        updateShift()
        sessionChanged()
    }

    private func applyAppearance() {
        let system = (view.window?.traitCollection ?? traitCollection).userInterfaceStyle
        let dark = system == .dark || (isShowing && textDocumentProxy.keyboardAppearance == .dark)
        let p: Palette = dark ? .dark : .light
        keys.palette = p
        bar.palette = p
    }

    // MARK: Typing helpers

    private func afterEdit() {
        updateShift()
        refreshSuggestions()
    }

    private func updateShift() {
        guard keys.shift != .locked else { return }
        keys.shift = shouldCapitalize() ? .on : .off
    }

    private func shouldCapitalize() -> Bool {
        guard prefs.autoCapitalize else { return false }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            return before.last.map { $0.isWhitespace } ?? true
        default:
            guard let last = before.last else { return true }
            guard last.isWhitespace else { return false }
            let core = before.trimmingCharacters(in: .whitespaces)   // keeps a trailing newline
            guard let end = core.last else { return true }
            return end.isNewline || ".!?".contains(end)
        }
    }

    private func currentWord() -> String {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        return String(before.reversed().prefix { $0.isLetter || $0 == "'" }.reversed())
    }

    private func refreshSuggestions() {
        switch bar.mode {
        case .recording, .transcribing, .message: return
        case .suggestions: break
        }
        guard prefs.suggestions else { bar.mode = .suggestions([]); return }
        let word = currentWord()
        bar.mode = .suggestions(word.isEmpty ? [] : Suggest.words(for: word))
    }

    // MARK: Dictation

    private func sessionChanged() {
        let d = AppGroup.defaults
        let state = SessionStatus.current
        keys.micActive = state == .recording
        switch state {
        case .recording:
            messageTimer?.invalidate()
            bar.mode = .recording
            bar.push(level: d.float(forKey: SharedKey.level))
            showLive(d.string(forKey: SharedKey.liveText) ?? "")
        case .transcribing:
            bar.waitingText = d.bool(forKey: SharedKey.modelReady) ? "Transcribing…" : "Getting the voice model ready…"
            bar.mode = .transcribing
        case .idle, .off:
            // Not when only the heartbeat is late: the words would go in again with the next update.
            if liveText != nil, [.idle, .off].contains(SessionStatus.last) {
                resultArrived()   // the finished text, if its own signal hasn't landed yet
                finishLive()      // otherwise keep the words as they are
            }
            if bar.mode == .recording || bar.mode == .transcribing { bar.mode = .suggestions([]) }
            refreshSuggestions()
        }
        if let id = d.string(forKey: SharedKey.messageID), id != lastMessageID {
            lastMessageID = id
            if let m = d.string(forKey: SharedKey.message), !m.isEmpty { showMessage(m) }
        }
    }

    private func resultArrived() {
        let d = AppGroup.defaults
        guard let id = d.string(forKey: SharedKey.resultID), id != lastResultID else { return }
        lastResultID = id
        // Only insert what this keyboard asked for; anything else stays in the app's history.
        guard awaitingResult || liveText != nil,
              let text = d.string(forKey: SharedKey.resultText), !text.isEmpty else { return }
        awaitingResult = false
        if liveText != nil {
            finishLive(with: text)
        } else {
            textDocumentProxy.insertText(TextCleaner.joining(text, after: textDocumentProxy.documentContextBeforeInput))
        }
        bar.mode = .suggestions([])
        afterEdit()
    }

    private func showLive(_ text: String) {
        guard isShowing, !text.isEmpty, text != liveText else { return }
        if liveText == nil { liveContext = textDocumentProxy.documentContextBeforeInput }
        liveText = text
        mark(TextCleaner.joining(text, after: liveContext))
    }

    /// Turns the provisional words into normal text: corrected if `text` is given, removed if it is empty.
    private func finishLive(with text: String? = nil) {
        guard liveText != nil else { return }
        if let text { mark(text.isEmpty ? "" : TextCleaner.joining(text, after: liveContext)) }
        liveText = nil
        textDocumentProxy.unmarkText()
    }

    private func mark(_ text: String) {
        textDocumentProxy.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
    }

    /// Typing would overwrite the provisional words, so a key pressed while dictating only finishes the dictation.
    private func finishingDictation() -> Bool {
        switch SessionStatus.current {
        case .recording: stopRecording(); return true
        case .transcribing: return true
        case .idle, .off: finishLive(); return false
        }
    }

    private func stopRecording() {
        awaitingResult = true
        DarwinBus.post(.stop)
        keys.micActive = false
        bar.mode = .transcribing
    }

    private func showMessage(_ text: String) {
        bar.mode = .message(text)
        messageTimer?.invalidate()
        messageTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            if case .message = self.bar.mode {
                self.bar.mode = .suggestions([])
                self.refreshSuggestions()
            }
        }
    }

    /// Keyboards can't open URLs through public API, so reach the host UIApplication through the responder chain.
    private func open(_ url: URL) {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication, app.responds(to: selector) {
                typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let fn = unsafeBitCast(app.method(for: selector), to: OpenURL.self)
                fn(app, selector, url as NSURL, NSDictionary(), nil)
                return
            }
            responder = r.next
        }
        showMessage("Open the Thumbless app to start dictating")
    }
}

extension KeyboardViewController: KeyboardViewDelegate {
    func keyboardKeyDown() {
        UIDevice.current.playInputClick()
        if prefs.haptics, hasFullAccess {
            haptic.impactOccurred(intensity: 0.6)
            haptic.prepare()
        }
    }

    func keyboardInsert(_ text: String) {
        if finishingDictation() { return }
        textDocumentProxy.insertText(text)
        afterEdit()
    }

    func keyboardDelete(word: Bool) {
        if finishingDictation() { return }
        if word {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            var count = 0
            var seenWord = false
            for ch in before.reversed() {
                let boundary = ch.isWhitespace || ch.isPunctuation
                if boundary, seenWord { break }
                if !boundary { seenWord = true }
                count += 1
            }
            for _ in 0..<max(count, 1) { textDocumentProxy.deleteBackward() }
        } else {
            textDocumentProxy.deleteBackward()
        }
        afterEdit()
    }

    func keyboardSpace() {
        if finishingDictation() { return }
        let now = CACurrentMediaTime()
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        // The stock "." shortcut: double space after a word types ". "
        if prefs.doubleSpacePeriod, now - lastSpace < 0.45, before.hasSuffix(" "),
           let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            lastSpace = 0
        } else {
            textDocumentProxy.insertText(" ")
            lastSpace = now
        }
        if keys.page != .letters { keys.page = .letters }
        afterEdit()
    }

    func keyboardReturn() {
        if finishingDictation() { return }
        textDocumentProxy.insertText("\n")
        afterEdit()
    }

    func keyboardMoveCursor(_ offset: Int) {
        if finishingDictation() { return }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        refreshSuggestions()
    }

    func keyboardMic() {
        guard hasFullAccess else {
            showMessage("Turn on Allow Full Access for Thumbless to dictate. Tap to open Thumbless.")
            return
        }
        switch SessionStatus.current {
        case .recording:
            stopRecording()
        case .transcribing:
            break
        case .idle:
            awaitingResult = false
            DarwinBus.post(.start)
            keys.micActive = true
            bar.mode = .recording
        case .off:
            // No live session: open Thumbless, which starts one and begins listening. Swipe back to continue.
            open(URL(string: "thumbless://start")!)
        }
    }
}

extension KeyboardViewController: StatusBarDelegate {
    func barPicked(_ suggestion: String) {
        let word = currentWord()
        let quoted = suggestion.hasPrefix("\u{201C}")
        for _ in 0..<word.count { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText((quoted ? word : suggestion) + " ")
        afterEdit()
    }

    func barCancel() {
        awaitingResult = false
        finishLive(with: "")
        DarwinBus.post(.cancel)
        keys.micActive = false
        bar.mode = .suggestions([])
        refreshSuggestions()
    }

    func barStop() { stopRecording() }

    func barMessageTapped() { open(URL(string: "thumbless://open")!) }
}

/// Spelling suggestions for the bar, from the system's English word list.
enum Suggest {
    private static let checker = UITextChecker()

    static func words(for word: String) -> [String] {
        let language = "en_US"
        let range = NSRange(location: 0, length: (word as NSString).length)
        let misspelled = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false,
                                                       language: language).location != NSNotFound
        let pool = misspelled
            ? (checker.guesses(forWordRange: range, in: word, language: language) ?? [])
            : (checker.completions(forPartialWordRange: range, in: word, language: language) ?? [])
                .filter { $0.lowercased() != word.lowercased() }
        let capitalized = word.first?.isUppercase == true
        let picks = pool.prefix(2).map { capitalized ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
        return ["\u{201C}\(word)\u{201D}"] + picks
    }
}
