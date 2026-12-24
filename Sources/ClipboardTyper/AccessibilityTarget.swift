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
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier else { throw StopReason.unsupported }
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
        let role = try field.attribute(kAXRoleAttribute) as? String
        guard role == kAXTextAreaRole || role == kAXTextFieldRole else { throw StopReason.unsupported }
        try field.checkProtection()
        let multiline = try field.attribute("AXMultiline") as? Bool
        capabilities = FieldCapabilities(
            multiline: multiline ?? (role == kAXTextAreaRole),
            replaceSelection: field.writable(kAXSelectedTextAttribute),
            setValue: field.writable(kAXValueAttribute)
        )
    }

    private static func focus(in app: AXUIElement) throws -> FocusIdentity<AXUIElement> {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            throw StopReason.focus
        }
        return try FocusIdentity(pid: pid, window: app.element(kAXFocusedWindowAttribute),
                                 field: app.element(kAXFocusedUIElementAttribute))
    }

    func checkedState() throws -> FieldState {
        try original.requireMatch(Self.focus(in: application))
        let field = original.field
        try field.checkProtection()
        guard let text = try field.attribute(kAXValueAttribute) as? String else {
            throw StopReason.unreadable
        }
        guard text.utf8.count <= FieldState.maximumBytes else { throw StopReason.tooLarge }
        return try FieldState(text: text, selection: currentSelection())
    }

    private func currentSelection() throws -> NSRange {
        let ranges = try original.field.attribute(kAXSelectedTextRangesAttribute)
        let selected = try original.field.attribute(kAXSelectedTextRangeAttribute)
        return try Self.decodeSelection(selected, multiple: ranges)
    }

    static func decodeSelection(_ selected: CFTypeRef?, multiple: CFTypeRef?) throws -> NSRange {
        let selection = try range(selected)
        if let value = multiple {
            guard let ranges = value as? [AnyObject], ranges.count == 1,
                  try range(ranges[0]) == selection else { throw StopReason.selection }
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
        guard status == .success else { throw StopReason.rewindUnavailable }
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
        guard error == .success else { throw StopReason.rejected }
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
