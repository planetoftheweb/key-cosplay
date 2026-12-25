import Foundation

/// Behaves the way Chromium was measured to: typing is asynchronous, trailing
/// spaces read back as nonbreaking, blank lines collapse, the reported caret
/// falls one short per line and a placeholder looks like text.
private final class Page: LiteralTarget {
    let capabilities = FieldCapabilities(multiline: true, replaceSelection: true, setValue: true, keyboard: true)
    let original = FocusIdentity(pid: 7, window: 1, field: 11)
    lazy var focus = original
    var text: String
    var selection: NSRange
    var placeholder = ""
    var keys = [LiteralEdit]()
    var landing = true
    var stuckCaret: NSRange?

    init(_ text: String = "", at selection: NSRange? = nil) {
        self.text = text
        self.selection = selection ?? NSRange(location: text.utf16.count, length: 0)
    }

    func checkedState() throws -> FieldState {
        try original.requireMatch(focus)
        if text.isEmpty { return FieldState(text: placeholder + "\n", selection: NSRange(location: 0, length: 0)) }
        var shown = text.replacingOccurrences(of: "\n\n", with: "\n")
        if shown.hasSuffix(" ") { shown = shown.dropLast() + "\u{00A0}" }
        let lines = String(decoding: text.utf16.prefix(selection.location), as: UTF16.self).filter(\.isNewline).count
        let caret = NSRange(location: selection.location - lines, length: selection.length)
        return FieldState(text: shown, selection: stuckCaret ?? caret)
    }

    func insert(_ edit: LiteralEdit, expecting state: FieldState) throws {
        try requireWriteState(state)
        keys.append(edit)
        guard landing else { return }
        switch edit {
        case .type(let literal): put(literal)
        case .deleteSelection: put("")
        default: expect(false) // Neither Chromium setter may ever be used.
        }
    }

    func put(_ literal: String) {
        let old = FieldState(text: text, selection: selection)
        guard let new = try? old.inserting(literal) else { return expect(false) }
        (text, selection) = (new.text, new.selection)
    }

    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws {
        try requireWriteState(state)
        selection = range
    }

    func start(_ clip: String, presenter: Bool = false) throws -> TypingSession {
        try TypingSession(snapshot: clip, presenter: presenter, target: self)
    }
}

struct BrowserTests {
    func fastTyping() throws {
        try checkFastTyping(speed: 900, firstGap: 24.0 / 900)
        // Even when the requested cadence is faster, wait for readback and the idle gap.
        try checkFastTyping(speed: 1800, firstGap: 0.020 + 0.002)
    }

    private func checkFastTyping(speed: Int, firstGap: TimeInterval) throws {
        let timing = TimingSettings(speed: speed, variationPercent: 0)
        let page = Page()
        let clip = "Fast  text\tZ\n\nNext"
        let run = try page.start(clip)
        var now = 0.0
        for _ in 0..<50 where run.phase.active {
            run.tick(at: now)
            let delay = run.nextDelay(settings: timing, sample: 0, now: now)
            if page.keys.count > run.position { expect(delay == 0.020) }
            if run.position == 1 && page.keys.count == 1 { expect(abs(now + delay - firstGap) < 1e-10) }
            now += delay
        }
        expect(run.phase == .completed && page.text.utf8.elementsEqual(clip.utf8))
        expect(page.keys == [.type("Fa"), .type("st"), .type("  "), .type("te"), .type("xt"),
                             .type("\t"), .type("Z"), .type("\n\nN"), .type("ex"), .type("t")])

        let slow = Page()
        slow.landing = false
        let pending = try slow.start("Fast")
        for _ in 0..<5 {
            pending.tick(at: now)
            now += pending.nextDelay(settings: timing, now: now)
        }
        slow.focus = FocusIdentity(pid: 8, window: 1, field: 11)
        pending.tick(at: now)
        expect(pending.phase == .stopped(.focus) && slow.keys == [.type("Fa")])
    }

    func types() throws {
        let page = Page()
        let run = try page.start("Chat")
        run.tick()
        expect(run.position == 0 && page.keys == [.type("Ch")] && run.nextDelay(settings: .defaults) == 0.02)
        run.tick()
        expect(run.position == 1 && page.keys.count == 1)
        for _ in 0..<2 { run.tick() }
        expect(run.phase == .completed && page.keys == [.type("Ch"), .type("at")])

        for clip in ["Two  spaces, café 👩‍💻.\n\nNext para.\nLast; \"done\"?", "a\tb",
                     try String(contentsOfFile: "Tests/Fixtures/Demo.swift", encoding: .utf8)] {
            let page = Page()
            let run = try page.start(clip)
            for _ in 0..<200 { run.tick() }
            let expected = clip.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)
            expect(run.phase == .completed && page.text.utf8.elementsEqual(expected.utf8))
        }
    }

    func lineBreaks() throws {
        func steps(_ clip: String) -> [String] { TypingPlan(clip, keyboard: true).steps.map(\.text) }
        expect(steps("ab\ncd") == ["ab", "\nc", "d"])
        expect(steps("a \r\n\r\nb") == ["a", " ", "\n\nb"])
        expect(steps("a\n\tb") == ["a", "\n\tb"])
        expect(steps("ab\n\n") == ["ab"] && steps("a  ") == ["a", "  "])
        expect(steps("x\t\ty") == ["x", "\t", "\t", "y"])
        // A break followed only by whitespace made ProseMirror press Enter.
        for clip in ["a\n    b", "a\n\n\nb", "a\n\n\tb", "a\n👩‍💻", "a\u{2028}b", "a\n\u{FEFF}b", "a\n\u{200B}b"] {
            let page = Page()
            expect(throws: .lineBreaks) { try page.start(clip) }
            expect(page.keys.isEmpty)
        }
        expect(throws: .noText) { try Page().start("\n\n") }
    }

    func insertionPoints() throws {
        let empty = Page()
        empty.placeholder = "Ask anything"
        let page = Page("ab\n\ncd", at: NSRange(location: 5, length: 0))
        let selected = Page("abcd", at: NSRange(location: 1, length: 2))
        for (page, result) in [(empty, "Hey"), (page, "ab\n\ncHeyd"), (selected, "aHeyd")] {
            let run = try page.start("Hey")
            for _ in 0..<4 { run.tick() }
            expect(run.phase == .completed && page.text == result && page.keys.count == 2)
        }
        let before = FieldState(text: "abab", selection: NSRange(location: 2, length: 0))
        for (text, ok) in [("abXab", true), ("Xabab", false), ("abXXab", false), ("abab", false), ("abYab", false)] {
            let after = FieldState(text: text, selection: NSRange(location: 3, length: 0))
            expect(after.shows("X", typedInto: before) == ok)
        }
    }

    func stops() throws {
        enum Event: CaseIterable { case dropped, stuckCaret, foreign, duplicate, focus, moved, selected, edited, cancel }
        for event in Event.allCases {
            let page = Page()
            let run = try page.start("ABCDEF")
            for _ in 0..<2 { run.tick() }
            expect(run.position == 1)
            page.landing = ![.dropped, .foreign, .duplicate].contains(event)
            var phase = TypingSession.Phase.stopped(.fieldChanged)
            var count = 2
            switch event {
            case .dropped: phase = .stopped(.editNotObserved)
            case .stuckCaret: page.stuckCaret = page.selection; phase = .stopped(.caretUnverified)
            case .foreign, .duplicate:
                run.tick()
                page.put(event == .foreign ? "XY" : "CDCD")
                phase = .stopped(.unverified)
            case .focus:
                page.focus = FocusIdentity(pid: 7, window: 1, field: 12)
                (phase, count) = (.stopped(.focus), 1)
            case .moved: page.selection = NSRange(location: 0, length: 0); count = 1
            case .selected: page.selection = NSRange(location: 0, length: 2); count = 1
            case .edited: page.put("Z"); count = 1
            case .cancel: run.tick(); run.cancel(); phase = .cancelled
            }
            for _ in 0..<60 { run.tick() }
            expect(run.phase == phase && page.keys.count == count)
        }
        // A slow page can take most of a second. The keystroke isn't repeated.
        let slow = Page()
        slow.landing = false
        let run = try slow.start("AB")
        for _ in 0..<45 { run.tick() }
        expect(run.phase == .typing && slow.keys.count == 1)
        slow.put("AB")
        run.tick()
        expect(run.phase == .completed && slow.keys.count == 1)
    }

    func rewind() throws {
        for inFlight in [false, true] {
            let page = Page()
            page.placeholder = "Ask anything"
            let run = try page.start("One. Two. Six", presenter: true)
            for _ in 0..<4 { run.tick() }
            expect(run.phase == .waiting && page.text == "One.")
            run.nextSentence()
            for _ in 0..<(inFlight ? 1 : 2) { run.tick() }
            run.rewind()
            for _ in 0..<5 { run.tick() }
            expect(run.replayReady && page.text == "One." && page.keys.last == .deleteSelection)
            run.nextSentence()
            for _ in 0..<6 { run.tick() }
            expect(run.phase == .waiting && page.text == "One. Two.")
        }
        // Offsets drift below a line break. Refuse to select the wrong text.
        let page = Page()
        let run = try page.start("One.\nTwo. Six", presenter: true)
        for _ in 0..<4 { run.tick() }
        run.nextSentence()
        for _ in 0..<6 { run.tick() }
        let text = page.text
        run.rewind()
        expect(run.phase == .stopped(.rewindUnavailable) && page.text == text)
        expect(!page.keys.contains(.deleteSelection))
    }
}
