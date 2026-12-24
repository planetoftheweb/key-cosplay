import AppKit
import ApplicationServices

/// A foreground-only request for Brave's accessibility tree. There is no
/// pending Start, field handle, clipboard snapshot or typing callback here.
final class BraveFocus {
    static let bundleIdentifier = "com.brave.Browser"
    private var readFlag: (() -> Bool?)?
    private var restore: (() -> Void)?
    private(set) var pid: pid_t?
    private(set) var generation = UUID()
    private var preparing = false

    func prepareFrontmost() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == Self.bundleIdentifier, AXIsProcessTrusted() else {
            if pid != nil { finish() }
            return
        }
        let id = front.processIdentifier
        let app = AXUIElementCreateApplication(id)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let key = "AXEnhancedUserInterface" as CFString
        prepare(pid: id, bundleID: front.bundleIdentifier, isFront: {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == id
        }, read: {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, key, &value) == .success else { return nil }
            return value as? Bool
        }, write: { enabled in
            AXUIElementSetAttributeValue(app, key, enabled ? kCFBooleanTrue : kCFBooleanFalse)
        })
    }

    func prepare(pid: pid_t, bundleID: String?, isFront: () -> Bool,
                 read: @escaping () -> Bool?, write: @escaping (Bool) -> AXError) {
        guard !preparing, bundleID == Self.bundleIdentifier, isFront() else { return }
        preparing = true
        defer { preparing = false }
        if self.pid == pid {
            // The browser can drop the request while still in front. Only
            // renew it before a command, never during capture or a run.
            let token = generation
            guard read() == false, token == generation, isFront() else { return }
        }
        if self.pid != nil { finish() }
        let token = generation
        // Never take ownership of an existing or unreadable request.
        guard read() == false, generation == token, isFront() else { return }
        // Brave may return notImplemented even when the flag changes.
        _ = write(true)
        let enabled = read()
        let cleanup = { if read() == true { _ = write(false) } }
        guard generation == token, isFront(), enabled == true else {
            if enabled != false { cleanup() }
            return
        }
        self.pid = pid
        readFlag = read
        restore = cleanup
    }

    // The flag is never proof of a field. Also invalidate a capture if an
    // interruption happened during an AX call, even if the same PID is back.
    func validateCapture(pid: pid_t, generation token: UUID, handoff: Bool = false) throws {
        guard !preparing, generation == token, self.pid == nil || self.pid == pid else {
            throw StopReason.focus
        }
        if handoff, let readFlag {
            let enabled = readFlag()
            guard generation == token else { throw StopReason.focus }
            guard enabled == true else { throw StopReason.noFocusedField }
        }
    }

    func finish() {
        generation = UUID()
        let cleanup = restore
        restore = nil
        readFlag = nil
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
