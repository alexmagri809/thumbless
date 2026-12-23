import Foundation

enum TextCleaner {
    private static let fillers = #"(?i)(?<![\w'])(?:u+m+|u+h+|e+r+m+|a+h+|h+m+)(?![\w'])[,.…]?\s*"#

    /// Punctuation said out loud. "a comma" or "the trial period" is talk about the word, not a command.
    private static let spoken: [(say: String, mark: String)] = [
        (#"new paragraph"#, "\n\n"),
        (#"new ?line(?!\s+of\b)"#, "\n"),
        (#"question mark"#, "?"),
        (#"exclamation (?:point|mark)"#, "!"),
        (#"comma(?![\s-]+(?:separated|delimited|splice))"#, ","),
        (#"(?:(?<=[,.]\s)(?:period|full stop)|(?:period|full stop)(?=[,.?!]|\s*$))"#, "."),
    ]
    private static let notCommand = "(?<!\\b(?:a|an|the|this|that|each|every|same|any|one|my|our|your|their|another|"
        + "time|trial|grace|notice|long|short|first|second|third|last|next|free|pay|class|lunch|of)\\s)"

    /// Local post-processing applied to every transcript: fillers, punctuation style, replacements, case.
    static func clean(_ raw: String, _ p: Prefs) -> String {
        var t = raw
        func swap(_ pattern: String, _ with: String) {
            t = t.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        func trim() { t = t.trimmingCharacters(in: .whitespaces) }

        swap(#"\s+"#, " ")
        trim()
        if p.removeFillers {
            swap(fillers, "")
            swap(#"\s+([,.!?])"#, "$1")
            swap(#"\s{2,}"#, " ")
            trim()
        }

        // Spoken marks wait as private characters while the automatic ones are styled.
        let held = spoken.indices.map { String(UnicodeScalar(0xE000 + UInt32($0))!) }
        for (i, s) in spoken.enumerated() {
            swap(#"(?i)[\s,.?!]*"# + notCommand + #"\b"# + s.say + #"(?![\w'])[,.?!]*"#, held[i])
        }
        if p.commas == .spoken { swap(#"(?<!\d),|,(?!\d)"#, "") }   // keeps 1,000
        if !p.questionMarks { swap(#"\?+"#, ".") }
        if !p.exclamations { swap("!+", ".") }
        let sentenceEnd = #"(?<!\b(?:Mr|Mrs|Ms|Dr|St|vs|etc|e\.g|i\.e|a\.m|p\.m))\.+(?=\s+["“(]?[\p{Lu}\d])"#
        switch p.periods {
        case .auto: break
        case .spoken: swap(sentenceEnd, "")
        case .newLine:
            swap(sentenceEnd + #"\s+"#, "\n")
            swap(#"(?<=[?!])\s+"#, "\n")
        }
        if !p.trailingPeriod || p.periods != .auto { swap(#"\.+$"#, "") }   // keeps ? and !

        for (i, s) in spoken.enumerated() {
            if s.mark != ",", let next = try? NSRegularExpression(pattern: held[i] + #"\s*\p{Ll}"#) {
                for m in next.matches(in: t, range: NSRange(t.startIndex..., in: t)) {   // a new sentence
                    if let r = Range(m.range, in: t) { t.replaceSubrange(r, with: t[r].uppercased()) }
                }
            }
            t = t.replacingOccurrences(of: held[i], with: s.mark)
        }
        swap(#" *\n *"#, "\n")

        for r in p.replacements where !r.spoken.trimmingCharacters(in: .whitespaces).isEmpty {
            swap(#"(?i)(?<!\w)"# + NSRegularExpression.escapedPattern(for: r.spoken) + #"(?!\w)"#,
                 NSRegularExpression.escapedTemplate(for: r.written))
        }

        if p.lowercase {
            t = t.lowercased()
        } else if let first = t.first, first.isLowercase, !t.prefix(while: { !$0.isWhitespace }).contains(where: \.isUppercase) {
            t = first.uppercased() + t.dropFirst()   // but iPhone stays iPhone
        }
        return t
    }

    /// The text to insert after `before` so dictation joins what is already typed.
    static func joining(_ text: String, after before: String?) -> String {
        guard let last = before?.last, let first = text.first else { return text }
        if last.isWhitespace || "([{\"'“‘/-@#".contains(last) || first.isNewline || ".,!?;:)".contains(first) { return text }
        return " " + text
    }
}
