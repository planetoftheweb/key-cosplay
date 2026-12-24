import AppKit

/// An offline composer. Control actions are deliberately different from text
/// insertion. A Return command would submit, and a Tab would leave the field.
private final class Composer: NSTextView {
    var wouldSend = 0
    var wouldNavigate = 0
    override func insertNewline(_ sender: Any?) { wouldSend += 1 }
    override func insertTab(_ sender: Any?) { wouldNavigate += 1 }
}

/// Exercise AppKit's real Accessibility setters inside this process. No other
/// application's UI, keyboard, TCC permissions or general clipboard is used.
private final class ComposerTarget: LiteralTarget {
    let view: Composer
    let capabilities: FieldCapabilities
    var beforeWrite: (() -> Void)?

    init(view: Composer, selectionSetter: Bool) {
        self.view = view
        capabilities = FieldCapabilities(multiline: true, replaceSelection: selectionSetter, setValue: true)
    }

    init(view: Composer, capabilities: FieldCapabilities) {
        self.view = view
        self.capabilities = capabilities
    }

    func checkedState() throws -> FieldState {
        guard let text = view.accessibilityValue() else { throw StopReason.unreadable }
        return FieldState(text: text, selection: view.accessibilitySelectedTextRange())
    }

    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws {
        guard try checkedState() == state else { throw StopReason.fieldChanged }
        view.setAccessibilitySelectedTextRange(range)
    }

    func insert(_ edit: LiteralEdit, expecting state: FieldState) throws {
        beforeWrite?()
        try requireWriteState(state)
        switch edit {
        case .replaceSelection(let literal): view.setAccessibilitySelectedText(literal)
        case .setValue(let prefix): view.setAccessibilityValue(prefix)
        }
    }
}

struct AppKitTests {
    func browserValueReplay() throws {
        let view = Composer(frame: NSRect(x: 0, y: 0, width: 440, height: 160))
        view.isRichText = false
        let capabilities = AccessibilityTarget.fieldCapabilities(
            bundleID: "com.brave.Browser", role: kAXTextAreaRole, multiline: true,
            replaceSelection: true, setValue: true)
        let target = ComposerTarget(view: view, capabilities: capabilities)
        let run = try TypingSession(snapshot: "A.\r\n\r\n\t👩🏽‍💻B", presenter: true, target: target)
        run.tick()
        run.tick()
        expect(run.phase == .waiting && view.string == "A.")
        run.nextSentence()
        for _ in 0..<4 { run.tick() }
        expect(view.string == "A.\n\n\t👩🏽‍💻")
        run.rewind()
        expect(run.replayReady && view.string == "A.")
        run.nextSentence()
        for _ in 0..<5 { run.tick() }
        expect(run.phase == .completed && view.string == "A.\n\n\t👩🏽‍💻B")
        expect(view.wouldSend == 0 && view.wouldNavigate == 0)
    }

    func noSubmitOrNavigation() throws {
        _ = NSApplication.shared
        let control = Composer(frame: .zero)
        control.insertNewline(nil)
        control.insertTab(nil)
        expect(control.wouldSend == 1 && control.wouldNavigate == 1)

        let clip = "\t  let s = \"🧑🏽‍💻 e\u{301} $&{}\\\"\r\n\r\n\t\tprint(s)  \r\n"
        let expected = clip.replacingOccurrences(of: "\r\n", with: "\n")
        for selectionSetter in [true, false] {
            let composer = Composer(frame: NSRect(x: 0, y: 0, width: 480, height: 150))
            composer.isRichText = false
            let target = ComposerTarget(view: composer, selectionSetter: selectionSetter)
            let run = try TypingSession(snapshot: clip, presenter: false, target: target)
            for _ in 0..<(expected.count + 5) { run.tick() }
            expect(run.phase == .completed)
            expect(composer.string.utf8.elementsEqual(expected.utf8))
            expect(composer.selectedRange() == NSRange(location: expected.utf16.count, length: 0))
            expect(composer.wouldSend == 0)
            expect(composer.wouldNavigate == 0)
        }
    }

    func caretOrSelectionMovedInOriginalView() throws {
        _ = NSApplication.shared
        for selectionSetter in [true, false] {
            for moved in [NSRange(location: 1, length: 0), NSRange(location: 0, length: 2)] {
                let composer = Composer(frame: NSRect(x: 0, y: 0, width: 480, height: 150))
                let target = ComposerTarget(view: composer, selectionSetter: selectionSetter)
                let run = try TypingSession(snapshot: "abcDEF", presenter: false, target: target)
                for _ in 0..<3 { run.tick() }
                expect(composer.string == "abc")
                composer.setSelectedRange(moved)
                run.tick()
                expect(run.phase == .stopped(.fieldChanged))
                run.nextSentence()
                run.tick()
                expect(composer.string == "abc")
                expect(composer.selectedRange() == moved)
                expect(run.position == 3)
            }
        }
    }

    func inaccessibleOrMultipleSelectionsAreRefused() throws {
        var range = CFRange(location: 3, length: 0)
        let caret = AXValueCreate(.cfRange, &range)!
        let decoded = try AccessibilityTarget.decodeSelection(caret, multiple: [caret] as CFArray)
        expect(decoded == NSRange(location: 3, length: 0))
        expect(throws: StopReason.selection) {
            try AccessibilityTarget.decodeSelection(nil, multiple: nil)
        }
        expect(throws: StopReason.selection) {
            try AccessibilityTarget.decodeSelection("unknown" as CFString, multiple: nil)
        }
        expect(throws: StopReason.selection) {
            try AccessibilityTarget.decodeSelection(caret, multiple: [caret, caret] as CFArray)
        }
        let after = FieldState(text: "ABC", selection: decoded)
        range.location = 2
        let old = AXValueCreate(.cfRange, &range)!
        expect(throws: .conflictingSelection) {
            try AccessibilityTarget.decodeState(text: "ABC", selected: caret, multiple: [old] as CFArray,
                                                allowMissingCaretAfter: after)
        }
        for ranges in [[], [caret], [caret, old]] {
            expect(throws: .selection) {
                try AccessibilityTarget.decodeState(text: "ABC", selected: nil, multiple: ranges as CFArray,
                                                    allowMissingCaretAfter: after)
            }
        }
        expect(throws: .missingCaret) {
            try AccessibilityTarget.decodeState(text: "ABC", selected: nil, multiple: nil)
        }
    }

    func rewindAppKit() throws {
        let view = Composer(frame: NSRect(x: 0, y: 0, width: 440, height: 160))
        view.isRichText = false
        view.string = "keep [] end"
        view.setSelectedRange(NSRange(location: 6, length: 0))
        let target = ComposerTarget(view: view, selectionSetter: true)
        let clip = "Hello.\n\n\t👋🏽 Next!"
        let run = try TypingSession(snapshot: clip, presenter: true, target: target)
        for _ in 0..<6 { run.tick() }
        run.nextSentence()
        for _ in 0..<4 { run.tick() }
        expect(view.string == "keep [Hello.\n\n\t👋🏽] end")
        run.rewind()
        expect(run.replayReady && view.string == "keep [Hello.] end")
        run.nextSentence()
        for _ in 0..<15 { run.tick() }
        expect(run.phase == .completed && view.string == "keep [" + clip + "] end")
        expect(view.wouldSend == 0 && view.wouldNavigate == 0)
    }

    func sameLengthEditBeforeWrite() throws {
        for replace in [true, false] {
            for rewind in [true, false] {
                let view = Composer(frame: NSRect(x: 0, y: 0, width: 440, height: 160))
                view.isRichText = false
                let target = ComposerTarget(view: view, selectionSetter: replace)
                let run = try TypingSession(snapshot: "ABC", presenter: false, target: target)
                run.tick()
                run.tick()
                let range = rewind && replace ? NSRange(location: 0, length: 2)
                                              : NSRange(location: 2, length: 0)
                // Simulate an external edit after all session checks, even
                // the readback of the selection made for a rewind.
                target.beforeWrite = {
                    expect(view.string == "AB" && view.selectedRange() == range)
                    view.string = "AX"
                    view.setSelectedRange(range)
                }
                if rewind { run.rewind() } else { run.tick() }
                expect(run.phase == .stopped(.fieldChanged))
                expect(run.position == 2 && !run.replayReady)
                expect(view.string == "AX" && view.selectedRange() == range)
                expect(view.wouldSend == 0 && view.wouldNavigate == 0)
            }
        }
    }

    func shortcutsAreDistinct() {
        let keys = TyperAction.allCases.map(\.shortcut)
        expect(keys == ["⌃⌥⌘V", "⌃⌥⌘P", "⌃⌥⌘N", "⌃⌥⌘X", "⌃⌥⌘←"])
        expect(TyperAction.nextArrowShortcut == "⌃⌥⌘→")
        expect(Set(keys + [TyperAction.nextArrowShortcut]).count == keys.count + 1)
        expect(!keys.contains("⌥⌘T"))
    }

    func clipboardSnapshotAndRaces() throws {
        final class Board: ClipboardReading {
            var item: NSPasteboardItem? { didSet { changeCount += 1 } }
            var changeCount = 0
            var reads = 0
            var changeDuringRead = false
            func string(forType type: NSPasteboard.PasteboardType) -> String? {
                expect(type == .string)
                reads += 1
                if changeDuringRead { changeCount += 1 }
                return item?.string(forType: type)
            }
        }
        let board = Board()
        expect(throws: StopReason.noText) { try ClipboardSnapshot.read(board, version: 0) }
        let custom = NSPasteboard.PasteboardType("local.skydive.clipboardtyper.test")
        let payload = Data([1, 2, 3])
        let item = NSPasteboardItem()
        expect(item.setString("A\n\nB\t👋🏻", forType: .string))
        expect(item.setData(payload, forType: custom))
        board.item = item
        expect(throws: StopReason.clipboardChanged) { try ClipboardSnapshot.read(board, version: 0) }
        board.changeDuringRead = true
        expect(throws: StopReason.clipboardChanged) {
            try ClipboardSnapshot.read(board, version: board.changeCount)
        }
        board.changeDuringRead = false
        let reads = board.reads
        let version = board.changeCount
        let snapshot = try ClipboardSnapshot.read(board, version: version)
        expect(board.changeCount == version && board.item?.data(forType: custom) == payload)
        expect(board.item?.string(forType: .string) == "A\n\nB\t👋🏻")
        let composer = Composer(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let target = ComposerTarget(view: composer, selectionSetter: true)
        let run = try TypingSession(snapshot: snapshot, presenter: false, target: target)
        run.tick()
        let second = NSPasteboardItem()
        expect(second.setString("New copy", forType: .string))
        board.item = second
        for _ in 0..<10 { run.tick() }
        expect(run.phase == .completed)
        expect(composer.string == "A\n\nB\t👋🏻")
        expect(board.item?.string(forType: .string) == "New copy" && board.reads == reads + 1)
        expect(item.data(forType: custom) == payload)
    }

    /// Requires a macOS session with a working pasteboard service. Use a
    /// unique private board throughout, never the user's general clipboard.
    func privatePasteboardIntegration() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        precondition(board.name != .general)
        defer { board.releaseGlobally() }
        expect(throws: StopReason.noText) {
            try ClipboardSnapshot.read(board, version: board.changeCount)
        }
        let custom = NSPasteboard.PasteboardType("local.skydive.clipboardtyper.test")
        let payload = Data([1, 2, 3])
        board.declareTypes([.string, custom], owner: nil)
        let wroteString = board.setString("A\n\nB\t👋🏻", forType: .string)
        let wrotePayload = board.setData(payload, forType: custom)
        if !wroteString || !wrotePayload {
            print("  Private pasteboard setup failed. setString=\(wroteString), setData=\(wrotePayload), changeCount=\(board.changeCount)")
        }
        expect(wroteString)
        expect(wrotePayload)
        let change = board.changeCount
        let snapshot = try ClipboardSnapshot.read(board, version: change)
        expect(board.changeCount == change && board.data(forType: custom) == payload)
        expect(board.string(forType: .string) == "A\n\nB\t👋🏻")
        let composer = Composer(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let target = ComposerTarget(view: composer, selectionSetter: true)
        let run = try TypingSession(snapshot: snapshot, presenter: false, target: target)
        run.tick()
        board.clearContents()
        expect(board.setString("New copy", forType: .string))
        let laterVersion = board.changeCount
        for _ in 0..<10 { run.tick() }
        expect(run.phase == .completed)
        expect(composer.string == "A\n\nB\t👋🏻")
        expect(board.string(forType: .string) == "New copy" && board.changeCount == laterVersion)
    }
}
