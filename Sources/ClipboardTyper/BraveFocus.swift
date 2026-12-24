import AppKit
import ApplicationServices

/// Brave can expose its chrome while its page has no accessibility tree.
/// Ask for the tree only after an explicit Start with no reported field.
/// This is a temporary client request to Brave, not a macOS permission.
final class BraveFocus {
    private var restore: (() -> Void)?
    private var expiry: Timer?
    private(set) var pid: pid_t?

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
        guard bundleID == "com.brave.Browser", restore == nil, read() == false else {
            return .noFocusedField
        }
        // Some Brave builds return .notImplemented even when the request works.
        // Read back the flag. Never use this return code as proof of focus.
        _ = write(true)
        self.pid = pid
        restore = { if read() == true { _ = write(false) } }
        let timeout = Timer(fire: Date(timeIntervalSinceNow: 20), interval: 0, repeats: false) { [weak self] _ in self?.finish() }
        expiry = timeout
        RunLoop.main.add(timeout, forMode: .common)
        guard read() == true else { return .noFocusedField }
        // There was no field to pin at the initial shortcut. Never bind the
        // same run to a field discovered after the request, even if it is fast.
        return .bravePrepared
    }

    func beginRun(pid: pid_t) {
        guard pid == self.pid else { finish(); return }
        expiry?.invalidate()
        expiry = nil
    }

    func finish() {
        expiry?.invalidate()
        expiry = nil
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
