import AppKit
import ApplicationServices

/// Process-flag checks only. No browser, field, pasteboard or permission request.
struct BraveFocusTests {
    func foregroundRequest() throws {
        let request = BraveFocus()
        var active = false
        var toggles: [Bool] = []
        func prepare() {
            request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier, isFront: { true },
                read: { active }, write: { active = $0; toggles.append($0); return .notImplemented })
        }
        prepare() // Activation.
        prepare() // Menu opens. No second toggle or pending command.
        expect(active && request.pid == 9 && toggles == [true])
        let token = request.generation
        try request.validateCapture(pid: 9, generation: token)
        try request.validateCapture(pid: 9, generation: token, handoff: true)
        expect(throws: StopReason.focus) { try request.validateCapture(pid: 10, generation: token) }
        request.finish()
        request.finish()
        expect(!active && request.pid == nil && toggles == [true, false])
        prepare() // Same PID again cannot reuse the old capture.
        expect(throws: StopReason.focus) { try request.validateCapture(pid: 9, generation: token, handoff: true) }
        request.finish()
        expect(!active && toggles == [true, false, true, false])
    }

    func interruptedCapture() throws {
        let request = BraveFocus()
        var active = false
        var interrupted = false
        request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier, isFront: { true },
            read: {
                if interrupted { interrupted = false; request.finish() }
                return active
            }, write: { active = $0; return .success })
        let token = request.generation
        try request.validateCapture(pid: 9, generation: token)
        active = false
        expect(throws: StopReason.noFocusedField) {
            try request.validateCapture(pid: 9, generation: token, handoff: true)
        }
        active = true
        interrupted = true
        expect(throws: StopReason.focus) {
            try request.validateCapture(pid: 9, generation: token, handoff: true)
        }
        expect(!active && request.pid == nil)
        expect(StatusMenu.Display.stopped(StopReason.noFocusedField.localizedDescription).warningAction == .show)
        expect(!StatusMenu.Display.ready.allows(.cancel) && StatusMenu.Display.ready.allows(.start))
        expect(TyperAction.allCases.filter(StatusMenu.Display.rewinding.allows) == [.cancel])
    }

    func foregroundOwnership() {
        let brave = BraveFocus.bundleIdentifier
        for (id, front, enabled) in [("other.app", true, Optional(false)), (brave, false, false),
                                      (brave, true, true), (brave, true, nil)] {
            let request = BraveFocus()
            request.prepare(pid: 9, bundleID: id, isFront: { front },
                read: { expect(id == brave && front); return enabled },
                write: { _ in expect(false); return .failure })
            request.finish()
            expect(request.pid == nil)
        }
        let request = BraveFocus()
        var active = false
        var front = true
        request.prepare(pid: 9, bundleID: brave, isFront: { front }, read: { active },
            write: { active = $0; front = false; return .success })
        expect(!active && !front && request.pid == nil)
    }

    func interruptionPolicy() {
        expect(!WorkspaceFocus.shouldStop(target: 9, deactivated: 8, frontmost: 9))
        expect(WorkspaceFocus.shouldStop(target: 9, deactivated: 9, frontmost: 9))
        expect(WorkspaceFocus.shouldStop(target: 9, deactivated: 8, frontmost: 7))
        expect(WorkspaceFocus.shouldStop(target: 9, deactivated: nil, frontmost: 9))
        expect(WorkspaceFocus.shouldStop(target: 9, deactivated: 8, frontmost: nil))
        expect(WorkspaceFocus.shouldStop(target: nil, deactivated: 8, frontmost: 9))
    }
}
