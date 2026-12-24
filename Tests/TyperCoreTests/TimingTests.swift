import Foundation

struct TimingTests {
    func defaultsAndBounds() {
        expect(TimingSettings.defaults == TimingSettings(wpm: 75, variationPercent: 24, wordPauseMS: 0))
        expect(TimingSettings(wpm: 0, variationPercent: -1, wordPauseMS: -1)
               == TimingSettings(wpm: 25, variationPercent: 0, wordPauseMS: 0))
        expect(TimingSettings(wpm: 200, variationPercent: 100, wordPauseMS: 1000)
               == TimingSettings(wpm: 180, variationPercent: 60, wordPauseMS: 600))
    }

    func preferences() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        expect(TimingSettings(store: store) == .defaults)
        store.values["wpm"] = 90
        expect(TimingSettings(store: store) == TimingSettings(wpm: 90))
        expect(store.values.count == 1)
        let saved = TimingSettings(wpm: 120, variationPercent: 0, wordPauseMS: 250)
        saved.save(to: store)
        expect(TimingSettings(store: store) == saved)
        store.values = ["wpm": 1, "variationPercent": "invalid", "wordPauseMS": 700]
        expect(TimingSettings(store: store) == TimingSettings(wpm: 25, wordPauseMS: 600))
        expect(store.values["wpm"] as? Int == 1)
    }

    func cadence() {
        let defaults = TimingSettings.defaults
        expect(defaults.delay(after: "x", next: nil, sample: 0) == 0.16)
        expect(defaults.delay(after: "x", next: nil, sample: -1) == 0.16 * 0.76)
        expect(defaults.delay(after: "x", next: nil, sample: 1) == 0.16 * 1.24)
        let steady = TimingSettings(wpm: 120, variationPercent: 0)
        expect(steady.delay(after: "x", next: nil, sample: -1) == 0.1)
        expect(steady.delay(after: "x", next: nil, sample: 1) == 0.1)
        expect(steady.delay(after: " ", next: nil) == 0.1 * 0.85)
        expect(steady.delay(after: "，", next: nil) == 0.1 * 1.35)
        expect(steady.delay(after: "!", next: nil) == 0.1 * 1.8)
        expect(steady.delay(after: "\n", next: nil) == 0.1 * 2.1)
    }

    func wordPauses() {
        let settings = TimingSettings(wordPauseMS: 250)
        func extra(_ text: String, _ next: String?) -> TimeInterval {
            settings.delay(after: text, next: next, sample: 1)
                - TimingSettings.defaults.delay(after: text, next: next, sample: 1)
        }
        for gap in [" ", "\t", "\n", "\u{00a0}", "\u{2029}"] {
            expect(abs(extra("👩🏽‍💻", gap) - 0.25) < 1e-10)
            expect(extra(gap, " ") == 0)
            expect(extra(gap, "a") == 0)
        }
        expect(extra("", " ") == 0)
        expect(extra(".", nil) == 0)
        let steps = TypingPlan("a.b()  {\r\n\r\n\t  x!\n}").steps
        let pauses = zip(steps, steps.dropFirst()).compactMap { current, next in
            extra(current.text, next.text) > 0 ? String(current.text.suffix(1)) : nil
        }
        expect(pauses == [")", "{", "!"])
    }

    func variationAverage() {
        let settings = TimingSettings(wpm: 142, variationPercent: 24, wordPauseMS: 0)
        let base = 12.0 / 142
        for (text, weight) in [("Ch", 2.0), ("a!", 2.8), ("a", 1.0), (" ", 0.85), (",", 1.35), (".", 1.8), ("\n", 2.1)] {
            let sum = (-500...500).reduce(0.0) { total, i in
                total + settings.delay(after: text, next: " ", sample: Double(i) / 500)
            }
            expect(abs(sum / 1001 - base * weight) < 1e-10)
        }
    }
}

private final class MemoryDefaults: UserDefaults {
    var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}
