import AppKit
import ApplicationServices

/// Focus can move within a window, between two windows of the same app, or
/// to another app entirely. A PID or an AX role alone isn't a safe lock.
struct FocusIdentity<Handle: Equatable>: Equatable {
    let pid: pid_t
    let window: Handle
    let field: Handle

    func requireMatch(_ current: Self) throws {
        guard self == current else { throw StopReason.focus }
    }
}

final class AccessibilityTarget: LiteralTarget {
    private let application: AXUIElement
    private let original: FocusIdentity<AXUIElement>
    let capabilities: FieldCapabilities

    var pid: pid_t { original.pid }

    init(brave: BraveFocus) throws {
        guard AXIsProcessTrusted() else { throw StopReason.permission }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { throw StopReason.unsupported }
        let pid = front.processIdentifier
        application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.3)
        do {
            original = try Self.focus(in: application)
        } catch StopReason.noFocusedField {
            guard let front = NSWorkspace.shared.frontmostApplication,
                  front.processIdentifier == pid else { throw StopReason.focus }
            throw brave.prepare(application, pid: pid, bundleID: front.bundleIdentifier)
        }
        guard pid == original.pid else { throw StopReason.focus }
        let field = original.field
        AXUIElementSetMessagingTimeout(field, 0.3)
        guard let role = try field.attribute(kAXRoleAttribute) as? String,
              role == kAXTextAreaRole || role == kAXTextFieldRole else { throw StopReason.unsupported }
        try field.checkProtection()
        let multiline = try field.attribute("AXMultiline") as? Bool
        capabilities = Self.fieldCapabilities(
            bundleID: front.bundleIdentifier, role: role,
            multiline: multiline ?? (role == kAXTextAreaRole),
            replaceSelection: field.writable(kAXSelectedTextAttribute),
            setValue: field.writable(kAXValueAttribute)
        )
    }

    static func fieldCapabilities(bundleID: String?, role: String, multiline: Bool,
                                  replaceSelection: Bool, setValue: Bool) -> FieldCapabilities {
        // A writable AXSelectedText flag doesn't prove that insertion at a
        // collapsed caret will take effect. Choose before the first write.
        let braveArea = bundleID == BraveFocus.bundleIdentifier && role == kAXTextAreaRole && multiline
        return FieldCapabilities(multiline: multiline, replaceSelection: replaceSelection,
                                 setValue: setValue, preferValueWhenEmpty: braveArea && setValue)
    }

    private static func focus(in app: AXUIElement) throws -> FocusIdentity<AXUIElement> {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            throw StopReason.focus
        }
        return try FocusIdentity(pid: pid, window: app.element(kAXFocusedWindowAttribute),
                                 field: app.element(kAXFocusedUIElementAttribute))
    }

    func checkedState() throws -> FieldState {
        guard let state = try readState(allowMissingCaretAfter: nil) else { throw StopReason.missingCaret }
        return state
    }

    func insertionReadback(expecting result: FieldState) throws -> FieldState? {
        try readState(allowMissingCaretAfter: result)
    }

    private func readState(allowMissingCaretAfter result: FieldState?) throws -> FieldState? {
        try original.requireMatch(Self.focus(in: application))
        let field = original.field
        try field.checkProtection()
        guard let text = try field.attribute(kAXValueAttribute) as? String else {
            throw StopReason.unreadable
        }
        guard text.utf8.count <= FieldState.maximumBytes else { throw StopReason.tooLarge }
        let ranges = try field.attribute(kAXSelectedTextRangesAttribute)
        let selected = try field.attribute(kAXSelectedTextRangeAttribute)
        return try Self.decodeState(text: text, selected: selected, multiple: ranges,
                                    allowMissingCaretAfter: result)
    }

    static func decodeState(text: String, selected: CFTypeRef?, multiple: CFTypeRef?,
                            allowMissingCaretAfter result: FieldState? = nil) throws -> FieldState? {
        // Only absence of both attributes can be a gap. Never discard a
        // reported range, unexpected text, or evidence of multiple selections.
        if selected == nil && multiple == nil {
            if let result, text.utf8.elementsEqual(result.text.utf8) { return nil }
            throw StopReason.missingCaret
        }
        return try FieldState(text: text, selection: decodeSelection(selected, multiple: multiple))
    }

    static func decodeSelection(_ selected: CFTypeRef?, multiple: CFTypeRef?) throws -> NSRange {
        let selection = try range(selected)
        if let value = multiple {
            guard let ranges = value as? [AnyObject], ranges.count == 1 else { throw StopReason.selection }
            guard try range(ranges[0]) == selection else { throw StopReason.conflictingSelection }
        }
        return selection
    }

    func selectForRewind(_ range: NSRange, expecting state: FieldState) throws {
        guard range.length > 0, original.field.writable(kAXSelectedTextRangeAttribute) else {
            throw StopReason.rewindUnavailable
        }
        var span = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &span) else { throw StopReason.selection }
        try requireWriteState(state)
        let status = AXUIElementSetAttributeValue(original.field, kAXSelectedTextRangeAttribute as CFString, value)
        try Self.requireWriteSuccess(status)
    }

    func insert(_ edit: LiteralEdit, expecting state: FieldState) throws {
        let attribute: String
        let text: String
        switch edit {
        case .replaceSelection(let literal):
            attribute = kAXSelectedTextAttribute
            text = literal
        case .setValue(let prefix):
            attribute = kAXValueAttribute
            text = prefix
        }
        // checkedState verifies the pinned target, protection and text, then
        // reads the selection last. AX has no atomic compare-and-set.
        try requireWriteState(state)
        let error = AXUIElementSetAttributeValue(original.field, attribute as CFString, text as CFString)
        try Self.requireWriteSuccess(error)
    }

    /// A messaging failure can occur after the target has already changed.
    /// Never try another setter or treat a missing reply as a refusal.
    static func requireWriteSuccess(_ status: AXError) throws {
        switch status {
        case .success: return
        case .attributeUnsupported, .illegalArgument: throw StopReason.rejected
        case .apiDisabled: throw StopReason.permission
        default: throw StopReason.writeUncertain
        }
    }

    private static func range(_ value: CFTypeRef?) throws -> NSRange {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { throw StopReason.selection }
        let ax = value as! AXValue
        var range = CFRange()
        guard AXValueGetType(ax) == .cfRange, AXValueGetValue(ax, .cfRange, &range) else {
            throw StopReason.selection
        }
        return NSRange(location: range.location, length: range.length)
    }
}

private extension AXUIElement {
    func checkProtection() throws {
        let subrole = try attribute(kAXSubroleAttribute) as? String
        let protected = try attribute("AXProtectedContent") as? Bool
        if subrole == kAXSecureTextFieldSubrole || protected == true {
            throw StopReason.secure
        }
    }

    func element(_ name: String) throws -> AXUIElement {
        guard let value = try attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw name == kAXFocusedUIElementAttribute ? StopReason.noFocusedField : StopReason.noFocusedWindow
        }
        return value as! AXUIElement
    }

    func attribute(_ name: String) throws -> CFTypeRef? {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(self, name as CFString, &value) {
        case .success: return value
        case .attributeUnsupported, .noValue: return nil
        case .apiDisabled: throw StopReason.permission
        case .invalidUIElement: throw StopReason.focus
        default: throw StopReason.unreadable
        }
    }

    func writable(_ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(self, name as CFString, &settable) == .success
            && settable.boolValue
    }
}
