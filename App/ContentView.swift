import AVFAudio
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.scenePhase) private var phase
    @State private var prefs = Prefs.load()
    @State private var setup = Setup()
    @State private var tab = Tab.talk
    @State private var tryText = ""
    @FocusState private var trying: Bool
    private let everySecond = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private enum Tab { case talk, style, words }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { talk }.tabItem { Label("Talk", systemImage: "waveform") }.tag(Tab.talk)
            NavigationStack { StyleView(prefs: $prefs) }.tabItem { Label("Style", systemImage: "textformat") }.tag(Tab.style)
            NavigationStack { WordsView(prefs: $prefs) }.tabItem { Label("Words", systemImage: "character.book.closed") }.tag(Tab.words)
        }
        .onChange(of: prefs) { _, new in new.save() }
        .onChange(of: phase) { _, new in
            if new == .active, session.state != .recording { session.showSwipeBack = false }
        }
        .onReceive(everySecond) { _ in if !setup.isDone { setup = Setup() } }
        .onOpenURL { url in
            // The keyboard opens thumbless://start when the mic isn't ready yet.
            guard url.host == "start" else { return }
            session.showSwipeBack = !trying
            session.startRecording()
        }
        .fullScreenCover(isPresented: $session.showSwipeBack) { SwipeBackView().environmentObject(session) }
    }

    private var talk: some View {
        Form {
            if !setup.isDone { setupSection } else if session.model != .ready { Section { modelStep } }
            Section { TalkView().listRowBackground(Color.clear) }
            Section {
                Button { tab = .style } label: {
                    LabeledContent("Style") {
                        HStack(spacing: 8) {
                            Text(Style.current(prefs)?.rawValue ?? "Your own mix")
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .tint(.primary)
                Toggle("Keep the mic ready", isOn: Binding(
                    get: { session.state != .off },
                    set: { $0 ? session.startSessionFromApp() : session.endSession(message: nil) }))
            } footer: {
                Text("With the mic ready, the keyboard's mic works without opening Thumbless first. It turns off after \(prefs.sessionMinutes) minutes without use.")
            }
            trySection
            historySection
        }
        .readableWidth()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Thumbless")
        .toolbar {
            NavigationLink { SettingsView(prefs: $prefs) } label: { Label("Settings", systemImage: "gearshape") }
        }
    }

    // MARK: Setup

    /// What is still missing before the keyboard can dictate. Read again whenever the app comes back.
    private struct Setup {
        var keyboard = (UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? [])
            .contains((Bundle.main.bundleIdentifier ?? "") + ".keyboard")
        var fullAccess = AppGroup.defaults.bool(forKey: SharedKey.fullAccess)
        var mic = AVAudioApplication.shared.recordPermission == .granted
        var isDone: Bool { keyboard && fullAccess && mic }
    }

    private var setupSection: some View {
        Section("Finish setting up") {
            modelStep
            step("Microphone", done: setup.mic, detail: "So Thumbless can hear you.", button: "Allow") {
                if AVAudioApplication.shared.recordPermission == .denied { openSettings() } else {
                    AVAudioApplication.requestRecordPermission { _ in Task { @MainActor in setup = Setup() } }
                }
            }
            step("Thumbless keyboard", done: setup.keyboard, detail: "In Settings, tap Keyboards and turn on Thumbless.",
                 button: "Open", action: openSettings)
            step("Full Access", done: setup.fullAccess,
                 detail: "On the same screen, turn on Allow Full Access. This ticks once you've opened the Thumbless keyboard below.",
                 button: "Open", action: openSettings)
        }
    }

    @ViewBuilder private var modelStep: some View {
        switch session.model {
        case .missing:
            step("Voice model", done: false, detail: "One download, up to 800\u{A0}MB. After that Thumbless works offline.",
                 button: "Download") { session.prepareModel() }
        case .downloading(let p):
            VStack(alignment: .leading, spacing: 8) {
                Text("Downloading the voice model, \(Int(p * 100))%")
                ProgressView(value: p)
                Text("Keep Thumbless open until this finishes.").font(.footnote).foregroundStyle(.secondary)
            }
        case .loading:
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading) {
                    Text("Getting the voice model ready")
                    Text("The first time takes a few minutes.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .ready:
            step("Voice model", done: true, detail: "", button: "") {}
        case .failed(let why):
            step("Voice model", done: false, detail: why, button: "Try again") { session.prepareModel() }
        }
    }

    private func step(_ title: String, done: Bool, detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : .secondary)
                .accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !done { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            if !done { Button(button, action: action).buttonStyle(.bordered) }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private var trySection: some View {
        Section("Try the keyboard") {
            TextField("Tap here, hold the globe key and pick Thumbless", text: $tryText, axis: .vertical)
                .lineLimit(2...8)
                .focused($trying)
                .accessibilityIdentifier("try")
        }
    }

    @ViewBuilder private var historySection: some View {
        if !session.history.isEmpty {
            Section {
                ForEach(session.history) { item in
                    Button {
                        UIPasteboard.general.string = item.text
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text).foregroundStyle(.primary)
                            Text(item.date, style: .relative).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tint(.primary)
                }
                Button("Clear history", role: .destructive) { session.clearHistory() }
            } header: {
                Text("Recent")
            } footer: {
                Text("Tap one to copy it.")
            }
        }
    }
}

/// The words so far, and one button to start and stop.
struct TalkView: View {
    @EnvironmentObject private var session: SessionManager

    var body: some View {
        VStack(spacing: 16) {
            if !session.lastText.isEmpty {
                Text(session.lastText)
                    .font(.title2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            Button {
                session.state == .recording ? session.stopRecording() : session.startRecording()
            } label: {
                Group {
                    if session.state == .transcribing { ProgressView().controlSize(.large).tint(.white) } else {
                        VoiceBars(listening: session.state == .recording)
                    }
                }
                .frame(width: 120, height: 120)
                .background(session.state == .recording ? Color.red : .accentColor, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(session.state == .transcribing)
            .accessibilityLabel(session.state == .recording ? "Stop" : "Talk")
            Text(caption).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var caption: String {
        switch session.state {
        case .recording: return "Listening. Tap to finish."
        case .transcribing: return "Finishing up"
        case .off, .idle: return session.copied ? "Copied. Tap to talk again." : "Tap to talk"
        }
    }
}

/// The app icon's five bars. They follow your voice while listening.
private struct VoiceBars: View {
    let listening: Bool
    private static let heights: [CGFloat] = [0.41, 0.73, 1, 0.73, 0.41]

    var body: some View {
        TimelineView(.periodic(from: .now, by: listening ? 0.08 : 3600)) { time in
            let level = listening ? CGFloat(AppGroup.defaults.float(forKey: SharedKey.level)).squareRoot() * 3.2 : 1
            HStack(spacing: 6) {
                ForEach(Self.heights.indices, id: \.self) { i in
                    Capsule().fill(.white).frame(width: 7, height: 8 + 46 * Self.heights[i] * min(1, level))
                }
            }
            .animation(.linear(duration: 0.08), value: time.date)
        }
        .frame(height: 54)
    }
}

/// Shown when the keyboard had to open the app to turn the mic on.
struct SwipeBackView: View {
    @EnvironmentObject private var session: SessionManager

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Go back and keep talking").font(.title2.bold())
            Text("Thumbless is listening. Tap the back arrow at the top left, or swipe right along the bottom edge. Your words appear where you were typing.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            ScrollView { TalkView() }
            Button("Close") {
                session.cancelRecording()
                session.showSwipeBack = false
            }
        }
        .padding(32)
        .frame(maxWidth: 560)
    }
}
