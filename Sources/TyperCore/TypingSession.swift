import Foundation

/// Accessibility reports NSRange in UTF-16 units. Swift String equality is too
/// forgiving here: it considers canonically equivalent spellings identical.
struct FieldState: Equatable {
    static let maximumBytes = 1024 * 1024
    let text: String
    let selection: NSRange

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selection == rhs.selection && lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    func inserting(_ literal: String) throws -> Self {
        guard selection.location >= 0, selection.length >= 0,
              selection.location <= text.utf16.count,
              selection.length <= text.utf16.count - selection.location,
              let range = Range(selection, in: text),
              NSRange(range, in: text) == selection,
              range.lowerBound.samePosition(in: text) != nil,
              range.upperBound.samePosition(in: text) != nil else { throw StopReason.selection }
        return Self(
            text: text.replacingCharacters(in: range, with: literal),
            selection: NSRange(location: selection.location + literal.utf16.count, length: 0)
        )
    }

    /// Browsers report the right letters but not always the right whitespace.
    /// A space can read back as a nonbreaking space, a blank line can vanish
    /// and the caret can be one short for each line above it.
    private static func visible<S: StringProtocol>(_ text: S) -> [Unicode.Scalar] {
        text.unicodeScalars.filter { !$0.properties.isWhitespace && $0 != "\u{200B}" && $0 != "\u{FEFF}" }
    }

    func looksLike(_ other: Self) -> Bool {
        selection == other.selection && sameLetters(as: other)
    }

    func sameLetters(as other: Self) -> Bool {
        Self.visible(text) == Self.visible(other.text)
    }

    /// True if this is `before` with `literal` typed once at its caret, and
    /// every other visible character unchanged and in order.
    func shows(_ literal: String, typedInto before: Self) -> Bool {
        let old = Self.visible(before.text), typed = Self.visible(literal), now = Self.visible(text)
        // An empty composer can report its placeholder as text. It disappears
        // with the first character, leaving only what was typed.
        if before.selection == NSRange(location: 0, length: 0), now == typed { return true }
        func count(upTo offset: Int) -> Int {
            Self.visible(String(decoding: before.text.utf16.prefix(offset), as: UTF16.self)).count
        }
        let caret = count(upTo: before.selection.location)
        let removed = count(upTo: before.selection.location + before.selection.length) - caret
        guard now.count == old.count - removed + typed.count else { return false }
        let slack = removed > 0 ? 0 : before.text.filter(\.isNewline).count
        return (max(0, caret - slack)...min(old.count - removed, caret + slack)).contains { start in
            now[start..<(start + typed.count)].elementsEqual(typed)
                && now[..<start].elementsEqual(old[..<start])
                && now[(start + typed.count)...].elementsEqual(old[(start + removed)...])
        }
    }
}

/// AX supplies a single range and, optionally, a list containing that same
/// range. Refuse a native field whose two reports disagree.
struct FieldReading {
    let text: String
    let selection: NSRange?
    let listedSelection: NSRange?

    func checkedState() throws -> FieldState {
        guard let selection else {
            throw listedSelection == nil ? StopReason.missingCaret : StopReason.selection
        }
        guard listedSelection == nil || listedSelection == selection else { throw StopReason.conflictingSelection }
        return FieldState(text: text, selection: selection)
    }
}

struct FieldCapabilities {
    let multiline: Bool
    let replaceSelection: Bool
    let setValue: Bool
    /// Chromium reports success for AXSelectedText without inserting, and its
    /// AXValue setter resets the caret and sends the page no input event.
    /// Those fields take text as keyboard input instead.
    var keyboard = false
}

/// There is deliberately no Return, Tab, shortcut, paste or submit operation.
enum LiteralEdit: Equatable {
    case replaceSelection(String)
    case setValue(String)
    /// Text carried by a keyboard event that names no particular key.
    case type(String)
    /// One Backspace. Only valid while a verified, nonempty take is selected.
    case deleteSelection
}

protocol LiteralTarget: AnyObject {
    var capabilities: FieldCapabilities { get }
    func checkedState() throws -> FieldState
    /// Must check the pinned target and exact state immediately before writing.
    func insert(_ edit: LiteralEdit, expecting state: FieldState) throws
    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws
}

extension LiteralTarget {
    func isUnchanged(from expected: FieldState) throws -> Bool {
        let state = try checkedState()
        return capabilities.keyboard ? state.looksLike(expected) : state == expected
    }

    /// A same-length replacement can leave even a nonempty selection untouched.
    /// Re-read the pinned field immediately before each target mutation.
    func requireWriteState(_ expected: FieldState) throws {
        guard try isUnchanged(from: expected) else { throw StopReason.fieldChanged }
    }

    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws {
        throw StopReason.rewindUnavailable
    }
}

enum AppIdentity {
    static let displayName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "Key Cosplay"
}

enum StopReason: Error, Equatable, LocalizedError {
    case permission, noText, clipboardChanged, unsupportedControl, tooLarge
    case noFocusedField, noFocusedWindow, sublimeWindow
    case focus, selection, missingCaret, conflictingSelection, fieldChanged, unreadable, unsupported, secure
    case singleLine, lineBreaks, notWritable, rejected, writeUncertain, unverified, editNotObserved, caretUnverified, rewindUnavailable

    var errorDescription: String? {
        switch self {
        case .permission: return "Enable \(AppIdentity.displayName) in System Settings → Privacy & Security → Accessibility."
        case .noText: return "Copy some plain text first."
        case .clipboardChanged: return "The clipboard changed while reading. Copy the text and try again."
        case .unsupportedControl: return "The clipboard contains an unsupported control character."
        case .tooLarge: return "Try a shorter clip or a smaller document."
        case .noFocusedField: return "No focused field reported. Click a text area and try again."
        case .noFocusedWindow: return "Can’t verify the focused window. Select a window and try again."
        case .focus: return "Focus changed. Check the original field before starting again."
        case .selection: return "Use a single caret or selection in a plain text field."
        case .missingCaret: return "The field didn’t report a caret. Check focus and the draft before restarting."
        case .conflictingSelection: return "The field reported conflicting selections. Check the draft and caret before restarting."
        case .fieldChanged: return "The text or caret changed. Check the field before starting again."
        case .unreadable: return "Can’t verify this field. Try a standard text area."
        case .sublimeWindow: return "Sublime Text reported only a window. Can’t verify the editor or caret. Nothing typed."
        case .unsupported: return "Focus an editable text field or text area first."
        case .secure: return "Typing into password fields is disabled."
        case .singleLine: return "This clip has line breaks. Choose a multiline field."
        case .lineBreaks: return "Nothing was typed. In a browser, indented lines or several blank lines could trigger Send."
        case .notWritable: return "This field can’t insert literal text here. Try an empty text area."
        case .rejected: return "The field rejected the change. Check the draft and selection."
        case .writeUncertain: return "Can’t confirm the change. It may still arrive. Check the draft and selection before restarting."
        case .rewindUnavailable: return "Can’t safely rewind this take. Check the field and selection."
        case .unverified: return "Couldn’t verify the last edit. Wait and check the draft and selection before restarting."
        case .editNotObserved: return "No change seen yet. A late edit is possible. Wait and check the draft and selection before restarting."
        case .caretUnverified: return "The text matched, but the caret or selection didn’t. Check the draft before restarting."
        }
    }
}

/// One session owns one snapshot and one pinned target. The main run loop
/// serializes control actions and ticks. A tick writes at most one group.
final class TypingSession {
    enum Phase: Equatable {
        case typing, paused, waiting, rewinding, cancelled, completed, stopped(StopReason)

        var active: Bool {
            switch self {
            case .typing, .paused, .waiting, .rewinding: return true
            default: return false
            }
        }
    }

    let plan: TypingPlan
    let presenter: Bool
    private let target: LiteralTarget
    private let replaceSelection: Bool
    private var keyboard: Bool { target.capabilities.keyboard }
    private var expected: FieldState
    private var checkpoint: FieldState
    private var segmentStart = 0
    private(set) var replayReady = false
    private struct Pending {
        enum Kind { case insertion, selection, removal }
        let kind: Kind
        let before: FieldState
        let after: FieldState
        var readsLeft: Int
    }
    private var pending: Pending?
    private var rewindRequested = false
    private var stepStartedAt: TimeInterval?
    private(set) var phase: Phase = .typing {
        didSet { if phase != .typing { stepStartedAt = nil } }
    }
    private(set) var position = 0

    init(snapshot: String, presenter: Bool, target: LiteralTarget, initial: FieldState? = nil,
         grouped: Bool = true) throws {
        guard !snapshot.isEmpty else { throw StopReason.noText }
        guard snapshot.utf8.count <= 256 * 1024 else { throw StopReason.tooLarge }
        let caps = target.capabilities
        let plan = TypingPlan(snapshot, grouped: grouped, keyboard: caps.keyboard)
        guard !plan.steps.isEmpty else { throw StopReason.noText }
        for scalar in plan.text.unicodeScalars {
            switch scalar.value {
            case 9: break // Literal horizontal tab
            case 10, 0x2028, 0x2029:
                guard caps.multiline else { throw StopReason.singleLine }
            case 0...31, 127...159: throw StopReason.unsupportedControl
            default: break
            }
        }
        guard plan.keyboardSafe else { throw StopReason.lineBreaks }
        let field = try initial ?? target.checkedState()
        // Check the whole planned edit before touching the field. Only the
        // selected part is replaced, and CRLF has already been normalized.
        guard field.text.utf8.count <= FieldState.maximumBytes else { throw StopReason.tooLarge }
        let remaining = try field.inserting("")
        guard remaining.text.utf8.count + plan.text.utf8.count <= FieldState.maximumBytes
            else { throw StopReason.tooLarge }
        // The setter is fixed for the run, including rewind. Whitespace is
        // existing content. Never try a second setter after an uncertain edit.
        let emptyCaret = field.text.isEmpty && field.selection == NSRange(location: 0, length: 0)
        let canWriteValue = caps.setValue && emptyCaret
        guard caps.keyboard || caps.replaceSelection || canWriteValue else { throw StopReason.notWritable }
        self.plan = plan
        self.presenter = presenter
        self.target = target
        self.replaceSelection = caps.keyboard || caps.replaceSelection
        self.expected = field
        self.checkpoint = field
    }

    func togglePause() {
        switch phase {
        case .typing: phase = .paused
        case .paused: phase = .typing
        default: break // Presenter waits always require an explicit Next.
        }
    }

    func nextSentence() {
        if phase == .waiting {
            // A fresh take owns no characters until its first verified step.
            checkpoint = expected
            segmentStart = position
            replayReady = false
            phase = .typing
        }
    }

    func cancel() {
        if phase.active { phase = .cancelled }
    }

    func lostFocus() {
        if phase.active { phase = .stopped(.focus) }
    }

    /// Rewind only the verified segment inside the pinned field. Never use
    /// Undo, repeated backspaces, or a search for text that might also occur elsewhere.
    func rewind() {
        guard phase.active, phase != .rewinding, !replayReady else { return }
        // A typed group is always briefly in flight. Rewind once it lands.
        if keyboard, pending?.kind == .insertion {
            rewindRequested = true
            return
        }
        do {
            guard pending == nil else { throw StopReason.unverified }
            guard position > segmentStart, checkpoint.selection.length == 0,
                  expected.selection.length == 0 else { throw StopReason.rewindUnavailable }
            guard try target.isUnchanged(from: expected) else { throw StopReason.fieldChanged }
            let typed = plan.steps[segmentStart..<position].map(\.text).joined()
            let owned = NSRange(location: checkpoint.selection.location, length: typed.utf16.count)
            let selected = FieldState(text: expected.text, selection: owned)
            // Prove both directions, including exact Unicode boundaries and
            // unchanged text on each side of the range.
            guard owned.length > 0, keyboard ? ownsTake(typed, in: owned)
                    : try checkpoint.inserting(typed) == expected && selected.inserting("") == checkpoint
            else { throw StopReason.rewindUnavailable }
            guard phase.active else { return }
            phase = .rewinding
            if replaceSelection {
                try target.selectForRewind(owned, expecting: expected)
                try observe(.selection, from: expected, to: selected)
            } else {
                // Only possible for a field which was empty at session start.
                guard try target.checkedState() == expected else { throw StopReason.fieldChanged }
                try removeTake(from: expected)
            }
        } catch {
            stop(error)
        }
    }

    /// Browser offsets can drift after a line break. Only select a take when
    /// the reported range contains exactly the text that was typed.
    private func ownsTake(_ typed: String, in range: NSRange) -> Bool {
        guard expected.selection.location == NSMaxRange(range),
              let span = Range(range, in: expected.text) else { return false }
        let found = expected.text[span].replacingOccurrences(of: "\u{00A0}", with: " ")
        return found.utf8.elementsEqual(typed.replacingOccurrences(of: "\u{00A0}", with: " ").utf8)
            && expected.shows(typed, typedInto: checkpoint)
    }

    private func removeTake(from before: FieldState) throws {
        guard phase == .rewinding else { return }
        let edit: LiteralEdit = keyboard ? .deleteSelection
            : replaceSelection ? .replaceSelection("") : .setValue(checkpoint.text)
        try target.insert(edit, expecting: before)
        try observe(.removal, from: before, to: checkpoint)
    }

    func tick(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard phase.active else { return }
        if phase == .typing && pending == nil { stepStartedAt = now }
        do {
            if pending != nil {
                try verify()
                return
            }
            // During typing insert() checks the field at the write boundary.
            // Paused and waiting sessions still check for external edits.
            guard phase == .typing else {
                guard try target.isUnchanged(from: expected) else { throw StopReason.fieldChanged }
                return
            }
            let literal = plan.steps[position].text
            if keyboard {
                try target.insert(.type(literal), expecting: expected)
                try observe(.insertion, from: expected, to: expected)
                return
            }
            let result = try expected.inserting(literal)
            let edit: LiteralEdit = replaceSelection ? .replaceSelection(literal) : .setValue(result.text)
            try target.insert(edit, expecting: expected)
            try observe(.insertion, from: expected, to: result)
        } catch {
            stop(error)
        }
    }

    private func stop(_ error: Error) {
        guard phase.active else { return }
        let reason = error as? StopReason ?? .unreadable
        phase = .stopped(pending != nil && reason == .unreadable ? .writeUncertain : reason)
    }

    /// A setter is issued once. Further ticks only read until verified.
    private func observe(_ kind: Pending.Kind, from before: FieldState, to after: FieldState) throws {
        guard phase.active else { return }
        // A keyboard event is only queued here. The next tick looks for it.
        pending = Pending(kind: kind, before: before, after: after, readsLeft: keyboard ? 50 : 5)
        if !keyboard { try verify() }
    }

    private func verify() throws {
        guard phase.active, var change = pending else { return }
        let observed: FieldState
        do {
            observed = try target.checkedState()
        } catch StopReason.missingCaret where keyboard && change.readsLeft > 0 {
            change.readsLeft -= 1
            pending = change
            return
        }
        guard phase.active else { return }
        guard confirms(observed, change) else {
            guard change.readsLeft > 0, keyboard || observed == change.before else {
                if observed == change.before { throw StopReason.editNotObserved }
                if change.kind == .selection { throw StopReason.fieldChanged }
                let landed = keyboard && change.kind == .insertion
                    ? observed.shows(plan.steps[position].text, typedInto: change.before)
                    : observed.text.utf8.elementsEqual(change.after.text.utf8)
                throw landed ? StopReason.caretUnverified : StopReason.unverified
            }
            change.readsLeft -= 1
            pending = change
            return
        }
        pending = nil
        switch change.kind {
        case .selection:
            // The target checks this exact selection and text again at the
            // deletion boundary. No other readback can authorize a deletion.
            try removeTake(from: change.after)
            return
        case .removal:
            expected = observed
            position = segmentStart
            replayReady = true
            phase = .waiting
            return
        case .insertion: break
        }
        if position > 0, plan.steps[position - 1].pauseAfter {
            checkpoint = expected
            segmentStart = position
        }
        expected = observed
        let boundary = plan.steps[position].pauseAfter
        position += 1
        if position == plan.steps.count {
            phase = .completed
        } else if presenter && boundary {
            phase = .waiting
        }
        if rewindRequested {
            rewindRequested = false
            rewind()
        }
    }

    /// Browser text and caret come from the page, not from a prediction. The
    /// caret must be collapsed and must have moved past the typed group.
    private func confirms(_ observed: FieldState, _ change: Pending) -> Bool {
        guard keyboard else { return observed == change.after }
        guard change.kind == .insertion else { return observed.looksLike(change.after) }
        return observed.selection.length == 0 && observed.selection != change.before.selection
            && observed.shows(plan.steps[position].text, typedInto: change.before)
    }

    func nextDelay(settings: TimingSettings, sample: Double = .random(in: -1...1),
                   now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        if pending != nil { return keyboard ? 0.02 : 0.04 }
        if phase != .typing { return 0.20 }
        return settings.delay(in: plan.steps, before: position,
                              sample: sample, elapsed: now - (stepStartedAt ?? now))
    }
}
