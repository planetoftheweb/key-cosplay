import Foundation

private final class Field: LiteralTarget {
    let capabilities: FieldCapabilities
    let original = FocusIdentity(pid: 7, window: 1, field: 11)
    lazy var focus = original
    var state: FieldState
    var edits = [LiteralEdit]()
    var reads = 0
    var behavior: Behavior = .normal
    enum Behavior { case normal, ignore, reject, normalize, stealFocus }

    init(_ text: String = "", at selection: NSRange? = nil,
         multiline: Bool = true, replace: Bool = true, setValue: Bool = true) {
        capabilities = FieldCapabilities(multiline: multiline, replaceSelection: replace, setValue: setValue)
        state = FieldState(text: text, selection: selection ?? NSRange(location: text.utf16.count, length: 0))
    }

    func checkedState() throws -> FieldState {
        reads += 1
        try original.requireMatch(focus)
        return state
    }

    func insert(_ edit: LiteralEdit, expecting expected: FieldState) throws {
        try requireWriteState(expected)
        edits.append(edit)
        switch behavior {
        case .ignore: return
        case .reject: throw StopReason.rejected
        case .stealFocus: focus = FocusIdentity(pid: 7, window: 1, field: 12)
        default: break
        }
        switch edit {
        case .replaceSelection(let text):
            state = try state.inserting(behavior == .normalize ? text.precomposedStringWithCanonicalMapping : text)
        case .setValue(let text):
            state = FieldState(text: text, selection: NSRange(location: text.utf16.count, length: 0))
        case .type, .deleteSelection: expect(false)
        }
    }

    func start(_ clip: String, presenter: Bool = false) throws -> TypingSession {
        // Exercise the state machine at every possible single-grapheme boundary.
        try TypingSession(snapshot: clip, presenter: presenter, target: self, grouped: false)
    }
}

struct SessionTests {
    func groupedChat() throws {
        let plain = Field("[]", at: NSRange(location: 1, length: 0))
        let run = try TypingSession(snapshot: "Chat", presenter: false, target: plain)
        run.tick()
        expect(plain.state.text == "[Ch]" && plain.reads == 3)
        run.tick()
        expect(run.phase == .completed && plain.reads == 5 && plain.state.text == "[Chat]")
        expect(plain.edits == [.replaceSelection("Ch"), .replaceSelection("at")])
    }

    func snapshotIsIndependentOfLaterCopies() throws {
        let field = Field("👋🏻 old!", at: NSRange(location: 5, length: 3))
        var clip = "👨‍👩‍👧🏾‍👦\r\n\r\n\t  $%\\"
        let session = try field.start(clip)
        clip = "copied later"
        for _ in 0..<20 { session.tick() }
        expect(session.phase == .completed)
        expect(field.state.text == "👋🏻 👨‍👩‍👧🏾‍👦\n\n\t  $%\\!")
        expect(field.edits.count == 9)
        expect(clip == "copied later")
    }

    func noContinueIsBufferedOrConflatedWithResume() throws {
        let field = Field()
        let session = try field.start("One.  Two!\r\nThree?", presenter: true)
        session.nextSentence()
        for _ in 0..<20 { session.tick() }
        expect(session.phase == .waiting)
        session.togglePause()
        session.tick()
        expect(field.state.text == "One.")
        session.nextSentence()
        session.nextSentence()
        for _ in 0..<20 { session.tick() }
        expect(session.phase == .waiting)
        expect(field.state.text == "One.  Two!")
        session.nextSentence()
        for _ in 0..<20 { session.tick() }
        expect(field.state.text == "One.  Two!\nThree?")
        expect(session.phase == .completed)
    }

    func pauseResumeAndCancelAreStable() throws {
        let field = Field()
        let session = try field.start("abcde")
        session.tick()
        session.togglePause()
        session.nextSentence()
        for _ in 0..<10 { session.tick() }
        expect(session.phase == .paused)
        expect(field.state.text == "a")
        session.togglePause()
        session.tick()
        session.cancel()
        session.togglePause()
        session.nextSentence()
        session.tick()
        expect(field.state.text == "ab")
        expect(session.phase == .cancelled)
    }

    func cancelDuringPresenterWaitOrPause() throws {
        for wait in [false, true] {
            let field = Field()
            let session = try field.start("A! B", presenter: wait)
            session.tick()
            session.tick()
            if !wait { session.togglePause() }
            session.cancel()
            session.nextSentence()
            session.tick()
            expect(session.phase == .cancelled)
            expect(field.edits.count == 2)
        }
    }

    func changingAppWindowOrFieldStopsPermanently() throws {
        for changed in [FocusIdentity(pid: 8, window: 1, field: 11),
                        FocusIdentity(pid: 7, window: 2, field: 11),
                        FocusIdentity(pid: 7, window: 1, field: 99)] {
            let field = Field()
            let session = try field.start("secret")
            session.tick()
            field.focus = changed
            session.tick()
            expect(session.phase == .stopped(.focus))
            field.focus = field.original
            session.tick()
            expect(field.edits == [.replaceSelection("s")])
        }
    }

    func checksFocusWhilePausedAndAfterInsertion() throws {
        let field = Field()
        let paused = try field.start("pause")
        paused.togglePause()
        field.focus = FocusIdentity(pid: 7, window: 1, field: 22)
        paused.tick()
        expect(paused.phase == .stopped(.focus))
        expect(field.edits.isEmpty)
        field.focus = field.original
        field.behavior = .stealFocus
        let typing = try field.start("abc")
        typing.tick()
        typing.tick()
        expect(typing.phase == .stopped(.focus))
        expect(field.edits.count == 1)
    }

    func focusLostNotificationBetweenTicksStopsImmediately() throws {
        let field = Field()
        let session = try field.start("secret")
        session.lostFocus()
        session.tick()
        expect(field.edits.isEmpty)
        expect(session.phase == .stopped(.focus))
    }

    func changingSelectionOrEditingStops() throws {
        for replacement in ["a", "b"] {
            let field = Field()
            let session = try field.start("abc")
            session.tick()
            field.state = FieldState(text: replacement, selection: NSRange(location: replacement == "a" ? 0 : 1, length: 0))
            session.tick()
            expect(session.phase == .stopped(.fieldChanged))
            expect(field.edits.count == 1)
        }
    }

    func asyncReadbackDoesNotDuplicateAnEdit() throws {
        let field = Field()
        field.behavior = .ignore
        let session = try field.start("ab")
        session.tick()
        session.tick()
        expect(field.edits.count == 1)
        field.state = try field.state.inserting("a")
        field.behavior = .normal
        session.tick()
        session.tick()
        expect(field.state.text == "ab")
        expect(session.phase == .completed)
        expect(field.edits.count == 2)
    }

    func pendingPauseAndPresenterBoundary() throws {
        for field in [Field(), Field(replace: false)] {
            let run = try field.start("A. B", presenter: true)
            field.behavior = .ignore
            run.tick()
            run.togglePause()
            field.state = try field.state.inserting("A")
            run.tick() // A paused run can verify an outstanding write.
            run.tick()
            expect(run.phase == .paused && run.position == 1 && field.edits.count == 1)

            run.togglePause()
            run.tick()
            run.nextSentence() // The period has not appeared yet.
            run.togglePause()
            run.tick()
            expect(run.phase == .paused && run.position == 1 && field.edits.count == 2)
            field.state = try field.state.inserting(".")
            field.behavior = .normal
            run.tick()
            run.togglePause()
            run.tick()
            expect(run.phase == .waiting && run.position == 2 && field.state.text == "A.")

            run.nextSentence()
            run.tick()
            run.tick()
            expect(run.phase == .completed && field.state.text == "A. B")
            let expected: [LiteralEdit] = !field.capabilities.replaceSelection
                ? [.setValue("A"), .setValue("A."), .setValue("A. "), .setValue("A. B")]
                : [.replaceSelection("A"), .replaceSelection("."), .replaceSelection(" "), .replaceSelection("B")]
            expect(field.edits == expected)
        }
    }

    func pendingStopsIgnoreLateResults() throws {
        for terminal in [TypingSession.Phase.cancelled, .stopped(.focus), .stopped(.editNotObserved)] {
            for field in [Field(), Field(replace: false)] {
                let run = try field.start("A. B", presenter: true)
                run.tick()
                field.behavior = .ignore
                run.tick()
                if terminal == .cancelled { run.cancel() }
                if terminal == .stopped(.focus) { run.lostFocus() }
                if terminal == .stopped(.editNotObserved) {
                    for _ in 0..<15 { run.tick() }
                }
                expect(run.phase == terminal && run.position == 1)
                field.state = try field.state.inserting(".")
                field.behavior = .normal
                run.tick()
                run.nextSentence()
                run.togglePause()
                run.tick()
                expect(run.phase == terminal && run.position == 1 && field.state.text == "A.")
                let expected: [LiteralEdit] = !field.capabilities.replaceSelection
                    ? [.setValue("A"), .setValue("A.")] : [.replaceSelection("A"), .replaceSelection(".")]
                expect(field.edits == expected)
            }
        }
    }

    func pendingSelectionChanges() throws {
        // A changed selection invalidates both stale and updated text readbacks.
        for text in ["A", "AB"] {
            for length in [0, 1] {
                for field in [Field(), Field(replace: false)] {
                    let run = try field.start("ABC")
                    run.tick()
                    field.behavior = .ignore
                    run.tick()
                    if length == 1 { run.togglePause() }
                    field.state = FieldState(text: text, selection: NSRange(location: 0, length: length))
                    run.tick()
                    expect(run.phase == .stopped(text == "AB" ? .caretUnverified : .unverified))
                    expect(run.position == 1 && field.edits.count == 2)
                }
            }
        }
    }

    func sameLengthNormalizationStops() throws {
        let original = "\u{212B}", normalized = "\u{00C5}"
        expect(original == normalized && !original.utf8.elementsEqual(normalized.utf8))
        for field in [Field(), Field(replace: false)] {
            let run = try field.start(original + "x")
            field.behavior = .ignore
            run.tick()
            let requested = try field.state.inserting(original)
            field.state = try field.state.inserting(normalized)
            expect(field.state.selection == requested.selection && field.state != requested)
            run.tick()
            expect(run.phase == .stopped(.unverified) && run.position == 0)
            expect(field.edits.count == 1)
        }
    }

    func stopsOnSilentDropRejectionOrNormalization() throws {
        for behavior in [Field.Behavior.ignore, .reject, .normalize] {
            let field = Field()
            field.behavior = behavior
            let session = try field.start("e\u{301}x")
            for _ in 0..<10 { session.tick() }
            let reason: StopReason = behavior == .reject ? .rejected : (behavior == .ignore ? .editNotObserved : .unverified)
            expect(session.phase == .stopped(reason))
            expect(field.edits.count == 1)
            expect(session.position == 0)
        }
    }

    func preflightsBeforeWriting() {
        let field = Field(multiline: false)
        for clip in ["first\r\nsecond", "first\r", "x\u{2028}", "x\u{2029}"] {
            expect(throws: StopReason.singleLine) { try field.start(clip) }
        }
        expect(throws: StopReason.unsupportedControl) { try field.start("x\u{0}") }
        expect(throws: StopReason.noText) { try field.start("") }
        expect(throws: StopReason.selection) {
            try Field("😊", at: NSRange(location: 1, length: 0)).start("x")
        }
        expect(throws: StopReason.selection) {
            try Field("", at: NSRange(location: NSNotFound, length: 0)).start("x")
        }
        expect(throws: StopReason.notWritable) { try Field(replace: false, setValue: false).start("x") }
        expect(field.edits.isEmpty)
    }

    func preflightsResultSize() throws {
        let original = String(repeating: "a", count: 1024 * 1024 - 1)
        let field = Field(original)
        expect(throws: StopReason.tooLarge) { try field.start("é") }
        expect(throws: StopReason.tooLarge) { try field.start("aX") }
        expect(field.edits.isEmpty && field.state.text == original)
        let oversized = Field(original + "ab", at: NSRange(location: 0, length: 3))
        expect(throws: StopReason.tooLarge) { try oversized.start("x") }
        expect(oversized.edits.isEmpty)
        let replace = Field(original, at: NSRange(location: 0, length: 2))
        let run = try replace.start("é\r\n")
        run.tick()
        run.tick()
        expect(run.phase == .completed && replace.state.text.utf8.count == 1024 * 1024)
        expect(replace.state.text.hasPrefix("é\n"))
    }

    func caretMovedDuringStartupOrWait() throws {
        let field = Field("abc")
        let initial = field.state
        field.state = FieldState(text: "abc", selection: NSRange(location: 1, length: 0))
        let run = try TypingSession(snapshot: "def", presenter: false, target: field, initial: initial)
        run.tick()
        expect(run.phase == .stopped(.fieldChanged))
        expect(field.edits.isEmpty)

        let other = Field()
        let waiting = try other.start("A. B", presenter: true)
        waiting.tick()
        waiting.tick()
        expect(waiting.phase == .waiting)
        other.state = FieldState(text: "A.", selection: NSRange(location: 0, length: 1))
        waiting.nextSentence()
        waiting.tick()
        expect(waiting.phase == .stopped(.fieldChanged))
        expect(other.edits.count == 2)
    }

    func wholeValueUpdatesOnlyStartInAnEmptyField() throws {
        let existing = Field("keep this", replace: false)
        expect(throws: StopReason.notWritable) { try existing.start("x") }
        expect(existing.edits.isEmpty)
        let field = Field(replace: false)
        let session = try field.start("a\n\t")
        for _ in 0..<3 { session.tick() }
        expect(field.edits == [.setValue("a"), .setValue("a\n"), .setValue("a\n\t")])
        expect(session.phase == .completed)
    }

    func timingIsVariableAndBounded() {
        func delay(_ speed: Int, _ character: String = "x", _ variation: Double = 1) -> TimeInterval {
            TimingSettings(speed: speed, variationPercent: 24).delay(after: character, next: nil, sample: (variation - 1) / 0.24)
        }
        expect(delay(75) == 0.16)
        expect(delay(50) > delay(140))
        expect(delay(0) == delay(25))
        expect(delay(75, ".") > delay(75))
        expect(delay(75, "x", 0.76) < delay(75, "x", 1.24))
    }

    func longPunctuationDelay() throws {
        let timing = TimingSettings(variationPercent: 0, wordPauseMS: 0, punctuationPauseMS: 5000,
                                    commaReductionPercent: 75)
        for (mark, pause) in [(",", 1.25), (";", 1.25), ("!", 5.0)] {
            let field = Field()
            let session = try field.start("A" + mark + " next")
            session.tick(at: 0)
            session.tick(at: 0.1)
            let gap = session.nextDelay(settings: timing, now: 0.1)
            let base = session.nextDelay(settings: timing.changing(punctuationPauseMS: 0), now: 0.1)
            expect(abs(gap - base - pause) < 1e-9)
            field.focus = FocusIdentity(pid: 7, window: 1, field: 12)
            session.tick(at: 0.1 + gap)
            expect(session.phase == .stopped(.focus) && field.state.text == "A" + mark)
        }
    }

    func verificationTiming() throws {
        let settings = TimingSettings(speed: 142, variationPercent: 24, wordPauseMS: 0)
        let clip = "We can type this short sentence, then take a break."
        for delayed in [false, true] {
            let field = Field(replace: false)
            if delayed { field.behavior = .ignore }
            let run = try field.start(clip)
            var clock = 0.20
            for ch in clip {
                run.tick(at: clock)
                clock += 0.004 // Simulated synchronous work per character.
                if delayed {
                    let poll = run.nextDelay(settings: settings, now: clock)
                    expect(poll == 0.04)
                    clock += poll
                    field.state = try field.state.inserting(String(ch))
                    run.tick(at: clock)
                }
                if run.phase.active { clock += run.nextDelay(settings: settings, sample: 0, now: clock) }
            }
            expect(run.phase == .completed && field.edits.count == clip.count && field.state.text == clip)
            // 50 gaps including nine spaces, a comma and its 462 ms pause.
            // Only the last verification extends the total beyond the plan.
            let planned = (50.0 - 9 * 0.15 + 0.35) * 12 / 142 + 0.462
            expect(abs(clock - (0.20 + planned + (delayed ? 0.044 : 0.004))) < 1e-9)
        }
        let run = try Field(replace: false).start("A BC")
        run.tick(at: 0)
        let pauses = TimingSettings(speed: 142, wordPauseMS: 250)
        expect(run.nextDelay(settings: pauses, sample: 0, now: 1) == 0.26)
        run.tick(at: 1.26) // No accumulated lateness.
        expect(abs(run.nextDelay(settings: settings, sample: 0, now: 1.26) - 0.85 * 12 / 142) < 1e-9)
        run.togglePause()
        expect(run.nextDelay(settings: settings, now: 5) == 0.20)
        run.togglePause()
        expect(abs(run.nextDelay(settings: settings, sample: 0, now: 10) - 0.85 * 12 / 142) < 1e-9)
    }

    func unevenVisibility() throws {
        let field = Field(replace: false)
        let run = try field.start("ABC")
        let settings = TimingSettings(speed: 142)
        field.behavior = .ignore
        run.tick(at: 0)
        run.tick(at: 0.040)
        field.state = try field.state.inserting("A")
        run.tick(at: 0.080)
        // A appeared late. An immediately visible B can be only 10 ms away.
        expect(run.nextDelay(settings: settings, sample: 0, now: 0.080) == 0.010)
        field.behavior = .normal
        run.tick(at: 0.090)
        expect(field.edits == [.setValue("A"), .setValue("AB")])
        expect(abs(run.nextDelay(settings: settings, sample: 0, now: 0.090) - 12.0 / 142) < 1e-9)
    }
}
