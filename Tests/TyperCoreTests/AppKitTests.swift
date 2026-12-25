import AppKit
import Carbon.HIToolbox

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
        case .type, .deleteSelection: expect(false)
        }
    }
}

struct AppKitTests {
    func wholeValueReplay() throws {
        let view = Composer(frame: NSRect(x: 0, y: 0, width: 440, height: 160))
        view.isRichText = false
        let target = ComposerTarget(view: view, selectionSetter: false)
        let run = try TypingSession(snapshot: "A.\r\n\r\n\t👩🏽‍💻B", presenter: true, target: target)
        run.tick()
        run.tick()
        expect(run.phase == .waiting && view.string == "A.")
        run.nextSentence()
        for _ in 0..<2 { run.tick() }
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
                let run = try TypingSession(snapshot: "abcdefGH", presenter: false, target: target)
                for _ in 0..<3 { run.tick() }
                expect(composer.string == "abcdef")
                composer.setSelectedRange(moved)
                run.tick()
                expect(run.phase == .stopped(.fieldChanged))
                run.nextSentence()
                run.tick()
                expect(composer.string == "abcdef")
                expect(composer.selectedRange() == moved)
                expect(run.position == 3)
            }
        }
    }

    func inaccessibleOrMultipleSelectionsAreRefused() throws {
        func strict(_ selected: CFTypeRef?, _ multiple: CFTypeRef?) throws -> NSRange {
            try AccessibilityTarget.decodeReading(text: "ABC", selected: selected, multiple: multiple)
                .checkedState().selection
        }
        var range = CFRange(location: 3, length: 0)
        let caret = AXValueCreate(.cfRange, &range)!
        let decoded = try strict(caret, [caret] as CFArray)
        expect(decoded == NSRange(location: 3, length: 0))
        expect(throws: .missingCaret) { try strict(nil, nil) }
        expect(throws: .selection) { try strict("unknown" as CFString, nil) }
        expect(throws: .selection) { try strict(caret, [caret, caret] as CFArray) }
        expect(throws: .selection) { try strict(caret, ["invalid"] as CFArray) }
        range.location = 2
        let old = AXValueCreate(.cfRange, &range)!
        expect(throws: .conflictingSelection) { try strict(caret, [old] as CFArray) }
        for ranges in [[], [caret], [caret, old]] {
            expect(throws: .selection) { try strict(nil, ranges as CFArray) }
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
        for _ in 0..<2 { run.tick() }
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
                expect(run.position == 1 && !run.replayReady)
                expect(view.string == "AX" && view.selectedRange() == range)
                expect(view.wouldSend == 0 && view.wouldNavigate == 0)
            }
        }
    }

    func focusRoles() throws {
        let sublime = "com.sublimetext.4"
        expect(throws: .sublimeWindow) { try AccessibilityTarget.textRole(kAXWindowRole, bundleID: sublime) }
        expect(throws: .unsupported) { try AccessibilityTarget.textRole(kAXWindowRole, bundleID: nil) }
        expect(throws: .unsupported) { try AccessibilityTarget.textRole(kAXGroupRole, bundleID: sublime) }
        for role in [kAXTextFieldRole, kAXTextAreaRole] {
            let accepted = try AccessibilityTarget.textRole(role, bundleID: sublime)
            expect(accepted == role)
        }
    }

    func rehearsalEditing() {
        _ = NSApplication.shared
        let model = SettingsModel()
        model.pinned.wordPause = 0
        model.presenter = true
        model.timing = TimingSettings(speed: 425)
        let first = SettingsToolPanel(kind: .rehearsal, model: model)
        expect(model.timing == TimingSettings(wordPauseMS: 0) && model.presenter)
        model.timing = TimingSettings(speed: 305, wordPauseMS: 15)
        model.rehearsalDraft = "A second take.\nNext line."
        first.close()
        let reopened = SettingsToolPanel(kind: .rehearsal, model: model)
        defer { reopened.close() }
        expect(model.timing == TimingSettings(speed: 305, wordPauseMS: 15))
        model.resetTiming()
        expect(model.timing == TimingSettings(wordPauseMS: 0) && model.presenter)
        expect(model.rehearsalDraft == "A second take.\nNext line.")
        // Stand in for the local responder. Never touch the general pasteboard.
        final class Editor: NSTextView {
            var pasted = 0
            override func pasteAsPlainText(_ sender: Any?) { pasted += 1 }
        }
        let editor = Editor(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        editor.string = model.rehearsalDraft
        reopened.contentView = editor
        expect(reopened.makeFirstResponder(editor))
        func command(_ key: String, _ code: Int) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                timestamp: 0, windowNumber: reopened.windowNumber, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(code))!
            expect(reopened.performKeyEquivalent(with: event))
        }
        command("a", kVK_ANSI_A)
        expect(editor.selectedRange().length == editor.string.utf16.count)
        command("v", kVK_ANSI_V)
        expect(editor.pasted == 1)
    }

    func startDelivery() {
        // Exercise the Carbon decoder without registering, posting or monitoring any keys.
        let keys = ShortcutBindings()
        var ids: [UInt32: EventHotKeyID] = [:]
        let t = UInt32(kVK_ANSI_T)
        keys.register { code, mask, id in
            var expectedMask = optionKey | cmdKey
            if code == UInt32(kVK_ANSI_P) { expectedMask |= controlKey }
            if code == UInt32(kVK_LeftArrow) || code == UInt32(kVK_RightArrow) { expectedMask |= shiftKey }
            expect(mask == UInt32(expectedMask))
            ids[code] = id
            return code == t ? noErr : OSStatus(eventHotKeyExistsErr)
        }
        expect(ids.count == 5 && keys.available(.start) && !keys.available(.cancel))
        expect(!keys.available(.pause) && !keys.available(.next))
        expect(keys.startStatus.contains("0 received"))
        var received: [ShortcutSlot] = []
        func deliver(_ target: ShortcutBindings, _ id: EventHotKeyID, _ kind: Int) -> OSStatus {
            var event: EventRef?
            let result = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event)
            guard result == noErr, let event else { expect(false); return OSStatus(paramErr) }
            defer { ReleaseEvent(event) }
            var value = id
            expect(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &value) == noErr)
            return target.receive(event) { received.append($0) }
        }
        guard let start = ids[t], let pause = ids[UInt32(kVK_ANSI_P)] else { expect(false); return }
        let foreign = EventHotKeyID(signature: 0, id: start.id)
        for id in [foreign, pause] {
            expect(deliver(keys, id, kEventHotKeyPressed) == OSStatus(eventNotHandledErr))
        }
        expect(deliver(keys, start, kEventRawKeyDown) == OSStatus(eventNotHandledErr))
        expect(received.isEmpty && keys.startPresses == 0)
        for _ in 0..<3 { expect(deliver(keys, start, kEventHotKeyPressed) == noErr) }
        expect(received == [.start] && keys.startPresses == 1 && keys.startStatus.contains("held"))
        expect(deliver(keys, start, kEventHotKeyReleased) == noErr)
        expect(keys.startStatus.contains("1 received"))
        expect(deliver(keys, start, kEventHotKeyPressed) == noErr)
        expect(received == [.start, .start] && keys.startPresses == 2)

        let blocked = ShortcutBindings()
        blocked.register { code, _, _ in code == t ? OSStatus(eventHotKeyExistsErr) : noErr }
        expect(!blocked.available(.start) && blocked.available(.cancel) && blocked.available(.next))
        expect(blocked.startStatus.contains("in use") && blocked.startStatus.contains("Type Clipboard"))
        expect(deliver(blocked, start, kEventHotKeyPressed) == OSStatus(eventNotHandledErr))
        expect(received.count == 2 && blocked.startPresses == 0)

        let alternate = Shortcut(code: UInt32(kVK_ANSI_V), flags: [.control, .option, .command])!
        let conflict = keys.change(.start, to: alternate, attempt: { _, _, _ in OSStatus(eventHotKeyExistsErr) },
                                        remove: { _ in expect(false); return false })
        expect(conflict != nil && keys.shortcuts[.start] == ShortcutSlot.start.standard && keys.available(.start))
        var replacement = EventHotKeyID()
        let error = keys.change(.start, to: alternate, attempt: { code, mask, id in
            expect(code == UInt32(kVK_ANSI_V) && mask == UInt32(controlKey | optionKey | cmdKey))
            replacement = id
            return noErr
        }, remove: { $0 == start.id })
        expect(error == nil && keys.shortcuts[.start] == alternate && keys.startPresses == 0)
        expect(deliver(keys, start, kEventHotKeyPressed) == OSStatus(eventNotHandledErr))
        expect(deliver(keys, replacement, kEventHotKeyPressed) == noErr)
        expect(received.count == 3 && keys.startPresses == 1 && keys.startStatus.contains("Release V"))
        expect(deliver(keys, replacement, kEventHotKeyReleased) == noErr)

        let controls = ShortcutBindings()
        controls.register { code, _, id in ids[code] = id; return noErr }
        received.removeAll()
        for (index, slot) in ShortcutSlot.allCases.enumerated() {
            let code = UInt32(kVK_ANSI_1 + index)
            let choice = Shortcut(code: code, flags: [.control, .shift])!
            let old = ids[slot.standard.code]!
            let result = controls.change(slot, to: choice, attempt: { key, mask, id in
                expect(key == code && mask == UInt32(controlKey | shiftKey))
                ids[key] = id
                return noErr
            }, remove: { $0 == old.id })
            expect(result == nil)
            expect(deliver(controls, old, kEventHotKeyPressed) == OSStatus(eventNotHandledErr))
            expect(deliver(controls, ids[code]!, kEventHotKeyPressed) == noErr)
            expect(deliver(controls, ids[code]!, kEventHotKeyReleased) == noErr)
        }
        expect(received == ShortcutSlot.allCases)
        expect(received.map(\.action) == [.start, .pause, .next, .rewind, .cancel])
        expect(controls.preferred(.next) == controls.shortcuts[.next])
        let before = controls.shortcuts
        var removed: [UInt32] = []
        let rollback = controls.change(.rewind, to: ShortcutSlot.rewind.standard,
            attempt: { _, _, _ in noErr }, remove: { removed.append($0); return removed.count > 1 })
        expect(rollback != nil && removed.count == 2 && controls.shortcuts == before)
    }

    func shortcutsAreDistinct() {
        let keys = ShortcutSlot.allCases.map { $0.standard.label }
        expect(keys == ["⌥⌘T", "⌃⌥⌘P", "⌥⇧⌘→", "⌥⇧⌘←", "⌥⌘."])
        expect(Set(keys).count == 5)
        for code in [kVK_Return, kVK_Tab, kVK_Escape, kVK_ANSI_KeypadEnter] {
            expect(Shortcut(code: UInt32(code), flags: [.command, .option]) == nil)
        }
        expect(Shortcut(code: UInt32(kVK_ANSI_V), flags: .command) == nil)
        expect(Shortcut(code: UInt32(kVK_ANSI_F), flags: .shift) == nil)
        expect(Shortcut(code: UInt32(kVK_LeftArrow), flags: .function) == nil)
        expect(Shortcut(code: UInt32(kVK_F12), flags: .function)?.label == "F12")
        expect(Shortcut(code: UInt32(kVK_ANSI_Slash), flags: [.control, .shift])?.label == "⌃⇧/")
        expect(Shortcut(code: UInt32(kVK_RightArrow), flags: [.option, .function])?.label == "⌥→")
        expect(StatusMenu.helmet.isTemplate && StatusMenu.helmet.size == NSSize(width: 20, height: 18))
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
