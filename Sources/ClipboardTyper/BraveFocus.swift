import AppKit
import ApplicationServices

/// Brave can expose its chrome while its page has no accessibility tree.
/// Ask for the tree only after an explicit Start with no reported field.
/// This is a temporary client request to Brave, not a macOS permission.
final class BraveFocus {
    static let bundleIdentifier = "com.brave.Browser"
    private let now: () -> TimeInterval
    private var readFlag: (() -> Bool?)?
    private var restore: (() -> Void)?
    private var expiry: Timer?
    private(set) var pid: pid_t?
    private(set) var preparationID: UUID?
    private(set) var preparationDeadline: TimeInterval?
    var onExpiration: (() -> Void)?

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    func prepare(_ app: AXUIElement, pid: pid_t, bundleID: String?) -> StopReason {
        let key = "AXEnhancedUserInterface" as CFString
        return prepare(pid: pid, bundleID: bundleID, read: {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, key, &value) == .success else { return nil }
            return value as? Bool
        }, write: { enabled in
            AXUIElementSetAttributeValue(app, key, enabled ? kCFBooleanTrue : kCFBooleanFalse)
        })
    }

    func prepare(pid: pid_t, bundleID: String?, read: @escaping () -> Bool?,
                 write: @escaping (Bool) -> AXError) -> StopReason {
        guard bundleID == Self.bundleIdentifier else { return .noFocusedField }
        if restore != nil {
            // A second Start can beat the page's accessibility tree. Keep the
            // original request and deadline, but still require a new Start.
            guard self.pid == pid, let id = preparationID,
                  confirmed(id, read: read) else { return .noFocusedField }
            return .braveWaiting
        }
        guard read() == false else { return .noFocusedField }
        // Some Brave builds return .notImplemented even when the request works.
        // Read back the flag. Never use this return code as proof of focus.
        _ = write(true)
        self.pid = pid
        let id = UUID()
        preparationID = id
        preparationDeadline = now() + 20
        readFlag = read
        restore = { if read() == true { _ = write(false) } }
        scheduleExpiry(id)
        guard confirmed(id, read: read) else { return .noFocusedField }
        // There was no field to pin at the initial shortcut. Never bind the
        // same run to a field discovered after the request, even if it is fast.
        return .bravePrepared
    }

    func startFailed(_ error: Error) {
        switch error as? StopReason {
        case .bravePrepared, .braveWaiting: break // Keep only the original, expiring request.
        default: finish()
        }
    }

    private func scheduleExpiry(_ id: UUID) {
        guard let deadline = preparationDeadline else { return }
        let timer = Timer(timeInterval: max(0, deadline - now()), repeats: false) { [weak self] _ in
            guard let self, self.preparationID == id else { return }
            self.expireIfNeeded()
            if self.preparationID == id { self.scheduleExpiry(id) }
        }
        expiry = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    // The main run loop may be busy capturing the field when the timer is due.
    func expireIfNeeded() {
        guard let deadline = preparationDeadline, now() >= deadline else { return }
        finish()
        onExpiration?()
    }

    private func confirmed(_ id: UUID, read: () -> Bool?) -> Bool {
        expireIfNeeded()
        guard preparationID == id else { return false }
        let enabled = read()
        // The AX read itself may block or allow cancellation.
        expireIfNeeded()
        return preparationID == id && enabled == true
    }

    // Reject stale captures before reading the clip and again at handoff.
    func validateCapture(pid: pid_t, preparationID captured: UUID?) throws {
        expireIfNeeded()
        guard captured == preparationID else { throw StopReason.preparationEnded }
        guard captured == nil ? self.pid == nil : self.pid == pid else { throw StopReason.focus }
    }

    func beginRun(pid: pid_t, preparationID captured: UUID?) throws {
        try validateCapture(pid: pid, preparationID: captured)
        guard let captured else { return } // Ordinary Start without a Brave preparation.
        guard let readFlag, confirmed(captured, read: readFlag) else { throw StopReason.preparationEnded }
        clearPreparation()
    }

    private func clearPreparation() {
        expiry?.invalidate()
        expiry = nil
        readFlag = nil
        preparationID = nil
        preparationDeadline = nil
    }

    func finish() {
        clearPreparation()
        let cleanup = restore
        restore = nil
        pid = nil
        cleanup?()
    }

    deinit { finish() }
}

enum WorkspaceFocus {
    static func shouldStop(target: pid_t?, deactivated: pid_t?, frontmost: pid_t?) -> Bool {
        // A delayed notification for an unrelated process isn't a focus loss
        // if we can positively confirm the target is still in front.
        guard let target, let deactivated, frontmost == target else { return true }
        return target == deactivated
    }
}
