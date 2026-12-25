import AppKit
import ApplicationServices
import Carbon.HIToolbox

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
    private let front: () -> pid_t?
    private let deliver: (CGEvent, pid_t) -> Void

    var pid: pid_t { original.pid }

    convenience init(intendedPID: pid_t) throws {
        guard AXIsProcessTrusted() else { throw StopReason.permission }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { throw StopReason.unsupported }
        let pid = front.processIdentifier
        guard pid == intendedPID else { throw StopReason.focus }
        try self.init(pid: pid, front: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
                      deliver: { event, pid in event.postToPid(pid) })
    }

    /// Delivery is separate so the engine can run inside a real browser
    /// process during tests, where no Accessibility permission is involved.
    init(pid: pid_t, front: @escaping () -> pid_t?, deliver: @escaping (CGEvent, pid_t) -> Void) throws {
        self.front = front
        self.deliver = deliver
        application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.3)
        // Capture only what is focused at this explicit command. Never
        // retry a missing field against a later focus.
        original = try Self.focus(in: application, front: front)
        guard pid == original.pid else { throw StopReason.focus }
        let field = original.field
        AXUIElementSetMessagingTimeout(field, 0.3)
        let role = try Self.textRole(field.attribute(kAXRoleAttribute) as? String,
                                     bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
        try field.checkProtection()
        let multiline = try field.attribute("AXMultiline") as? Bool
        // Every Chromium node has this attribute, so other Chromium browsers
        // and Electron composers take the same path as Brave.
        let chromium = try field.attribute("ChromeAXNodeId") != nil
        capabilities = FieldCapabilities(
            multiline: multiline ?? (role == kAXTextAreaRole),
            replaceSelection: field.writable(kAXSelectedTextAttribute),
            setValue: field.writable(kAXValueAttribute),
            keyboard: chromium
        )
    }

    static func textRole(_ role: String?, bundleID: String?) throws -> String {
        // Sublime Text 4215 reports the window itself for a focused editor.
        // A window can't identify the buffer, selection or a protected field.
        if role == kAXWindowRole && bundleID == "com.sublimetext.4" {
            throw StopReason.sublimeWindow
        }
        guard let role, role == kAXTextAreaRole || role == kAXTextFieldRole else {
            throw StopReason.unsupported
        }
        return role
    }

    private static func focus(in app: AXUIElement, front: () -> pid_t?) throws -> FocusIdentity<AXUIElement> {
        guard let pid = front() else {
            throw StopReason.focus
        }
        return try FocusIdentity(pid: pid, window: app.element(kAXFocusedWindowAttribute),
                                 field: app.element(kAXFocusedUIElementAttribute))
    }

    func checkedState() throws -> FieldState {
        try original.requireMatch(Self.focus(in: application, front: front))
        let field = original.field
        try field.checkProtection()
        if capabilities.keyboard {
            // Request the value and caret together so a browser update has
            // less opportunity to land between separate AX calls. A web field
            // has one selection. Its separate list can lag behind.
            var values: CFArray?
            let status = AXUIElementCopyMultipleAttributeValues(field, Self.attributes, [], &values)
            guard status == .success else { throw Self.readFailure(status) }
            return try Self.decodeBatch(values).checkedState()
        }
        guard let text = try field.attribute(kAXValueAttribute) as? String else {
            throw StopReason.unreadable
        }
        guard text.utf8.count <= FieldState.maximumBytes else { throw StopReason.tooLarge }
        let ranges = try field.attribute(kAXSelectedTextRangesAttribute)
        let selected = try field.attribute(kAXSelectedTextRangeAttribute)
        return try Self.decodeReading(text: text, selected: selected, multiple: ranges).checkedState()
    }

    private static let attributes = [kAXValueAttribute, kAXSelectedTextRangeAttribute] as CFArray

    private static func readFailure(_ status: AXError) -> StopReason {
        switch status {
        case .invalidUIElement: return .focus
        case .apiDisabled: return .permission
        default: return .unreadable
        }
    }

    static func decodeBatch(_ values: CFArray?) throws -> FieldReading {
        guard let values = values as? [AnyObject], values.count == 2 else { throw StopReason.unreadable }
        func attribute(_ value: CFTypeRef) throws -> CFTypeRef? {
            if CFGetTypeID(value) == CFNullGetTypeID() { return nil }
            if CFGetTypeID(value) == AXValueGetTypeID() {
                let ax = value as! AXValue
                if AXValueGetType(ax) == .axError {
                    var error = AXError.failure
                    guard AXValueGetValue(ax, .axError, &error) else { throw StopReason.unreadable }
                    if error == .attributeUnsupported || error == .noValue { return nil }
                    throw readFailure(error)
                }
            }
            return value
        }
        guard let text = try attribute(values[0]) as? String else { throw StopReason.unreadable }
        guard text.utf8.count <= FieldState.maximumBytes else { throw StopReason.tooLarge }
        return try decodeReading(text: text, selected: attribute(values[1]), multiple: nil)
    }

    static func decodeReading(text: String, selected: CFTypeRef?, multiple: CFTypeRef?) throws -> FieldReading {
        var listed: NSRange?
        if let value = multiple {
            guard let ranges = value as? [AnyObject], ranges.count == 1 else { throw StopReason.selection }
            listed = try range(ranges[0])
        }
        return try FieldReading(text: text, selection: selected.map(range), listedSelection: listed)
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
        case .type(let literal):
            try requireWriteState(state)
            return try press(0, literal)
        case .deleteSelection:
            guard state.selection.length > 0 else { throw StopReason.rewindUnavailable }
            try requireWriteState(state)
            return try press(CGKeyCode(kVK_Delete), nil)
        }
        // checkedState verifies the pinned target, protection and text, then
        // reads the selection last. AX has no atomic compare-and-set.
        try requireWriteState(state)
        let error = AXUIElementSetAttributeValue(original.field, attribute as CFString, text as CFString)
        try Self.requireWriteSuccess(error)
    }

    /// Post one event pair to the verified process, never to whatever app is
    /// in front. Clear the flags so a held shortcut can't modify the text.
    private func press(_ key: CGKeyCode, _ text: String?) throws {
        let source = CGEventSource(stateID: .privateState)
        let events = [true, false].compactMap { CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: $0) }
        guard events.count == 2 else { throw StopReason.rejected }
        for event in events {
            event.flags = []
            if let text {
                let units = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            deliver(event, pid)
        }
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

    private static func range(_ value: CFTypeRef) throws -> NSRange {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { throw StopReason.selection }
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
