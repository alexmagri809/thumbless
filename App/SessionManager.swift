import AVFoundation
import Combine
import UIKit

struct HistoryItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    var date = Date()
}

/// Keeps the mic open in the background (iOS keyboards can't record), records on the keyboard's
/// signal, transcribes, and hands the text back through the App Group.
@MainActor
final class SessionManager: ObservableObject {
    static let shared = SessionManager()

    @Published private(set) var state: SessionState = .off
    @Published var showSwipeBack = false
    @Published private(set) var model = ModelState.missing
    @Published private(set) var lastText = ""   // live while recording, then the finished text
    @Published private(set) var copied = false
    @Published private(set) var history: [HistoryItem] = []

    enum ModelState: Equatable {
        case missing, downloading(Double), loading, ready, failed(String)
    }

    private let local = LocalWhisper()     // accurate: the finished text
    private let preview = LocalWhisper()   // quick: the words shown while talking
    private var live: Task<LiveTranscript, Never>?
    private var modelTask: Task<Void, Never>?
    private let engine = AVAudioEngine()
    private let recorder = Recorder()
    private let defaults = AppGroup.defaults
    private var heartbeat: Timer?
    private var lastActivity = Date()
    private var recordingStarted = Date()

    private init() {
        if let data = UserDefaults.standard.data(forKey: "history"),
           let saved = try? JSONDecoder().decode([HistoryItem].self, from: data) { history = saved }
        publish(.off)
        defaults.set(false, forKey: SharedKey.modelReady)
        DarwinBus.observe(.start) { [weak self] in self?.startRecording() }
        DarwinBus.observe(.stop) { [weak self] in self?.stopRecording() }
        DarwinBus.observe(.cancel) { [weak self] in self?.cancelRecording() }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                               queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor in self?.endSession(message: "Dictation stopped by a call or another app") }
        }
        // iOS stops the engine whenever the mic changes, such as when AirPods connect.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            Task { @MainActor in self?.micChanged() }
        }
        if LocalWhisper.isDownloaded { prepareModel() }
    }

    // MARK: Session

    func startSessionFromApp() {
        Task {
            guard await micAllowed() else { notify("Allow microphone access for Thumbless in Settings"); return }
            do { try startSession() } catch { notify("Couldn't start the microphone: \(error.localizedDescription)") }
        }
    }

    private func startSession() throws {
        guard state == .off else { return }
        #if DEBUG
        if testAudio != nil { return sessionStarted() }
        #endif
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetooth, .defaultToSpeaker])
        try audio.setActive(true)
        try startEngine()
        sessionStarted()
    }

    private func micChanged() {
        guard state != .off, !engine.isRunning else { return }
        do { try startEngine() } catch { endSession(message: "The microphone was disconnected") }
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw ThumblessError("No microphone available") }
        recorder.attach(to: input, format: format)
        engine.prepare()
        try engine.start()
    }

    #if DEBUG
    private let testAudio = ProcessInfo.processInfo.environment["TEST_AUDIO"].map(URL.init(fileURLWithPath:))
    #endif

    private func sessionStarted() {
        lastActivity = Date()
        publish(.idle)
        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // Load the model now, while the app is in front; loading in the background is slow.
        prepareModel()
    }

    func endSession(message: String?) {
        live?.cancel()
        recorder.cancel()
        recorder.detach(from: engine.inputNode)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        heartbeat?.invalidate()
        heartbeat = nil
        publish(.off)
        if let message { notify(message) }
    }

    private func tick() {
        defaults.set(Date().timeIntervalSince1970, forKey: SharedKey.heartbeat)
        let idleLimit = Double(max(1, Prefs.load().sessionMinutes)) * 60
        if state == .idle, Date().timeIntervalSince(lastActivity) > idleLimit { endSession(message: nil) }
        if state == .recording, Date().timeIntervalSince(recordingStarted) > 600 { stopRecording() }
    }

    private func micAllowed() async -> Bool {
        #if DEBUG
        if testAudio != nil { return true }
        #endif
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    // MARK: Recording

    func startRecording() {
        Task {
            if state == .off {
                guard await micAllowed() else { notify("Allow microphone access for Thumbless in Settings"); return }
                do { try startSession() } catch {
                    notify("Couldn't start the microphone: \(error.localizedDescription)")
                    return
                }
            }
            guard state == .idle else { return }
            lastText = ""
            copied = false
            defaults.set("", forKey: SharedKey.liveText)
            recorder.begin()
            #if DEBUG
            if let testAudio { recorder.replay(testAudio) }
            #endif
            recordingStarted = Date()
            publish(.recording)
            let prefs = Prefs.load(), previous = live
            live = Task {
                _ = await previous?.value
                return await streamWords(prefs)
            }
        }
    }

    func stopRecording() {
        guard state == .recording else { return }
        let audio = recorder.finish()
        publish(.transcribing)
        live?.cancel()
        Task {
            await finishTranscription(audio, after: await live?.value ?? LiveTranscript())
            lastActivity = Date()
            if state == .transcribing { publish(.idle) }
        }
    }

    func cancelRecording() {
        guard state == .recording else { return }
        live?.cancel()
        recorder.cancel()
        lastText = ""
        lastActivity = Date()
        publish(.idle)
    }

    /// Whisper invents text ("Thank you.") on silence, so near-silent audio is never transcribed.
    private func audible(_ audio: [Float]) -> Bool { audio.count > 16_000 / 3 && Recorder.rms(audio) > 0.002 }

    /// Transcribes over and over while you talk and shares the words so far. Returns what is already settled.
    private func streamWords(_ prefs: Prefs) async -> LiveTranscript {
        var t = LiveTranscript()
        var heard = 0
        while !Task.isCancelled {
            let audio = recorder.snapshot(from: t.offset)
            if await local.isReady, let cut = LiveTranscript.cut(in: audio),
               let text = try? await local.transcribe(Array(audio[..<cut]), prompt: prefs.prompt) {
                if Task.isCancelled { break }
                t.settle(text, samples: cut)
                continue
            }
            let new = audio.suffix(max(0, t.offset + audio.count - heard))
            guard await preview.isReady, audible(Array(new)) else {
                try? await Task.sleep(for: .milliseconds(100))
                continue
            }
            heard = t.offset + audio.count
            guard let tail = try? await preview.transcribe(audio, prompt: prefs.prompt),
                  !Task.isCancelled else { continue }
            lastText = TextCleaner.clean(t.joined(tail), prefs)
            defaults.set(lastText, forKey: SharedKey.liveText)
            DarwinBus.post(.state)
        }
        return t
    }

    private func finishTranscription(_ audio: [Float], after t: LiveTranscript) async {
        guard audible(audio) else { notify("Didn't catch that"); return }
        do {
            let prefs = Prefs.load()
            var t = t, tail = Array(audio.dropFirst(t.offset))
            while let cut = LiveTranscript.cut(in: tail) {   // live settling may be behind, or never ran
                let piece = Array(tail[..<cut])
                t.settle(audible(piece) ? try await transcribe(piece, prompt: prefs.prompt) : "", samples: cut)
                tail.removeFirst(cut)
            }
            var text = t.joined(audible(tail) ? try await transcribe(tail, prompt: prefs.prompt) : "")
            if prefs.aiCleanup, !text.isEmpty, let key = Keychain.get("apiKey"), !key.isEmpty {
                // Cleanup is a nice-to-have: on failure keep the raw transcript.
                if let cleaned = try? await Cloud.cleanup(text, key: key), !cleaned.isEmpty { text = cleaned }
            }
            text = TextCleaner.clean(text, prefs)
            guard !text.isEmpty else { notify("Didn't catch that"); return }
            deliver(text)
        } catch {
            notify(error.localizedDescription)
        }
    }

    private func transcribe(_ audio: [Float], prompt: String) async throws -> String {
        if await local.isReady { return try await local.transcribe(audio, prompt: prompt) }
        // The accurate model is still on its way: use the quick one rather than make you wait.
        if case .downloading = model, await !preview.isReady {
            throw ThumblessError("Thumbless is still downloading its voice model")
        }
        try await preview.prepare(LocalWhisper.preview)
        return try await preview.transcribe(audio, prompt: prompt)
    }

    private func deliver(_ text: String) {
        defaults.set(text, forKey: SharedKey.resultText)
        defaults.set(UUID().uuidString, forKey: SharedKey.resultID)
        DarwinBus.post(.result)
        lastText = text
        history.insert(HistoryItem(text: text), at: 0)
        history = Array(history.prefix(50))
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: "history") }
        if UIApplication.shared.applicationState == .active {
            UIPasteboard.general.string = text
            copied = true
        }
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: "history")
    }

    // MARK: Model

    /// Downloads (first time) and loads both models, the quick one first so you can talk sooner.
    func prepareModel() {
        let previous = modelTask
        modelTask = Task {
            await previous?.value
            func show(_ share: ClosedRange<Double>) -> @Sendable (Double) -> Void {
                { p in Task { @MainActor in
                    SessionManager.shared.model = p >= 1 ? .loading
                        : .downloading(share.lowerBound + p * (share.upperBound - share.lowerBound))
                } }
            }
            do {
                try await preview.prepare(LocalWhisper.preview, progress: show(0...0.2))
                defaults.set(true, forKey: SharedKey.modelReady)
                try await local.prepare(LocalWhisper.accurate, progress: show(0.2...1))
                model = .ready
            } catch {
                model = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Shared state

    private func publish(_ s: SessionState) {
        state = s
        defaults.set(s.rawValue, forKey: SharedKey.state)
        defaults.set(Date().timeIntervalSince1970, forKey: SharedKey.heartbeat)
        DarwinBus.post(.state)
    }

    private func notify(_ message: String) {
        defaults.set(message, forKey: SharedKey.message)
        defaults.set(UUID().uuidString, forKey: SharedKey.messageID)
        DarwinBus.post(.state)
    }
}
