import AppKit
import Carbon.HIToolbox
import SwiftUI

struct TimingTests {
    func defaultsAndBounds() {
        expect(TimingSettings.defaults == TimingSettings(speed: 255, variationPercent: 7, wordPauseMS: 0, punctuationPauseMS: 600, commaReductionPercent: 23))
        expect(TimingSettings(speed: 0, variationPercent: -1, wordPauseMS: -1)
               == TimingSettings(speed: 25, variationPercent: 0, wordPauseMS: 0))
        expect(TimingSettings(speed: 1801, variationPercent: 101, wordPauseMS: 5001)
               == TimingSettings(speed: 1800, variationPercent: 100, wordPauseMS: 5000))
    }

    func approvedDefaults() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        model.beginRehearsal()
        expect(model.timing == TimingSettings(speed: 255, variationPercent: 7, wordPauseMS: 0,
                                             punctuationPauseMS: 600, punctuationMarks: ".,!;?",
                                             commaReductionPercent: 23, shortMarks: ",;"))
        expect(model.timing.commaPauseMS == 462 && !model.presenter && model.pinned.presenter == false)
        expect(store.values.isEmpty)
        model.presenter = true
        model.resetTiming()
        expect(model.presenter && !SettingsModel(store: store).presenter)
        model.pinned.presenter = nil
        expect(SettingsModel(store: store).presenter)
    }

    func preferences() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        expect(TimingSettings(store: store) == .defaults)
        store.values["wpm"] = 90
        expect(TimingSettings(store: store) == TimingSettings(speed: 90))
        expect(store.values.count == 1)
        let prior = TimingSettings(speed: 75, variationPercent: 24, wordPauseMS: 0)
        prior.save(to: store)
        expect(TimingSettings(store: store) == prior)
        let saved = TimingSettings(speed: 900, variationPercent: 0, wordPauseMS: 250)
        saved.save(to: store)
        expect(TimingSettings(store: store) == saved)
        store.values = ["wpm": 1, "variationPercent": "invalid", "wordPauseMS": 700]
        expect(TimingSettings(store: store) == TimingSettings(speed: 25, wordPauseMS: 700))
        expect(store.values["wpm"] as? Int == 1)
    }

    func shortcutPreferences() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        expect(model.shortcuts == ShortcutSet() && model.timing == .defaults && !model.presenter)
        let choice = Shortcut(code: UInt32(kVK_ANSI_V), flags: [.control, .option, .command])!
        model.registerShortcut = { _, _ in "In use" }
        model.record(.start)
        model.capture(choice)
        expect(model.shortcutError == "In use" && model.shortcuts == ShortcutSet() && store.values.isEmpty)
        expect(model.recording == .start)
        model.capture(nil)
        expect(model.shortcutError?.contains("Unsupported") == true && model.recording == .start)
        model.capture(model.shortcuts[.next])
        expect(model.shortcutError?.contains("already controls") == true && model.recording == .start)
        expect(model.shortcuts == ShortcutSet() && store.values.isEmpty)
        model.record(nil)
        var registered = [ShortcutSlot]()
        model.registerShortcut = { slot, _ in registered.append(slot); return nil }
        model.capture(choice)
        expect(model.shortcutError == nil && registered.isEmpty && store.values.isEmpty)
        for (index, slot) in ShortcutSlot.allCases.enumerated() {
            let key = Shortcut(code: UInt32(kVK_ANSI_1 + index), flags: [.option, .shift])!
            model.record(slot)
            model.capture(key)
            expect(model.shortcutError == nil && model.recording == nil)
            expect(model.shortcuts[slot] == key && registered.last == slot)
            model.capture(key) // A repeated press cannot commit a second time.
            expect(SettingsModel(store: store).shortcuts[slot] == key)
        }
        expect(registered == ShortcutSlot.allCases)
        let saved = model.shortcuts
        model.record(.rewind)
        model.capture(saved[.cancel])
        expect(model.recording == .rewind && model.shortcutError != nil)
        expect(model.shortcuts == saved && ShortcutSet.load(store) == saved)
        model.capture(saved[.rewind])
        expect(model.recording == nil && model.shortcutError == nil)
        model.runActive = true
        model.record(.start)
        model.restore(.start)
        expect(model.recording == nil && ShortcutSet.load(store) == saved)
        model.runActive = false
        for slot in ShortcutSlot.allCases { model.restore(slot) }
        expect(ShortcutSet.load(store) == ShortcutSet())
        store.values = ["typeShortcut": ["controlOptionCommand", "V"]]
        expect(ShortcutSet.load(store)[.start] == choice)
        store.values["typeShortcut"] = ["controlOptionCommand", "P"]
        expect(ShortcutSet.load(store) == ShortcutSet())
    }

    func savedPrimaryAndDraft() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let old: [String: [UInt32]] = [
            "start": [17, 2304], "pause": [35, 6400], "next": [45, 6400],
            "nextArrow": [124, 2304], "rewind": [123, 2304], "cancel": [47, 2304]
        ]
        store.values = ["shortcuts": old, "variationPercent": 15, "wordPauseMS": 35]
        let model = SettingsModel(store: store)
        expect(model.shortcuts[.next].label == "⌃⌥⌘N")
        expect(model.shortcuts[.rewind].label == "⌥⌘←")
        for slot in ShortcutSlot.allCases where slot != .next && slot != .rewind {
            expect(model.shortcuts[slot] == slot.standard)
        }
        expect(model.timing == TimingSettings(speed: 255, variationPercent: 15, wordPauseMS: 35))
        model.rehearsalDraft = "Private rehearsal"
        expect(store.values.count == 3 && store.values["shortcuts"] as? [String: [UInt32]] == old)
        expect(SettingsModel(store: store).rehearsalDraft.isEmpty)
        model.shortcuts.save(store)
        expect((store.values["shortcuts"] as? [String: [UInt32]])?.count == 5)
        expect(ShortcutSet.load(store) == model.shortcuts)
    }

    func savedArrowsAndRestore() throws {
        // Exercise the NSNumber arrays read from a real binary preferences file.
        let old = ["start": [17, 2304], "pause": [35, 6400], "next": [124, 2304],
                   "nextArrow": [124, 6400], "rewind": [123, 2304], "cancel": [47, 2304]]
        let data = try PropertyListSerialization.data(fromPropertyList: old, format: .binary, options: 0)
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values["shortcuts"] = try PropertyListSerialization.propertyList(from: data, format: nil)
        let model = SettingsModel(store: store)
        expect(model.shortcuts[.next].label == "⌥⌘→" && model.shortcuts[.rewind].label == "⌥⌘←")
        expect(model.nextKey == "⌥⌘→" && SettingsModel().nextKey == "⌥⇧⌘→")
        expect(store.values["shortcuts"] as? [String: [Int]] == old)
        model.registerShortcut = { _, _ in nil }
        model.restore(.next)
        let partial = ShortcutSet.load(store)
        expect(partial[.next].label == "⌥⇧⌘→" && partial[.rewind].label == "⌥⌘←")
        model.restore(.rewind)
        expect(ShortcutSet.load(store) == ShortcutSet())
    }

    func savedTimingAndReset() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let fresh = TimingSettings(speed: 255, variationPercent: 7, wordPauseMS: 0, punctuationPauseMS: 600, commaReductionPercent: 23)
        expect(SettingsModel(store: store).timing == fresh && store.values.isEmpty)
        store.values = ["wpm": 180, "variationPercent": 7, "wordPauseMS": 0,
                        "presenter": true, "typeShortcut": ["controlCommand", "B"]]
        let model = SettingsModel(store: store)
        expect(model.timing == TimingSettings(speed: 180, variationPercent: 7, wordPauseMS: 0))
        expect(model.presenter && model.shortcuts[.start].label == "⌃⌘B")
        model.resetTiming()
        let restored = SettingsModel(store: store)
        expect(restored.timing == fresh && restored.presenter && restored.shortcuts == model.shortcuts)
    }

    @MainActor func oneClickPins() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        model.beginRehearsal()
        var speed: DefaultPin<Int> {
            DefaultPin(title: "Speed", current: model.timing.speed,
                       pinned: Binding(get: { model.pinned.speed }, set: { model.pinned.speed = $0 }),
                       format: { String($0) }, factory: TimingSettings.defaults.speed)
        }
        var variation: DefaultPin<Int> {
            DefaultPin(title: "Timing variation", current: model.timing.variationPercent,
                       pinned: Binding(get: { model.pinned.variation }, set: { model.pinned.variation = $0 }),
                       format: { "±\($0)%" }, factory: TimingSettings.defaults.variationPercent)
        }
        var pause: DefaultPin<Int> {
            DefaultPin(title: "Word pause", current: model.timing.wordPauseMS,
                       pinned: Binding(get: { model.pinned.wordPause }, set: { model.pinned.wordPause = $0 }),
                       format: { "\($0) ms" }, factory: TimingSettings.defaults.wordPauseMS)
        }
        var presenter: DefaultPin<Bool> {
            DefaultPin(title: "Presenter mode", current: model.presenter,
                       pinned: Binding(get: { model.pinned.presenter }, set: { model.pinned.presenter = $0 }),
                       format: { $0 ? "On" : "Off" })
        }
        expect(model.timing == .defaults && speed.isCurrent && variation.isCurrent && pause.isCurrent)
        speed.toggle()
        expect(speed.isCurrent && speed.rollover.contains("255") && store.values.isEmpty)
        model.timing = TimingSettings(variationPercent: 0)
        expect(speed.isCurrent && !variation.isCurrent && pause.isCurrent)
        variation.toggle()
        expect(speed.isCurrent && variation.isCurrent && pause.isCurrent)
        model.timing = TimingSettings(variationPercent: 0, wordPauseMS: 150)
        expect(speed.isCurrent && variation.isCurrent && !pause.isCurrent)
        pause.toggle()
        expect(pause.isCurrent && model.timingDefaults == model.timing)
        expect(presenter.isCurrent && model.pinned.presenter == false)
        model.timing = TimingSettings(speed: 395)
        model.presenter = true
        expect(!speed.isCurrent && speed.rollover.contains("255") && speed.rollover.contains("395"))
        expect(!presenter.isCurrent && presenter.rollover.contains("Off") && presenter.rollover.contains("On"))
        expect(SettingsModel(store: store).timing.speed == 255)
        speed.toggle()
        expect(speed.isCurrent && model.pinned.speed == 395 && model.pinned.presenter == false)
        presenter.toggle()
        let reopened = SettingsModel(store: store)
        expect(presenter.isCurrent && reopened.presenter)
        expect(reopened.timing == TimingSettings(speed: 395, variationPercent: 0, wordPauseMS: 150))
        speed.toggle()
        expect(speed.isCurrent && model.pinned.speed == 395 && model.timing.speed == 395)
        expect(presenter.isCurrent && !variation.isCurrent && !pause.isCurrent)
        model.timing = TimingSettings(speed: 510, variationPercent: 1, wordPauseMS: 5)
        expect(!speed.isCurrent && !variation.isCurrent && !pause.isCurrent)
        model.resetTiming()
        expect(model.timing == reopened.timing && speed.isCurrent && variation.isCurrent && pause.isCurrent)
        expect(model.presenter && presenter.isCurrent)
        model.timing = TimingSettings(speed: 255, variationPercent: 0, wordPauseMS: 150)
        expect(!speed.isCurrent && variation.isCurrent && pause.isCurrent)
        speed.toggle()
        expect(speed.isCurrent && model.timingDefaults == model.timing)
        expect(SettingsModel(store: store).timingDefaults == model.timing)
        presenter.toggle()
        expect(!presenter.isCurrent && model.pinned.presenter == nil && model.presenter)
    }

    func independentTimingPins() throws {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values = ["wpm": 185, "variationPercent": 8, "wordPauseMS": 45, "presenter": false,
                        "typeShortcut": ["controlCommand", "B"]]
        let model = SettingsModel(store: store)
        model.rehearsalDraft = "Private rehearsal"
        model.pinned.speed = model.timing.speed
        expect((store.values["pinnedDefaults"] as? [String: Int]) == ["speed": 185])
        model.timing = TimingSettings(speed: 520, variationPercent: 0, wordPauseMS: 0)
        model.pinned.wordPause = model.timing.wordPauseMS
        model.presenter = true
        model.timing = TimingSettings(speed: 305, variationPercent: 42, wordPauseMS: 220)
        expect(model.timingDefaults == TimingSettings(speed: 185, wordPauseMS: 0))

        let data = try PropertyListSerialization.data(fromPropertyList: store.values, format: .binary, options: 0)
        store.values = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        let reopened = SettingsModel(store: store)
        expect(reopened.timing == TimingSettings(speed: 185, variationPercent: 8, wordPauseMS: 0))
        reopened.beginRehearsal()
        expect(reopened.timing == TimingSettings(speed: 185, variationPercent: 7, wordPauseMS: 0))
        expect(store.values["variationPercent"] as? Int == 8)
        expect(reopened.presenter && reopened.shortcuts[.start].label == "⌃⌘B")
        expect(model.rehearsalDraft == "Private rehearsal" && reopened.rehearsalDraft.isEmpty)
        reopened.timing = TimingSettings(speed: 410, variationPercent: 0, wordPauseMS: 600)
        reopened.pinned.variation = reopened.timing.variationPercent
        reopened.pinned.wordPause = reopened.timing.wordPauseMS
        expect(SettingsModel(store: store).timing == TimingSettings(speed: 185, variationPercent: 0, wordPauseMS: 600))
        reopened.timing = TimingSettings(speed: 190, variationPercent: 60, wordPauseMS: 10)
        reopened.resetTiming()
        expect(reopened.timing == TimingSettings(speed: 185, variationPercent: 0, wordPauseMS: 600))
        expect(reopened.presenter && reopened.shortcuts == model.shortcuts)
        reopened.timing = .defaults
        reopened.resetTiming()
        expect(SettingsModel(store: store).timing == reopened.timingDefaults)
        expect(reopened.timing == TimingSettings(speed: 185, variationPercent: 0, wordPauseMS: 600))
    }

    func presenterPins() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        expect(model.pinned.presenter == false && !model.presenter)
        model.presenter = true
        expect(!SettingsModel(store: store).presenter)
        model.resetTiming()
        expect(model.presenter && !SettingsModel(store: store).presenter)
        model.pinned.presenter = model.presenter
        model.presenter = false
        model.resetTiming()
        expect(!model.presenter)
        let reopened = SettingsModel(store: store)
        expect(reopened.presenter && reopened.pinned.presenter == true)
        reopened.pinned.presenter = nil
        expect(SettingsModel(store: store).presenter)
        reopened.presenter = false
        expect(!SettingsModel(store: store).presenter)
    }

    func invalidPins() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values = ["wpm": 80, "variationPercent": 11, "presenter": true,
                        "pinnedDefaults": ["speed": 1801, "variation": "bad", "wordPause": 0, "presenter": "bad"]]
        let model = SettingsModel(store: store)
        expect(model.timing == TimingSettings(speed: 80, variationPercent: 11, wordPauseMS: 0))
        expect(model.presenter && model.pinned.presenter == nil)
        expect(model.timingDefaults == TimingSettings(wordPauseMS: 0))
    }

    func localRehearsal() {
        let slow = TimingSettings(speed: 60, variationPercent: 0, wordPauseMS: 0)
        let fast = TimingSettings(speed: 900, variationPercent: 0, wordPauseMS: 35)
        var preview = Rehearsal("Chat  👩🏽‍💻\r\n\t  e\u{301}!\n")
        expect(preview.output.isEmpty && !preview.finished)
        expect(preview.advance(slow) == slow.delay(after: "Ch", next: "at"))
        expect(preview.output == "Ch")
        expect(preview.advance(fast) == fast.delay(after: "at", next: " "))
        expect(preview.output == "Chat")
        while preview.advance(fast) != nil {}
        let expected = "Chat  👩🏽‍💻\n\t  e\u{301}!\n"
        expect(preview.finished && preview.output.utf8.elementsEqual(expected.utf8))
        expect(preview.advance(fast) == nil && preview.output == expected)
        preview = Rehearsal("")
        expect(preview.advance(slow) == nil && preview.output.isEmpty)
    }

    func presenterRehearsal() {
        let first = "Dr. Li said “Ready?!”"
        let second = "\n\nVersion 3.14 is here."
        let last = "  Done!\t\n"
        let draft = first + second + last
        let preview = Rehearsal()
        func playToWait() {
            for _ in 0...draft.count {
                if preview.advance(.defaults, presenter: true) == nil { break }
            }
        }
        preview.handle(.start, draft: draft)
        preview.handle(.next) // Early presses never carry over.
        playToWait()
        expect(preview.phase == .waiting && preview.output == first)
        preview.handle(.start, draft: "different text")
        preview.handle(.pause)
        expect(preview.advance(.defaults, presenter: true) == nil && preview.phase == .waiting)
        preview.handle(.next)
        preview.handle(.next)
        playToWait()
        expect(preview.phase == .waiting && preview.output == first + second)
        preview.handle(.rewind)
        expect(preview.phase == .replay && preview.output == first && !preview.canRewind)
        preview.presenterChanged(false)
        preview.handle(.start, draft: draft)
        expect(preview.phase == .replay && preview.advance(.defaults) == nil)
        preview.handle(.next)
        playToWait()
        expect(preview.phase == .waiting && preview.output == first + second)
        preview.handle(.next)
        playToWait()
        expect(preview.phase == .finished && preview.output == draft && !preview.active)
    }

    func rehearsalToggles() {
        let draft = "First. Second. Third."
        let preview = Rehearsal(draft)
        let original = preview.phase
        expect(preview.advance(.defaults) != nil && preview.output == "Fi")
        preview.handle(.start, draft: "wrong")
        preview.presenterChanged(true)
        preview.presenterChanged(false)
        expect(preview.phase == .paused && preview.advance(.defaults) == nil)
        preview.handle(.start, draft: "wrong")
        expect(preview.phase != original)
        for _ in 0..<draft.count { _ = preview.advance(.defaults, presenter: true) }
        expect(preview.phase == .waiting && preview.output == "First.")
        preview.presenterChanged(false)
        for _ in 0..<draft.count { _ = preview.advance(.defaults) }
        expect(preview.phase == .finished && preview.output == draft)
        preview.handle(.start, draft: draft)
        preview.handle(.pause)
        preview.handle(.start)
        for _ in 0..<draft.count { _ = preview.advance(.defaults, presenter: true) }
        preview.handle(.cancel)
        preview.handle(.next)
        expect(!preview.active && preview.advance(.defaults) == nil && preview.output == "First.")
        preview.handle(.start, draft: "Again. More.")
        _ = preview.advance(.defaults)
        preview.reset()
        expect(!preview.active && preview.output.isEmpty && preview.advance(.defaults) == nil)
        preview.handle(.start, draft: String(repeating: "a", count: FieldState.maximumBytes + 1))
        expect(!preview.active)
    }

    func extendedSpeed() {
        expect(TimingSettings.speedSteps == Array(25...180) + Array(stride(from: 185, through: 900, by: 5))
               + Array(stride(from: 925, through: 1800, by: 25)))
        for speed in 25...180 {
            let timing = TimingSettings(speed: speed, variationPercent: 0)
            expect(timing.delay(after: "ab", next: nil) == 120.0 / (5 * Double(speed)))
            expect(timing.delay(after: "a", next: nil, elapsed: 1) == 0.010)
        }
        let fast = TimingSettings(speed: 900, variationPercent: 0, wordPauseMS: 250)
        let old = TimingSettings(speed: 180, variationPercent: 0)
        expect(abs(5 * fast.delay(after: "ab", next: nil) - old.delay(after: "ab", next: nil)) < 1e-12)
        expect(fast.delay(after: "ab", next: " ", elapsed: 1) == 0.252)
        expect(fast.delay(after: " ", next: " ", elapsed: 1) == 0.002)
    }

    func maximumSpeed() {
        let timing = TimingSettings(speed: 1800, variationPercent: 0, wordPauseMS: 250)
        let preview = Rehearsal("abcd")
        expect(abs((preview.advance(timing) ?? 0) - 24.0 / 1800) < 1e-10)
        expect(timing.delay(after: "ab", next: " ", elapsed: 1) == 0.252)
        expect(timing.changing(variationPercent: 100).delay(after: "ab", next: "cd", sample: -1) == 0.002)
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        model.pinned.speed = 1800
        let reopened = SettingsModel(store: store)
        reopened.beginRehearsal()
        expect(reopened.timing == TimingSettings(speed: 1800))
        reopened.timing = .defaults
        reopened.resetTiming()
        expect(reopened.timing.speed == 1800 && TimingSettings(store: store).speed == 1800)
    }

    func cadence() {
        let defaults = TimingSettings.defaults
        let interval = 12.0 / 255.0
        expect(defaults.delay(after: "x", next: nil, sample: 0) == interval)
        expect(defaults.delay(after: "x", next: nil, sample: -1) == interval * (1 - 0.07))
        expect(defaults.delay(after: "x", next: nil, sample: 1) == interval * (1 + 0.07))
        let steady = TimingSettings(speed: 120, variationPercent: 0)
        expect(steady.delay(after: "x", next: nil, sample: -1) == 0.1)
        expect(steady.delay(after: "x", next: nil, sample: 1) == 0.1)
        expect(steady.delay(after: " ", next: nil) == 0.1 * 0.85)
        expect(steady.delay(after: "，", next: nil) == 0.1 * 1.35)
        expect(steady.delay(after: "!", next: nil) == 0.1 * 1.8)
        expect(steady.delay(after: "\n", next: nil) == 0.1 * 2.1)
    }

    func extendedRhythm() {
        expect(TimingSettings.variationSteps == Array(0...100))
        let words = TimingSettings.wordPauseSteps
        expect(words == Array(stride(from: 0, through: 600, by: 5))
            + Array(stride(from: 625, through: 1000, by: 25))
            + Array(stride(from: 1050, through: 5000, by: 50)))
        let maxed = TimingSettings(speed: 120, variationPercent: 100, wordPauseMS: 5000)
        // Variation affects the base rhythm. Even the shortest sample respects
        // the verification gap and leaves the explicit word pause intact.
        expect(abs(maxed.delay(after: "A", next: " ", sample: -1) - 5.01) < 1e-9)
        expect(abs(maxed.delay(after: "A", next: " ", sample: 1) - 5.2) < 1e-9)
        expect(abs(maxed.delay(after: "A", next: "B", sample: 1) - 0.2) < 1e-9)
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        let model = SettingsModel(store: store)
        model.pinned.variation = 100
        model.pinned.wordPause = 5000
        let reopened = SettingsModel(store: store)
        reopened.beginRehearsal()
        expect(reopened.timing == TimingSettings(variationPercent: 100, wordPauseMS: 5000))
        reopened.timing = .defaults
        reopened.resetTiming()
        expect(reopened.timing == TimingSettings(variationPercent: 100, wordPauseMS: 5000))
        expect(TimingSettings(store: store) == reopened.timing)
    }

    func wordPauses() {
        let settings = TimingSettings(wordPauseMS: 250)
        func extra(_ text: String, _ next: String?) -> TimeInterval {
            settings.delay(after: text, next: next, sample: 1)
                - TimingSettings(wordPauseMS: 0).delay(after: text, next: next, sample: 1)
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

    func dragTimingValues() {
        func delta(_ x: CGFloat, _ y: CGFloat) -> CGSize { CGSize(width: x, height: y) }
        for (stops, initial, increased, decreased) in [
            (TimingSettings.speedSteps, 255, 260, 250),
            (TimingSettings.speedSteps, 900, 925, 895),
            (TimingSettings.speedSteps, 1775, 1800, 1750),
            (TimingSettings.speedSteps, 180, 185, 179),
            (TimingSettings.variationSteps, 23, 24, 22),
            (TimingSettings.variationSteps, 99, 100, 98),
            (TimingSettings.wordPauseSteps, 95, 100, 90),
            (TimingSettings.wordPauseSteps, 600, 625, 595),
            (TimingSettings.wordPauseSteps, 1000, 1050, 975),
            (TimingSettings.wordPauseSteps, 4950, 5000, 4900),
            (TimingSettings.punctuationSteps, 180, 190, 170),
            (TimingSettings.punctuationSteps, 1000, 1050, 990),
            (TimingSettings.punctuationSteps, 4950, 5000, 4900),
            (Array(TimingSettings.commaReductions), 50, 51, 49)
        ] {
            let index = stops.firstIndex(of: initial)!
            let last = stops.count - 1
            let horizontal = TimingValueDrag(index: index, translation: delta(3, 1))
            let vertical = TimingValueDrag(index: index, translation: delta(0, -3))
            expect(stops[horizontal.index(at: delta(4, 0), last: last)] == increased)
            expect(stops[horizontal.index(at: delta(-4, 0), last: last)] == decreased)
            expect(stops[vertical.index(at: delta(0, -4), last: last)] == increased)
            expect(stops[vertical.index(at: delta(0, 4), last: last)] == decreased)
            expect(horizontal.index(at: delta(16, 30), last: last) == min(last, index + 4))
            expect(horizontal.index(at: delta(0, 30), last: last) == index)
            expect(vertical.index(at: delta(30, 0), last: last) == index)
            expect(vertical.index(at: delta(0, -10000), last: last) == last)
            expect(horizontal.index(at: delta(-10000, 0), last: last) == 0)
        }
    }

    func punctuationPauses() {
        let timing = TimingSettings(variationPercent: 0, wordPauseMS: 95, punctuationPauseMS: 300, commaReductionPercent: 50)
        for (grouped, keyboard) in [(true, false), (false, false), (true, true)] {
            func extras(_ text: String, marks: String = TimingSettings.standardMarks) -> [Int] {
                let steps = TypingPlan(text, grouped: grouped, keyboard: keyboard).steps
                let enabled = timing.changing(punctuationMarks: marks)
                let disabled = enabled.changing(punctuationPauseMS: 0)
                return (0...steps.count).compactMap { position in
                    let extra = enabled.delay(in: steps, before: position, elapsed: 1)
                        - disabled.delay(in: steps, before: position, elapsed: 1)
                    return extra > 0 ? Int((extra * 1000).rounded()) : nil
                }
            }
            expect(extras("One, two; three. Four! Five? Done.") == [150, 150, 300, 300, 300])
            expect(extras("“Really?!”  Yes...\nNext,\tplease.") == [300, 300, 150])
            expect(extras("Dr. Lee uses 3.14, 1,000 and example.com today.") == [150])
            expect(extras("Ready? Go! Stop. Wait; okay, now.", marks: "?;") == [300, 150])
            expect(extras("Look: over here… Now!", marks: ":…") == [300, 300])
            expect(extras("One, two. Three?", marks: "").isEmpty)
            expect(extras("A. B! C? D", marks: ",").isEmpty)
            expect(extras("你好！再见。", marks: "！") == [300])
        }
    }

    @MainActor func punctuationSettings() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values = ["wpm": 180, "pinnedDefaults": ["wordPause": 70]]
        let model = SettingsModel(store: store)
        model.beginRehearsal()
        var pin: DefaultPin<Int> {
            DefaultPin(title: "Punctuation pause", current: model.timing.punctuationPauseMS,
                       pinned: Binding(get: { model.pinned.punctuationPause }, set: { model.pinned.punctuationPause = $0 }),
                       format: { "\($0) ms" }, factory: TimingSettings.defaults.punctuationPauseMS)
        }
        expect(model.timing.punctuationPauseMS == 600 && pin.isCurrent)
        expect(Set(model.timing.punctuationMarks) == Set(".,!;?"))
        expect(TimingSettings.punctuationSteps == Array(stride(from: 0, through: 1000, by: 10))
               + Array(stride(from: 1050, through: 5000, by: 50)))
        expect(model.timing.changing(punctuationPauseMS: -1).punctuationPauseMS == 0)
        expect(model.timing.changing(punctuationPauseMS: 1200).punctuationPauseMS == 1200)
        expect(model.timing.changing(punctuationPauseMS: 5100).punctuationPauseMS == 5000)
        model.timing = model.timing.changing(punctuationPauseMS: 360)
        expect(!pin.isCurrent && model.timingDefaults.punctuationPauseMS == 600)
        pin.toggle()
        model.setPunctuationMarks("abc :??… 123")
        expect(model.timing.punctuationMarks == ":?…" && pin.isCurrent)
        model.timing = model.timing.changing(speed: 500, variationPercent: 45, wordPauseMS: 5)
        expect(model.timing.punctuationPauseMS == 360 && model.timing.punctuationMarks == ":?…")
        model.timing = model.timing.changing(punctuationPauseMS: 0)
        model.resetTiming()
        expect(model.timing == TimingSettings(wordPauseMS: 70, punctuationPauseMS: 360, punctuationMarks: ":?…"))
        expect(SettingsModel(store: store).timing == model.timing && pin.isCurrent)
        model.setPunctuationMarks("")
        model.timing = model.timing.changing(punctuationPauseMS: 0)
        pin.toggle()
        let reopened = SettingsModel(store: store)
        reopened.beginRehearsal()
        expect(reopened.timing.punctuationMarks.isEmpty && reopened.timing.punctuationPauseMS == 0)
        reopened.restorePunctuationMarks()
        expect(reopened.timing == TimingSettings(wordPauseMS: 70, punctuationPauseMS: 0))
    }

    func customShortMarks() {
        let settings = TimingSettings(variationPercent: 0, punctuationPauseMS: 1000,
                                      punctuationMarks: ".,!;?:", commaReductionPercent: 49, shortMarks: "?:")
        for (suffix, expected) in [("?", 0.51), (":", 0.51), (",", 1.0), (";", 1.0),
                                   ("?!", 1.0), ("!", 1.0), (".", 1.0)] {
            let steps = TypingPlan("Ready" + suffix + " Next").steps
            let baseline = settings.changing(punctuationPauseMS: 0)
            let extra = steps.indices.reduce(0.0) { total, position in
                total + settings.delay(in: steps, before: position) - baseline.delay(in: steps, before: position)
            }
            expect(abs(extra - expected) < 1e-9)
        }
        let cleared = settings.changing(shortMarks: "")
        let inactive = settings.changing(punctuationMarks: ".")
        let base = Rehearsal("A? Next").advance(settings.changing(punctuationPauseMS: 0))!
        expect(Rehearsal("A? Next").advance(inactive) == base)
        expect(Rehearsal("A? Next").advance(cleared) == base + 1)
        let presenter = Rehearsal("A? Next")
        expect(presenter.advance(settings, presenter: true) == nil && presenter.waiting)
    }

    func shortMarkPreferences() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values = ["punctuationMarks": "!?:", "pinnedDefaults": ["commaReduction": 49]]
        let model = SettingsModel(store: store)
        expect(model.timing.shortMarks == ",;")
        model.setShortMarks(" ??:ABC 123")
        model.beginRehearsal()
        expect(model.timing.shortMarks == "?:" && model.timing.commaReductionPercent == 49)
        model.restorePunctuationMarks()
        model.resetTiming()
        let reopened = SettingsModel(store: store)
        expect(reopened.timing.shortMarks == "?:" && reopened.timing.punctuationMarks == TimingSettings.standardMarks)
        reopened.setShortMarks("")
        expect(SettingsModel(store: store).timing.shortMarks.isEmpty)
        reopened.setShortMarks(TimingSettings.standardShortMarks)
        expect(SettingsModel(store: store).timing == TimingSettings(commaReductionPercent: 49))
    }

    func commaReduction() {
        let timing = TimingSettings(variationPercent: 0, wordPauseMS: 95, punctuationPauseMS: 5000)
        expect(timing.commaReductionPercent == 23 && timing.commaPauseMS == 3850)
        for (reduction, expectedMS) in [(-1, 5000), (0, 5000), (25, 3750), (50, 2500),
                                        (73, 1350), (100, 0), (101, 0)] {
            let changed = timing.changing(commaReductionPercent: reduction)
            expect(changed.commaPauseMS == Double(expectedMS))
            for mark in [",", ";", ".", "!", "?"] {
                let enabled = Rehearsal("A" + mark + " next")
                let disabled = Rehearsal("A" + mark + " next")
                let gap = enabled.advance(changed) ?? 0
                let base = disabled.advance(changed.changing(punctuationPauseMS: 0)) ?? 0
                let expected = mark == "," || mark == ";" ? Double(expectedMS) / 1000 : 5.0
                expect(abs(gap - base - expected) < 1e-9 && base > 0.095)
            }
        }
        let selected = timing.changing(punctuationMarks: ";", commaReductionPercent: 20)
        let skipped = Rehearsal("A, next").advance(selected)
        expect(skipped == Rehearsal("A, next").advance(selected.changing(punctuationPauseMS: 0)))
        let presenter = Rehearsal("A! Next")
        expect(presenter.advance(selected, presenter: true) == nil && presenter.waiting)
    }

    @MainActor func commaPreferences() {
        let store = MemoryDefaults(suiteName: UUID().uuidString)!
        store.values = ["punctuationMarks": ":?", "pinnedDefaults": ["punctuationPause": 1000]]
        let model = SettingsModel(store: store)
        model.beginRehearsal()
        var pin: DefaultPin<Int> {
            DefaultPin(title: "Commas and semicolons", current: model.timing.commaReductionPercent,
                       pinned: Binding(get: { model.pinned.commaReduction }, set: { model.pinned.commaReduction = $0 }),
                       format: { "\($0)% shorter" }, factory: TimingSettings.defaults.commaReductionPercent)
        }
        expect(pin.isCurrent && model.timing.commaPauseMS == 770)
        model.timing = model.timing.changing(commaReductionPercent: 30)
        expect(!pin.isCurrent && model.timing.commaPauseMS == 700)
        pin.toggle()
        model.timing = model.timing.changing(punctuationPauseMS: 5000)
        expect(pin.isCurrent && model.timing.commaPauseMS == 3500 && model.timingDefaults.punctuationPauseMS == 1000)
        model.pinned.punctuationPause = 5000
        let before = model.timing
        model.restorePunctuationMarks()
        expect(model.timing == before.changing(punctuationMarks: TimingSettings.standardMarks))
        expect(model.timing == model.timingDefaults && pin.isCurrent)
        let reopened = SettingsModel(store: store)
        reopened.beginRehearsal()
        expect(reopened.timing == model.timing && reopened.timing.commaPauseMS == 3500)
        model.timing = model.timing.changing(punctuationPauseMS: 180, commaReductionPercent: 100)
        expect(!pin.isCurrent)
        model.resetTiming()
        expect(pin.isCurrent && model.timing == reopened.timing && TimingSettings(store: store) == model.timing)
        model.timing = model.timing.changing(commaReductionPercent: 0)
        pin.toggle()
        expect(SettingsModel(store: store).timing.commaPauseMS == 5000)
    }

    func punctuationRehearsal() {
        let timing = TimingSettings(speed: 120, variationPercent: 0, wordPauseMS: 50, punctuationPauseMS: 300, commaReductionPercent: 50)
        let preview = Rehearsal("A! Next")
        let gap = preview.advance(timing) ?? 0
        expect(preview.output == "A!" && abs(gap - (0.28 + 0.05 + 0.30)) < 1e-9)
        let presenter = Rehearsal("A! Next")
        expect(presenter.advance(timing, presenter: true) == nil && presenter.phase == .waiting)
        presenter.handle(.next)
        while presenter.advance(timing, presenter: true) != nil {}
        expect(presenter.output == "A! Next" && presenter.phase == .finished)
        let comma = Rehearsal("A, next")
        let commaGap = comma.advance(timing, presenter: true) ?? 0
        expect(!comma.waiting && abs(commaGap - (0.235 + 0.05 + 0.15)) < 1e-9)
    }

    func variationAverage() {
        let settings = TimingSettings(speed: 142, variationPercent: 24, wordPauseMS: 0)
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
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    // Shortcuts use the object setter, while timing uses the integer overload.
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}
