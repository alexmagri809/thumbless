import Foundation

/// Storage both the app and the keyboard can read. The keyboard needs Full Access to use it.
enum AppGroup {
    /// Sideloading tools rename the group when they re-sign, so prefer the one we were really signed with.
    static let id = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap(signedGroup) ?? "group.com.alexmagri.utter"
    static let defaults = UserDefaults(suiteName: id) ?? .standard

    /// Finds our group in a provisioning profile: a plist wrapped in a binary signature.
    static func signedGroup(in profile: Data) -> String? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: profile.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return nil }
        return groups.first { $0.contains("utter") } ?? groups.first
    }
}

enum SessionState: String {
    case off, idle, recording, transcribing
}

enum SharedKey {
    static let state = "session.state"
    static let heartbeat = "session.heartbeat"
    static let level = "session.level"
    static let liveText = "live.text"             // words so far, while recording
    static let modelReady = "model.ready"         // false while the voice model loads
    static let resultText = "result.text"
    static let resultID = "result.id"
    static let message = "session.message"
    static let messageID = "session.messageID"
    static let prefs = "prefs.v1"
    static let fullAccess = "keyboard.fullAccess" // the keyboard can only write this once it has Full Access
}

/// The app's session as the keyboard sees it.
enum SessionStatus {
    /// What the app said last. Its heartbeat can be late while it transcribes.
    static var last: SessionState { SessionState(rawValue: AppGroup.defaults.string(forKey: SharedKey.state) ?? "") ?? .off }

    /// A stale heartbeat means the app is gone.
    static var current: SessionState {
        Date().timeIntervalSince1970 - AppGroup.defaults.double(forKey: SharedKey.heartbeat) < 6 ? last : .off
    }
}

enum Signal: String {
    case start = "com.alexmagri.utter.start"      // keyboard -> app
    case stop = "com.alexmagri.utter.stop"        // keyboard -> app
    case cancel = "com.alexmagri.utter.cancel"    // keyboard -> app
    case state = "com.alexmagri.utter.state"      // app -> keyboard: state, level, live words or message changed
    case result = "com.alexmagri.utter.result"    // app -> keyboard: text ready
}

/// Cross-process pings. Darwin notifications carry no payload, so data goes through AppGroup.defaults.
enum DarwinBus {
    private static var handlers: [String: () -> Void] = [:]
    private static let lock = NSLock()
    private static let token = NSObject()

    static func post(_ signal: Signal) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(signal.rawValue as CFString), nil, nil, true)
    }

    /// One handler per signal per process; a later call replaces the earlier handler.
    static func observe(_ signal: Signal, _ handler: @escaping () -> Void) {
        let isNew = lock.withLock { () -> Bool in
            let new = handlers[signal.rawValue] == nil
            handlers[signal.rawValue] = handler
            return new
        }
        guard isNew else { return }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(token).toOpaque(),
            { _, _, name, _, _ in
                guard let raw = name?.rawValue else { return }
                let key = raw as String
                DispatchQueue.main.async { DarwinBus.fire(key) }
            },
            signal.rawValue as CFString, nil, .deliverImmediately)
    }

    private static func fire(_ key: String) {
        let handler = lock.withLock { handlers[key] }
        handler?()
    }
}
