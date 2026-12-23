import Foundation

/// Text of a dictation in progress. Whisper writes a limited amount at a time, so on long dictations the
/// older part is settled at a quiet moment and only the rest is transcribed again on each live pass.
struct LiveTranscript {
    private(set) var settled = ""
    private(set) var offset = 0   // samples already covered by `settled`

    static let rate = 16_000
    static let maxWindow = 18 * rate

    /// Where to split the unsettled audio: its quietest moment after 9 seconds, so no word is cut in half.
    static func cut(in audio: [Float]) -> Int? {
        guard audio.count > maxWindow else { return nil }
        let frame = rate * 3 / 10
        let starts = stride(from: rate * 9, to: min(audio.count, maxWindow) - rate - frame, by: rate / 10)
        return starts.min { energy(audio, $0, frame) < energy(audio, $1, frame) }.map { $0 + frame / 2 }
    }

    private static func energy(_ audio: [Float], _ start: Int, _ count: Int) -> Float {
        audio[start..<(start + count)].reduce(0) { $0 + $1 * $1 }
    }

    mutating func settle(_ text: String, samples: Int) {
        settled = joined(text)
        offset += samples
    }

    func joined(_ tail: String) -> String {
        [settled, tail.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: " ")
    }
}
