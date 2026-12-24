import Foundation

/// Accessibility reports NSRange in UTF-16 units. Swift String equality is too
/// forgiving here: it considers canonically equivalent spellings identical.
struct FieldState: Equatable {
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
}

/// There is deliberately no key code, shortcut, paste or submit operation.
enum LiteralEdit: Equatable {
    case replaceSelection(String)
    case setValue(String)
}

protocol LiteralTarget: AnyObject {
    var capabilities: FieldCapabilities { get }
    func checkedState() throws -> FieldState
    func insert(_ edit: LiteralEdit, expecting selection: NSRange) throws
}

enum StopReason: Error, Equatable, LocalizedError {
    case permission, noText, clipboardChanged, unsupportedControl, tooLarge
    case focus, selection, fieldChanged, unreadable, unsupported, secure
    case singleLine, notWritable, rejected, unverified

    var errorDescription: String? {
        switch self {
        case .permission: return "Enable Key Cosplay in System Settings → Privacy & Security → Accessibility."
        case .noText: return "Copy some plain text first."
        case .clipboardChanged: return "The clipboard changed while reading. Copy the text and try again."
        case .unsupportedControl: return "The clipboard contains an unsupported control character."
        case .tooLarge: return "Try a shorter clip or a smaller document."
        case .focus: return "Focus changed. Check the original field before starting again."
        case .selection: return "Use a single caret or selection in a plain text field."
        case .fieldChanged: return "The text or caret changed. Check the field before starting again."
        case .unreadable: return "Can’t verify this field. Try a standard text area."
        case .unsupported: return "Focus an editable text field or text area first."
        case .secure: return "Typing into password fields is disabled."
        case .singleLine: return "This clip has line breaks. Choose a multiline field."
        case .notWritable: return "This field can’t insert literal text here. Try an empty text area."
        case .rejected: return "The field rejected the edit. Check the last character."
        case .unverified: return "Couldn’t verify the last edit. Check the text and caret."
        }
    }
}

/// One session owns one snapshot and one pinned target. The main run loop
/// serializes control actions and ticks. A tick writes at most one grapheme.
final class TypingSession {
    enum Phase: Equatable {
        case typing, paused, waiting, cancelled, completed, stopped(StopReason)

        var active: Bool {
            switch self {
            case .typing, .paused, .waiting: return true
            default: return false
            }
        }
    }

    let plan: TypingPlan
    let presenter: Bool
    private let target: LiteralTarget
    private let replaceSelection: Bool
    private var expected: FieldState
    private var pending: FieldState?
    private var readsLeft = 0
    private(set) var phase: Phase = .typing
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
        _ = try field.inserting("") // Reject invalid/split selections before the first edit.
        // Never replace a pre-existing document using the whole-value setter.
        guard caps.replaceSelection || (caps.setValue && field.text.isEmpty) else {
            throw StopReason.notWritable
        }
        self.plan = plan
        self.presenter = presenter
        self.target = target
        self.replaceSelection = caps.replaceSelection
        self.expected = field
    }

    func togglePause() {
        switch phase {
        case .typing: phase = .paused
        case .paused: phase = .typing
        default: break // Presenter waits always require an explicit Next.
        }
    }

    func nextSentence() {
        if phase == .waiting { phase = .typing }
    }

    func cancel() {
        if phase.active { phase = .cancelled }
    }

    func lostFocus() {
        if phase.active { phase = .stopped(.focus) }
    }

    func tick() {
        guard phase.active else { return }
        do {
            let observed = try target.checkedState()
            if pending != nil {
                try verify(observed)
                return
            }
            guard observed == expected else { throw StopReason.fieldChanged }
            guard phase == .typing else { return }
            let literal = plan.steps[position].text
            let result = try expected.inserting(literal)
            let edit: LiteralEdit = replaceSelection ? .replaceSelection(literal) : .setValue(result.text)
            try target.insert(edit, expecting: expected.selection)
            pending = result
            readsLeft = 5
            try verify(target.checkedState())
        } catch {
            phase = .stopped(error as? StopReason ?? .unreadable)
        }
    }

    private func verify(_ observed: FieldState) throws {
        guard let result = pending else { return }
        guard observed == result else {
            // Some browser accessibility trees lag one frame. Wait briefly if
            // nothing changed. Never retry the write or type past uncertainty.
            guard observed == expected, readsLeft > 0 else { throw StopReason.unverified }
            readsLeft -= 1
            return
        }
        expected = result
        pending = nil
        let boundary = plan.steps[position].pauseAfter
        position += 1
        if position == plan.steps.count {
            phase = .completed
        } else if presenter && boundary {
            phase = .waiting
        }
    }

    func nextDelay(wpm: Int, variation: Double = .random(in: 0.76...1.24)) -> TimeInterval {
        if pending != nil { return 0.04 }
        if phase != .typing { return 0.20 }
        return TypingPace.delay(after: position > 0 ? plan.steps[position - 1].text : "",
                                wpm: wpm, variation: variation)
    }
}

enum TypingPace {
    static let speeds = 25...180
    static let defaultSpeed = 75

    static func delay(after text: String, wpm: Int, variation: Double) -> TimeInterval {
        let bounded = min(max(wpm, speeds.lowerBound), speeds.upperBound)
        let interval = 60.0 / (5.0 * Double(bounded))
        let weight: Double
        switch text {
        case "\n": weight = 2.1
        case ".", "!", "?", "。", "！", "？": weight = 1.8
        case ",", ":", ";", "，": weight = 1.35
        case " ": weight = 0.85
        default: weight = 1.0
        }
        return interval * weight * variation
    }
}
