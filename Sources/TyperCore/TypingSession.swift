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
}

struct FieldCapabilities {
    let multiline: Bool
    let replaceSelection: Bool
    let setValue: Bool
    var preferValueWhenEmpty = false
}

/// There is deliberately no key code, shortcut, paste or submit operation.
enum LiteralEdit: Equatable {
    case replaceSelection(String)
    case setValue(String)
}

protocol LiteralTarget: AnyObject {
    var capabilities: FieldCapabilities { get }
    func checkedState() throws -> FieldState
    /// Nil means the exact result text was present but neither selection
    /// attribute was available. It never authorizes an edit.
    func insertionReadback(expecting result: FieldState) throws -> FieldState?
    func insert(_ edit: LiteralEdit, expecting state: FieldState) throws
    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws
}

extension LiteralTarget {
    func insertionReadback(expecting result: FieldState) throws -> FieldState? {
        try checkedState()
    }

    /// A same-length replacement can leave even a nonempty selection untouched.
    /// Re-read the pinned field immediately before each target mutation.
    func requireWriteState(_ expected: FieldState) throws {
        guard try checkedState() == expected else { throw StopReason.fieldChanged }
    }

    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws {
        throw StopReason.rewindUnavailable
    }
}

enum StopReason: Error, Equatable, LocalizedError {
    case permission, noText, clipboardChanged, unsupportedControl, tooLarge
    case noFocusedField, noFocusedWindow, bravePrepared, braveWaiting, preparationEnded
    case focus, selection, missingCaret, conflictingSelection, fieldChanged, unreadable, unsupported, secure
    case singleLine, notWritable, rejected, writeUncertain, unverified, editNotObserved, caretUnverified, rewindUnavailable

    var errorDescription: String? {
        switch self {
        case .permission: return "Enable Key Cosplay in System Settings → Privacy & Security → Accessibility."
        case .noText: return "Copy some plain text first."
        case .clipboardChanged: return "The clipboard changed while reading. Copy the text and try again."
        case .unsupportedControl: return "The clipboard contains an unsupported control character."
        case .tooLarge: return "Try a shorter clip or a smaller document."
        case .noFocusedField: return "No focused field reported. Click a text area and try again."
        case .noFocusedWindow: return "Can’t verify the focused window. Select a window and try again."
        case .bravePrepared: return "Brave’s text fields were hidden. Check the caret and start again within 20 seconds."
        case .braveWaiting: return "Brave still reports no field. Wait a moment, click the text area and start again."
        case .preparationEnded: return "Brave preparation ended. Check the field and caret before starting again."
        case .focus: return "Focus changed. Check the original field before starting again."
        case .selection: return "Use a single caret or selection in a plain text field."
        case .missingCaret: return "The field didn’t report a caret. Check focus and the draft before restarting."
        case .conflictingSelection: return "The field reported conflicting selections. Check the draft and caret before restarting."
        case .fieldChanged: return "The text or caret changed. Check the field before starting again."
        case .unreadable: return "Can’t verify this field. Try a standard text area."
        case .unsupported: return "Focus an editable text field or text area first."
        case .secure: return "Typing into password fields is disabled."
        case .singleLine: return "This clip has line breaks. Choose a multiline field."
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
/// serializes control actions and ticks. A tick writes at most one grapheme.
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
    private var usesBraveValue: Bool { !replaceSelection && target.capabilities.preferValueWhenEmpty }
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
        var awaitingCaret = false
    }
    private var pending: Pending?
    private var stepStartedAt: TimeInterval?
    private(set) var phase: Phase = .typing {
        didSet { if phase != .typing { stepStartedAt = nil } }
    }
    private(set) var position = 0

    init(snapshot: String, presenter: Bool, target: LiteralTarget, initial: FieldState? = nil) throws {
        guard !snapshot.isEmpty else { throw StopReason.noText }
        guard snapshot.utf8.count <= 256 * 1024 else { throw StopReason.tooLarge }
        let plan = TypingPlan(snapshot)
        let caps = target.capabilities
        for scalar in plan.text.unicodeScalars {
            switch scalar.value {
            case 9: break // Literal horizontal tab
            case 10, 0x2028, 0x2029:
                guard caps.multiline else { throw StopReason.singleLine }
            case 0...31, 127...159: throw StopReason.unsupportedControl
            default: break
            }
        }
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
        guard caps.replaceSelection || canWriteValue else { throw StopReason.notWritable }
        self.plan = plan
        self.presenter = presenter
        self.target = target
        self.replaceSelection = caps.replaceSelection && !(canWriteValue && caps.preferValueWhenEmpty)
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
    /// Undo, backspaces, or a search for text that might also occur elsewhere.
    func rewind() {
        guard phase.active, phase != .rewinding, !replayReady else { return }
        do {
            guard pending == nil else { throw StopReason.unverified }
            guard position > segmentStart, checkpoint.selection.length == 0,
                  expected.selection.length == 0 else { throw StopReason.rewindUnavailable }
            guard try target.checkedState() == expected else { throw StopReason.fieldChanged }
            let typed = plan.steps[segmentStart..<position].map(\.text).joined()
            let owned = NSRange(location: checkpoint.selection.location, length: typed.utf16.count)
            let selected = FieldState(text: expected.text, selection: owned)
            // Prove both directions, including exact Unicode boundaries and
            // unchanged text on each side of the range.
            guard owned.length > 0, try checkpoint.inserting(typed) == expected,
                  try selected.inserting("") == checkpoint else { throw StopReason.rewindUnavailable }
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

    private func removeTake(from before: FieldState) throws {
        guard phase == .rewinding else { return }
        let edit: LiteralEdit = replaceSelection ? .replaceSelection("") : .setValue(checkpoint.text)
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
            let observed = try target.checkedState()
            guard observed == expected else { throw StopReason.fieldChanged }
            guard phase == .typing else { return }
            let literal = plan.steps[position].text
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
        let extraReads = usesBraveValue ? 12 : 5
        pending = Pending(kind: kind, before: before, after: after, readsLeft: extraReads)
        try verify()
    }

    private func verify() throws {
        guard phase.active, var change = pending else { return }
        let observed: FieldState
        if usesBraveValue && change.kind == .insertion && !change.awaitingCaret && change.readsLeft > 0 {
            guard let state = try target.insertionReadback(expecting: change.after) else {
                // Brave value insertion only. Spend one existing poll on a
                // fresh, strict read. Even a rollback to 'before' must stop.
                change.awaitingCaret = true
                change.readsLeft -= 1
                pending = change
                return
            }
            observed = state
        } else {
            observed = try target.checkedState()
        }
        guard phase.active else { return }
        guard observed == change.after else {
            guard !change.awaitingCaret && observed == change.before else {
                if change.kind == .selection { throw StopReason.fieldChanged }
                if observed.text.utf8.elementsEqual(change.after.text.utf8) { throw StopReason.caretUnverified }
                throw StopReason.unverified
            }
            guard change.readsLeft > 0 else { throw StopReason.editNotObserved }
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
            expected = checkpoint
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
        expected = change.after
        let boundary = plan.steps[position].pauseAfter
        position += 1
        if position == plan.steps.count {
            phase = .completed
        } else if presenter && boundary {
            phase = .waiting
        }
    }

    func nextDelay(settings: TimingSettings, sample: Double = .random(in: -1...1),
                   now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        if pending != nil { return 0.04 }
        if phase != .typing { return 0.20 }
        return settings.delay(after: position > 0 ? plan.steps[position - 1].text : "",
                              next: position < plan.steps.count ? plan.steps[position].text : nil,
                              sample: sample, elapsed: now - (stepStartedAt ?? now))
    }
}
