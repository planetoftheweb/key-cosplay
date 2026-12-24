import Foundation

struct TimingSettings: Equatable {
    static let speeds = 25...180
    static let variations = 0...60
    static let wordPauses = 0...600
    static let defaults = TimingSettings()

    let wpm: Int
    let variationPercent: Int
    let wordPauseMS: Int

    init(wpm: Int = 75, variationPercent: Int = 24, wordPauseMS: Int = 0) {
        self.wpm = Self.speeds.clamp(wpm)
        self.variationPercent = Self.variations.clamp(variationPercent)
        self.wordPauseMS = Self.wordPauses.clamp(wordPauseMS)
    }

    init(store: UserDefaults) {
        // Zero is a valid choice for variation and pauses. Only missing or
        // unreadable preferences should fall back to the original settings.
        self.init(
            wpm: store.object(forKey: "wpm") as? Int ?? Self.defaults.wpm,
            variationPercent: store.object(forKey: "variationPercent") as? Int ?? Self.defaults.variationPercent,
            wordPauseMS: store.object(forKey: "wordPauseMS") as? Int ?? Self.defaults.wordPauseMS
        )
    }

    func save(to store: UserDefaults) {
        store.set(wpm, forKey: "wpm")
        store.set(variationPercent, forKey: "variationPercent")
        store.set(wordPauseMS, forKey: "wordPauseMS")
    }

    func delay(after text: String, next: String?, sample: Double = .random(in: -1...1),
               elapsed: TimeInterval = 0) -> TimeInterval {
        let interval = 60.0 / (5.0 * Double(wpm))
        let variation = 1 + min(1, max(-1, sample)) * Double(variationPercent) / 100
        var weight = 0.0
        for character in text {
            switch character {
            case "\n", "\u{2028}", "\u{2029}": weight += 2.1
            case ".", "!", "?", "。", "！", "？": weight += 1.8
            case ",", ":", ";", "，": weight += 1.35
            case " ": weight += 0.85
            default: weight += 1
            }
        }
        // A word is any non-whitespace run, including code and punctuation.
        // Add the fixed pause once before the gap. Blank lines and indentation
        // still get their usual per-character timing without repeated pauses.
        let endsWord = text.last?.isWhitespace == false && next?.first?.isWhitespace == true
        // Time spent checking this group counts toward its interval. Never
        // carry lateness into the next step or consume an explicit word pause.
        let remaining = max(0.010, interval * (text.isEmpty ? 1 : weight) * variation - max(0, elapsed))
        return remaining + (endsWord ? Double(wordPauseMS) / 1000 : 0)
    }
}

private extension ClosedRange where Bound == Int {
    func clamp(_ value: Int) -> Int {
        Swift.min(upperBound, Swift.max(lowerBound, value))
    }
}
