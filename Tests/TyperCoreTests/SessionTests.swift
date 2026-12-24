import Foundation

private final class Field: LiteralTarget {
    let capabilities: FieldCapabilities
    let original = FocusIdentity(pid: 7, window: 1, field: 11)
    lazy var focus = original
    var state: FieldState
    var edits = [LiteralEdit]()
    var behavior: Behavior = .normal
    enum Behavior { case normal, ignore, reject, normalize, stealFocus }

    init(_ text: String = "", at selection: NSRange? = nil,
         multiline: Bool = true, replace: Bool = true, setValue: Bool = true) {
        capabilities = FieldCapabilities(multiline: multiline, replaceSelection: replace, setValue: setValue)
        state = FieldState(text: text, selection: selection ?? NSRange(location: text.utf16.count, length: 0))
    }

    func checkedState() throws -> FieldState {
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
        }
    }

    func start(_ clip: String, presenter: Bool = false) throws -> TypingSession {
        try TypingSession(snapshot: clip, presenter: presenter, target: self)
    }
}

struct SessionTests {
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

    func stopsOnSilentDropRejectionOrNormalization() throws {
        for behavior in [Field.Behavior.ignore, .reject, .normalize] {
            let field = Field()
            field.behavior = behavior
            let session = try field.start("e\u{301}x")
            for _ in 0..<10 { session.tick() }
            expect(session.phase == .stopped(behavior == .reject ? .rejected : .unverified))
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
        func delay(_ wpm: Int, _ character: String = "x", _ variation: Double = 1) -> TimeInterval {
            TimingSettings(wpm: wpm).delay(after: character, next: nil, sample: (variation - 1) / 0.24)
        }
        expect(delay(75) == 0.16)
        expect(delay(50) > delay(140))
        expect(delay(0) == delay(25))
        expect(delay(75, ".") > delay(75))
        expect(delay(75, "x", 0.76) < delay(75, "x", 1.24))
    }
}
