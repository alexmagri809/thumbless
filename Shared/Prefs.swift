import Foundation

struct Replacement: Codable, Hashable, Identifiable {
    var id = UUID()
    var spoken: String
    var written: String
}

/// User settings, shared between the app and the keyboard.
struct Prefs: Codable, Equatable {
    enum Commas: String, Codable { case auto, spoken }
    enum Periods: String, Codable { case auto, newLine, spoken }

    // Style. The defaults are the Casual style.
    var commas = Commas.auto
    var periods = Periods.auto
    var trailingPeriod = false
    var questionMarks = true
    var exclamations = true
    var lowercase = false
    var removeFillers = true

    var aiCleanup = false
    var dictionary: [String] = []
    var replacements: [Replacement] = []

    var sessionMinutes = 10
    var autoCapitalize = true
    var doubleSpacePeriod = true
    var suggestions = true
    var haptics = true

    /// Names and slang Whisper mishears most ("jit hub", "post-gust", "no cat"). Keep it short: Whisper has
    /// one budget for these hints and the text it writes. Check changes with Actions > Speech eval.
    static let vocabulary = """
        GitHub, TestFlight, Xcode, Swift, API, JSON, Postgres, Supabase, Next.js, Kubernetes, Slack, Claude, ChatGPT, \
        OBS, SRT, NDI, iPhone, gonna, finna, y'all, lowkey, no cap
        """

    /// Hints Whisper toward the right spellings. Your own words go last, because the end is what is kept.
    var prompt: String { ([Self.vocabulary] + dictionary.filter { !$0.isEmpty }).joined(separator: ", ") }

    static func load() -> Prefs {
        guard let data = AppGroup.defaults.data(forKey: SharedKey.prefs),
              let prefs = try? JSONDecoder().decode(Prefs.self, from: data) else { return Prefs() }
        return prefs
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { AppGroup.defaults.set(data, forKey: SharedKey.prefs) }
    }
}

// Missing keys fall back to defaults, so adding a setting later never wipes the user's others.
extension Prefs {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let saved = try? c.decodeIfPresent(T.self, forKey: key) { value = saved }
        }
        self.init()
        read(.commas, &commas)
        read(.periods, &periods)
        read(.trailingPeriod, &trailingPeriod)
        read(.questionMarks, &questionMarks)
        read(.exclamations, &exclamations)
        read(.lowercase, &lowercase)
        read(.removeFillers, &removeFillers)
        read(.aiCleanup, &aiCleanup)
        read(.dictionary, &dictionary)
        read(.replacements, &replacements)
        read(.sessionMinutes, &sessionMinutes)
        read(.autoCapitalize, &autoCapitalize)
        read(.doubleSpacePeriod, &doubleSpacePeriod)
        read(.suggestions, &suggestions)
        read(.haptics, &haptics)
    }
}

/// Ready-made looks. Changing any one setting makes the style a custom one.
enum Style: String, CaseIterable {
    case formal = "Formal", casual = "Casual", veryCasual = "Very casual"

    static let sample = "Um, hey, are you free for lunch? That place was great! I can do noon, or one if that's easier. Let me know."

    func apply(to prefs: Prefs) -> Prefs {
        var p = prefs
        p.commas = self == .veryCasual ? .spoken : .auto
        p.periods = .auto
        p.trailingPeriod = self == .formal
        p.questionMarks = true
        p.exclamations = true
        p.lowercase = self == .veryCasual
        return p
    }

    static func current(_ prefs: Prefs) -> Style? { allCases.first { $0.apply(to: prefs) == prefs } }
}
