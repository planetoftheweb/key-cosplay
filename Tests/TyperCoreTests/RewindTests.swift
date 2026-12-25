import Foundation
import ApplicationServices

/// Selecting a range and replacing it are separate operations. The field can
/// change between them, even if the selection request itself reports success.
private final class RewindField: LiteralTarget {
    enum SelectionEffect { case normal, ignored, moved, edited, lostFocus }
    enum WriteEffect { case normal, ignored, rejected }
    let capabilities: FieldCapabilities
    var state: FieldState
    var focused = true
    var readable = true
    var selectionReply = AXError.success
    var editReply = AXError.success
    var selectionEffect = SelectionEffect.normal
    var writeEffect = WriteEffect.normal
    var ranges = [NSRange]()
    var writes = [LiteralEdit]()

    init(_ text: String = "", selection: NSRange? = nil, replace: Bool = true, wholeValue: Bool = false) {
        capabilities = FieldCapabilities(multiline: true, replaceSelection: replace && !wholeValue, setValue: true)
        state = FieldState(text: text, selection: selection ?? NSRange(location: text.utf16.count, length: 0))
    }

    func checkedState() throws -> FieldState {
        guard focused else { throw StopReason.focus }
        guard readable else { throw StopReason.unreadable }
        return state
    }

    func selectForRewind(_ range: NSRange, expecting expected: FieldState) throws {
        guard try checkedState() == expected else { throw StopReason.fieldChanged }
        ranges.append(range)
        if selectionEffect == .ignored { return }
        state = FieldState(text: expected.text, selection: range)
        switch selectionEffect {
        case .moved: state = FieldState(text: state.text, selection: NSRange(location: 0, length: 1))
        case .edited: state = FieldState(text: "Z" + state.text.dropFirst(), selection: range)
        case .lostFocus: focused = false
        default: break
        }
        try AccessibilityTarget.requireWriteSuccess(selectionReply)
    }

    func insert(_ edit: LiteralEdit, expecting expected: FieldState) throws {
        try requireWriteState(expected)
        writes.append(edit)
        switch writeEffect {
        case .ignored: return
        case .rejected: throw StopReason.rejected
        case .normal: break
        }
        switch edit {
        case .replaceSelection(let text): state = try state.inserting(text)
        case .setValue(let text): state = FieldState(text: text, selection: NSRange(location: text.utf16.count, length: 0))
        case .type, .deleteSelection: expect(false)
        }
        try AccessibilityTarget.requireWriteSuccess(editReply)
    }

    func start(_ clip: String, presenter: Bool = true) throws -> TypingSession {
        try TypingSession(snapshot: clip, presenter: presenter, target: self, grouped: false)
    }
}

struct RewindTests {
    func typeToggle() throws {
        let field = RewindField()
        expect(TyperAction.start.routed(runActive: false) == .start)
        let run = try field.start("One. Two.", presenter: true)
        func press(_ key: ShortcutSlot) {
            let action = key.action.routed(runActive: run.phase.active)
            expect(action == .pause)
            if action == .pause { run.togglePause() }
        }
        run.tick()
        press(.start)
        run.tick()
        expect(run.phase == .paused && field.state.text == "O")
        press(.start)
        run.tick()
        expect(run.phase == .typing && field.state.text == "On")
        press(.pause)
        expect(run.phase == .paused)
        press(.start)
        for _ in 0..<8 { run.tick() }
        press(.start)
        run.tick()
        expect(run.phase == .waiting && field.state.text == "One.")
        run.rewind()
        press(.start)
        run.tick()
        expect(run.phase == .waiting && run.replayReady && field.state.text.isEmpty)
        run.nextSentence()
        press(.start)
        field.focused = false
        press(.start)
        run.tick()
        expect(run.phase == .stopped(.focus) && field.state.text.isEmpty)
    }

    func partialSentence() throws {
        for paused in [false, true] {
            let field = RewindField("keep:")
            let run = try field.start("A. Two!", presenter: paused)
            run.tick()
            run.tick()
            if paused { run.nextSentence() }
            run.tick()
            run.tick()
            if paused { run.togglePause() }
            expect(field.state.text == "keep:A. T")
            expect(run.phase == (paused ? .paused : .typing))
            run.rewind()
            expect(field.ranges == [NSRange(location: 7, length: 2)])
            expect(field.state == FieldState(text: "keep:A.", selection: NSRange(location: 7, length: 0)))
            expect(field.writes.last == .replaceSelection(""))
            expect(run.phase == .waiting && run.position == 2)
            run.rewind() // Never walk back into the previous sentence.
            run.togglePause()
            run.tick()
            expect(run.phase == .waiting && field.ranges.count == 1 && field.writes.count == 5)
            run.nextSentence()
            for _ in 0..<5 { run.tick() }
            expect(run.phase == .completed && field.state.text == "keep:A. Two!")
        }
    }

    func secondSentence() throws {
        let prefix = "👨‍👩‍👧‍👦 ", suffix = " e\u{301}🌙"
        let first = "Sí.", second = "\n\n\t  e\u{301}👩🏽‍💻!"
        let field = RewindField(prefix + suffix, selection: NSRange(location: prefix.utf16.count, length: 0))
        let run = try field.start(first + "\r\n\r\n\t  e\u{301}👩🏽‍💻! Last.")
        for _ in first { run.tick() }
        let checkpoint = field.state
        run.nextSentence()
        for _ in second { run.tick() }
        let before = field.state
        expect(run.phase == .waiting && before.text == prefix + first + second + suffix)
        run.rewind()
        expect(field.ranges == [NSRange(location: (prefix + first).utf16.count, length: second.utf16.count)])
        expect(field.state == checkpoint)
        expect(run.phase == .waiting && run.position == first.count)
        run.nextSentence()
        for _ in second { run.tick() }
        expect(run.phase == .waiting && field.state == before)
    }

    func wholeValue() throws {
        let field = RewindField(replace: false)
        let run = try field.start("A! B. C")
        run.tick()
        run.tick()
        run.rewind()
        expect(run.phase == .waiting && run.position == 0 && field.writes.last == .setValue(""))
        run.nextSentence()
        run.tick()
        run.tick()
        run.nextSentence()
        for _ in " B." { run.tick() }
        run.rewind()
        expect(run.phase == .waiting && run.position == 2)
        expect(field.ranges.isEmpty && field.writes.last == .setValue("A!"))
        expect(field.state == FieldState(text: "A!", selection: NSRange(location: 2, length: 0)))
    }

    func unavailable() throws {
        let original = RewindField("old!", selection: NSRange(location: 0, length: 3))
        let replaced = try original.start("A. B")
        replaced.tick()
        replaced.tick()
        replaced.rewind()
        expect(original.ranges.isEmpty && original.writes.count == 2 && original.state.text == "A.!")
        for cancelled in [false, true] {
            let field = RewindField()
            let run = try field.start("AB")
            run.tick()
            if cancelled { run.cancel() } else { run.tick() }
            let before = field.state
            run.rewind()
            expect(field.ranges.isEmpty && field.state == before)
            expect(run.phase == (cancelled ? .cancelled : .completed))
        }
    }

    func externalChanges() throws {
        let changedStates: [FieldState?] = [
            FieldState(text: "AX", selection: NSRange(location: 2, length: 0)), // Same-length edit.
            FieldState(text: "AB", selection: NSRange(location: 1, length: 1)), // New selection.
            FieldState(text: "AB", selection: NSRange(location: 0, length: 0)), // Moved caret.
            nil // Identical content, but a different field now has focus.
        ]
        for replace in [true, false] {
            for change in changedStates {
                let field = RewindField(replace: replace)
                let run = try field.start("ABCD")
                run.tick()
                run.tick()
                if let change { field.state = change } else { field.focused = false }
                let before = field.state
                run.rewind()
                expect(run.phase == .stopped(change == nil ? .focus : .fieldChanged))
                expect(field.ranges.isEmpty && field.writes.count == 2 && field.state == before)
            }
        }
    }

    func selectionRaces() throws {
        for effect in [RewindField.SelectionEffect.ignored, .moved, .edited, .lostFocus] {
            let field = RewindField("prefix")
            let run = try field.start("A. B")
            run.tick()
            run.tick()
            field.selectionEffect = effect
            run.rewind()
            expect(field.ranges == [NSRange(location: 6, length: 2)])
            if effect == .ignored {
                expect(run.phase == .rewinding && !run.replayReady)
                for _ in 0..<6 { run.tick() }
                expect(run.phase == .stopped(.editNotObserved) && field.ranges.count == 1)
            } else {
                expect(run.phase == .stopped(effect == .lostFocus ? .focus : .fieldChanged))
            }
            expect(field.writes.count == 2)
        }
    }

    func unverifiedEdits() throws {
        let pending = RewindField()
        let run = try pending.start("ABC")
        run.tick()
        pending.writeEffect = .ignored
        run.tick()
        run.rewind()
        for _ in 0..<8 { run.tick() }
        expect(run.phase == .stopped(.unverified))
        expect(pending.ranges.isEmpty && pending.state.text == "A" && pending.writes.count == 2)

        for effect in [RewindField.WriteEffect.ignored, .rejected] {
            let field = RewindField()
            let session = try field.start("AB")
            session.tick()
            field.writeEffect = effect
            session.rewind()
            for _ in 0..<8 { session.tick() }
            expect(session.phase == .stopped(effect == .rejected ? .rejected : .editNotObserved))
            expect(field.writes == [.replaceSelection("A"), .replaceSelection("")])
            expect(field.state.text == "A")
        }
    }

    func delayedRewindAndReplay() throws {
        for wholeValue in [false, true] {
            let field = RewindField(wholeValue ? "" : "keep:", wholeValue: wholeValue)
            let checkpoint = field.state
            let run = try field.start("A. B")
            run.tick()
            run.tick()
            expect(run.phase == .waiting)
            let typed = field.state
            field.selectionEffect = .ignored
            field.writeEffect = .ignored
            run.rewind()
            if !wholeValue {
                run.tick()
                run.nextSentence()
                run.rewind()
                expect(run.phase == .rewinding && field.writes.count == 2)
                expect(field.ranges == [NSRange(location: 5, length: 2)])
                field.state = FieldState(text: typed.text, selection: NSRange(location: 5, length: 2))
                run.tick()
            }
            let writes: [LiteralEdit] = wholeValue ? [.setValue("A"), .setValue("A."), .setValue("")]
                : [.replaceSelection("A"), .replaceSelection("."), .replaceSelection("")]
            for _ in 0..<(3) {
                run.rewind()
                run.togglePause()
                run.nextSentence()
                run.tick()
                expect(run.phase == .rewinding && !run.replayReady && run.position == 2)
                expect(run.nextDelay(settings: .defaults) == 0.04)
                expect(field.writes == writes && field.ranges.count == (wholeValue ? 0 : 1))
            }
            field.state = checkpoint
            field.writeEffect = .normal
            run.tick()
            run.tick()
            expect(run.phase == .waiting && run.replayReady && run.position == 0 && field.writes == writes)
            run.nextSentence()
            run.tick()
            run.tick()
            expect(run.phase == .waiting && !run.replayReady && field.state == typed)
            expect(field.writes == writes + writes.prefix(2))
        }
    }

    func interruptedRewind() throws {
        for selecting in [true, false] {
            for terminal in [TypingSession.Phase.cancelled, .stopped(.focus), .stopped(.editNotObserved),
                             .stopped(.writeUncertain)] {
                let field = RewindField(wholeValue: !selecting)
                let run = try field.start("AB")
                run.tick()
                field.selectionEffect = .ignored
                field.writeEffect = .ignored
                run.rewind()
                expect(run.phase == .rewinding && !run.replayReady)
                if terminal == .cancelled { run.cancel() }
                if terminal == .stopped(.focus) { run.lostFocus() }
                if terminal == .stopped(.writeUncertain) { field.readable = false }
                for _ in 0..<14 { run.tick() }
                expect(run.phase == terminal && !run.replayReady)
                // The target eventually applies the previous request. No new edit is authorized.
                field.readable = true
                field.state = FieldState(text: selecting ? "A" : "", selection: NSRange(location: 0, length: selecting ? 1 : 0))
                field.writeEffect = .normal
                run.nextSentence()
                run.rewind()
                run.tick()
                expect(run.phase == terminal && !run.replayReady && run.position == 1)
                expect(field.writes == (selecting ? [.replaceSelection("A")] : [.setValue("A"), .setValue("")]))
                expect(field.ranges.count == (selecting ? 1 : 0))
            }
        }
    }

    func pendingRewindGuards() throws {
        for selecting in [true, false] {
            for change in [FieldState(text: "AX", selection: NSRange(location: 2, length: 0)),
                           FieldState(text: "AB", selection: NSRange(location: 1, length: 0)),
                           FieldState(text: "AB", selection: NSRange(location: 0, length: 1)), nil] {
                let field = RewindField()
                let run = try field.start("ABC")
                run.tick()
                run.tick()
                if selecting { field.selectionEffect = .ignored }
                field.writeEffect = .ignored
                run.rewind()
                expect(run.phase == .rewinding)
                if let change { field.state = change } else { field.focused = false }
                run.tick()
                let reason: StopReason = change == nil ? .focus : (selecting ? .fieldChanged : .unverified)
                expect(run.phase == .stopped(reason) && !run.replayReady)
                expect(field.writes.count == (selecting ? 2 : 3) && field.ranges.count == 1)
            }
        }
    }

    func wrongCheckpointAfterRemoval() throws {
        let original = "\u{212B}"
        for wholeValue in [true, false] {
            for normalized in [false, true] {
                let field = RewindField(wholeValue: wholeValue)
                let run = try field.start(original + ". BC")
                run.tick()
                run.tick()
                let checkpoint = field.state
                run.nextSentence()
                run.tick()
                run.tick()
                field.writeEffect = .ignored
                run.rewind()
                expect(run.phase == .rewinding && field.writes.count == 5)
                field.state = normalized
                    ? FieldState(text: "\u{00C5}.", selection: checkpoint.selection)
                    : FieldState(text: checkpoint.text, selection: NSRange(location: 1, length: 0))
                expect(field.state.text == checkpoint.text && field.state != checkpoint)
                run.tick()
                run.nextSentence()
                run.tick()
                expect(run.phase == .stopped(normalized ? .unverified : .caretUnverified))
                expect(!run.replayReady && field.writes.count == 5 && run.position == 4)
            }
        }
    }

    func errorAfterMutation() throws {
        for status in [AXError.cannotComplete, .failure, .notImplemented, .invalidUIElement] {
            expect(throws: StopReason.writeUncertain) { try AccessibilityTarget.requireWriteSuccess(status) }
        }
        expect(throws: StopReason.rejected) { try AccessibilityTarget.requireWriteSuccess(.attributeUnsupported) }
        for wholeValue in [false, true] {
            for rewind in [false, true] {
                let field = RewindField(wholeValue: wholeValue)
                let run = try field.start("A\nB")
                run.tick()
                field.editReply = .cannotComplete
                if rewind { run.rewind() } else { run.tick() }
                expect(field.state.text == (rewind ? "" : "A\n"))
                expect(run.phase == .stopped(.writeUncertain) && run.position == 1)
                run.togglePause()
                run.nextSentence()
                run.rewind()
                for _ in 0..<15 { run.tick() }
                expect(run.phase == .stopped(.writeUncertain) && !run.replayReady)
                let edits: [LiteralEdit] = wholeValue ? [.setValue("A"), .setValue(rewind ? "" : "A\n")]
                    : [.replaceSelection("A"), .replaceSelection(rewind ? "" : "\n")]
                expect(field.writes == edits)
            }
        }
        let field = RewindField("keep:")
        let run = try field.start("AB")
        run.tick()
        field.selectionReply = .cannotComplete
        run.rewind()
        run.tick()
        expect(run.phase == .stopped(.writeUncertain) && !run.replayReady)
        expect(field.state == FieldState(text: "keep:A", selection: NSRange(location: 5, length: 1)))
        expect(field.writes == [.replaceSelection("A")] && field.ranges.count == 1)
    }
}
