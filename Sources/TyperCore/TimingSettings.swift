import Foundation

struct TimingSettings: Equatable {
    static let speeds = 25...1800
    private static let fineLimit = 180
    // Keep every original setting reachable on the same compact slider.
    static let speedSteps = Array(speeds.lowerBound...fineLimit)
        + Array(stride(from: fineLimit + 5, through: 900, by: 5))
        + Array(stride(from: 925, through: speeds.upperBound, by: 25))
    static let variations = 0...100
    static let wordPauses = 0...5000
    static let punctuationPauses = 0...5000
    static let commaReductions = 0...100
    static let standardShortMarks = ",;"
    static let standardMarks = ".,!;?"
    static let variationSteps = Array(variations)
    // Keep the original fine adjustments and leave room for longer pauses.
    static let wordPauseSteps = Array(stride(from: 0, through: 600, by: 5))
        + Array(stride(from: 625, through: 1000, by: 25))
        + Array(stride(from: 1050, through: wordPauses.upperBound, by: 50))
    static let punctuationSteps = Array(stride(from: 0, through: 1000, by: 10))
        + Array(stride(from: 1050, through: punctuationPauses.upperBound, by: 50))
    static let defaults = TimingSettings()

    let speed: Int
    let variationPercent: Int
    let wordPauseMS: Int
    let punctuationPauseMS: Int
    let punctuationMarks: String
    let shortMarks: String
    let commaReductionPercent: Int
    var commaPauseMS: Double {
        Double(punctuationPauseMS * (100 - commaReductionPercent)) / 100
    }

    init(speed: Int = 255, variationPercent: Int = 7, wordPauseMS: Int = 0,
         punctuationPauseMS: Int = 600, punctuationMarks: String = Self.standardMarks,
         commaReductionPercent: Int = 23, shortMarks: String = Self.standardShortMarks) {
        self.speed = Self.speeds.clamp(speed)
        self.variationPercent = Self.variations.clamp(variationPercent)
        self.wordPauseMS = Self.wordPauses.clamp(wordPauseMS)
        self.punctuationPauseMS = Self.punctuationPauses.clamp(punctuationPauseMS)
        self.commaReductionPercent = Self.commaReductions.clamp(commaReductionPercent)
        self.punctuationMarks = Self.normalizedMarks(punctuationMarks)
        self.shortMarks = Self.normalizedMarks(shortMarks)
    }

    private static func normalizedMarks(_ punctuationMarks: String) -> String {
        var marks = ""
        for mark in punctuationMarks where mark.isPunctuation || mark.isSymbol {
            if !marks.contains(mark) { marks.append(mark) }
            if marks.count == 32 { break }
        }
        return marks
    }

    func changing(speed: Int? = nil, variationPercent: Int? = nil, wordPauseMS: Int? = nil,
                  punctuationPauseMS: Int? = nil, punctuationMarks: String? = nil,
                  commaReductionPercent: Int? = nil, shortMarks: String? = nil) -> Self {
        Self(speed: speed ?? self.speed, variationPercent: variationPercent ?? self.variationPercent,
             wordPauseMS: wordPauseMS ?? self.wordPauseMS,
             punctuationPauseMS: punctuationPauseMS ?? self.punctuationPauseMS,
             punctuationMarks: punctuationMarks ?? self.punctuationMarks,
             commaReductionPercent: commaReductionPercent ?? self.commaReductionPercent,
             shortMarks: shortMarks ?? self.shortMarks)
    }

    init(store: UserDefaults) {
        // Preserve full-width variants if an earlier user had enabled them.
        let active = store.object(forKey: "punctuationMarks") as? String ?? Self.standardMarks
        let legacyShort = Self.standardShortMarks + "，；".filter { active.contains($0) }
        // Keep the original "wpm" preference so upgrades retain the same pace.
        // Zero is a valid choice for variation and pauses. Only missing or
        // unreadable preferences should fall back to the original settings.
        self.init(
            speed: store.object(forKey: "wpm") as? Int ?? Self.defaults.speed,
            variationPercent: store.object(forKey: "variationPercent") as? Int ?? Self.defaults.variationPercent,
            wordPauseMS: store.object(forKey: "wordPauseMS") as? Int ?? Self.defaults.wordPauseMS,
            punctuationPauseMS: store.object(forKey: "punctuationPauseMS") as? Int ?? Self.defaults.punctuationPauseMS,
            punctuationMarks: active,
            commaReductionPercent: store.object(forKey: "commaReductionPercent") as? Int ?? Self.defaults.commaReductionPercent,
            shortMarks: store.object(forKey: "shortMarks") as? String ?? legacyShort
        )
    }

    func save(to store: UserDefaults) {
        store.set(speed, forKey: "wpm")
        store.set(variationPercent, forKey: "variationPercent")
        store.set(wordPauseMS, forKey: "wordPauseMS")
        store.set(punctuationPauseMS, forKey: "punctuationPauseMS")
        store.set(punctuationMarks, forKey: "punctuationMarks")
        store.set(shortMarks, forKey: "shortMarks")
        store.set(commaReductionPercent, forKey: "commaReductionPercent")
    }

    /// Shared by local rehearsal and verified typing. Only the wait changes,
    /// never the text groups, browser delivery or Presenter boundaries.
    func delay(in steps: [TypingPlan.Step], before position: Int,
               sample: Double = .random(in: -1...1), elapsed: TimeInterval = 0) -> TimeInterval {
        let previous = position > 0 ? steps[position - 1].text : ""
        let next = position < steps.count ? steps[position].text : nil
        let base = delay(after: previous, next: next, sample: sample, elapsed: elapsed)
        guard punctuationPauseMS > 0, !punctuationMarks.isEmpty, position > 0, let next else { return base }
        let sentence = steps[position - 1].pauseAfter
        guard sentence || next.first?.isWhitespace == true else { return base }

        // Walk back over a trailing cluster, including closing quotes, even
        // when the target accepts only one character per step. Pause once.
        var shortPause = false
        let full = Double(punctuationPauseMS) / 1000
        cluster: for step in steps[..<position].reversed() {
            for mark in step.text.reversed() {
                guard mark.isPunctuation || mark.isSymbol else { break cluster }
                guard punctuationMarks.contains(mark), sentence || !".?!".contains(mark) else { continue }
                if !shortMarks.contains(mark) { return base + full }
                shortPause = true
            }
        }
        return base + (shortPause ? commaPauseMS / 1000 : 0)
    }

    func delay(after text: String, next: String?, sample: Double = .random(in: -1...1),
               elapsed: TimeInterval = 0) -> TimeInterval {
        let interval = 12.0 / Double(speed)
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
        // Scale only the idle gap after verification at higher speeds. The
        // browser still gets its full readback interval and retry budget.
        let minimumGap = max(0.002, 0.010 * min(1, Double(Self.fineLimit) / Double(speed)))
        let remaining = max(minimumGap, interval * (text.isEmpty ? 1 : weight) * variation - max(0, elapsed))
        return remaining + (endsWord ? Double(wordPauseMS) / 1000 : 0)
    }
}

private extension ClosedRange where Bound == Int {
    func clamp(_ value: Int) -> Int {
        Swift.min(upperBound, Swift.max(lowerBound, value))
    }
}
