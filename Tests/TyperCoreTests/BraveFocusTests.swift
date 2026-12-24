import AppKit
import ApplicationServices

/// No browser, pasteboard, or system preferences. Reproduce the observed Brave
/// contract: the setter can report notImplemented but change the runtime flag.
struct BraveFocusTests {
    func menuCancellation() {
        let request = BraveFocus()
        var active = false
        for reason in [StopReason.bravePrepared, .braveWaiting] {
            let result = request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier, read: { active },
                                         write: { active = $0; return .success })
            request.startFailed(result)
            expect(result == reason && active && request.preparationID != nil)
            let display = StatusMenu.Display.preparing(result)
            expect(display.warningAction == (reason == .braveWaiting ? .show : .clear))
            expect(Set(TyperAction.allCases.filter(display.allows)) == [.start, .cancel])
        }
        let id = request.preparationID
        request.finish()
        expect(!active && request.preparationID == nil)
        expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: id) }
        expect(!StatusMenu.Display.ready.allows(.cancel) && !StatusMenu.Display.cancelled.allows(.cancel))
        expect(TyperAction.allCases.filter(StatusMenu.Display.rewinding.allows) == [.cancel])
        for failure in [StopReason.focus, .selection, .noFocusedField, .preparationEnded, .writeUncertain] {
            expect(StatusMenu.Display.stopped(failure.localizedDescription).warningAction == .show)
        }
    }

    func lateRetryWarning() {
        var clock: TimeInterval = 0
        let request = BraveFocus(now: { clock })
        var active = false
        var display = StatusMenu.Display.ready
        func start() {
            let reason = request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier,
                                         read: { active }, write: { active = $0; return .success })
            request.startFailed(reason)
            display = .preparing(reason)
        }
        request.onExpiration = { display = .ready }
        start()
        expect(display.warningAction == .clear)
        let id = request.preparationID
        clock = 19.99
        start()
        expect(display == .preparing(.braveWaiting) && display.warningAction == .show)
        clock = 20
        request.expireIfNeeded()
        expect(display == .ready && display.warningAction == .preserve)
        expect(!active && request.preparationID == nil && !display.allows(.cancel))
        expect(throws: .preparationEnded) { try request.beginRun(pid: 9, preparationID: id) }
        expect(StatusMenu.Display.typing(0).warningAction == .clear)
    }

    func coldStart() throws {
        let request = BraveFocus()
        var active = false
        var toggles: [Bool] = []
        expect(throws: StopReason.bravePrepared) {
            throw request.prepare(pid: 9, bundleID: "com.brave.Browser", read: { active }, write: { flag in
                toggles.append(flag)
                active = flag
                return .notImplemented
            })
        }
        expect(active && toggles == [true] && request.pid == 9)
        try request.beginRun(pid: 9, preparationID: request.preparationID)
        expect(active)
        request.finish()
        request.finish()
        expect(!active && toggles == [true, false] && request.pid == nil)
    }

    func earlyRetryKeepsOriginalDeadline() throws {
        let request = BraveFocus()
        var active = false
        var toggles: [Bool] = []
        func start() -> StopReason {
            let reason = request.prepare(pid: 9, bundleID: "com.brave.Browser", read: { active }, write: { flag in
                toggles.append(flag)
                active = flag
                return .notImplemented
            })
            request.startFailed(reason)
            return reason
        }
        expect(start() == .bravePrepared)
        let deadline = request.preparationDeadline
        expect(deadline != nil)
        for _ in 0..<3 {
            expect(start() == .braveWaiting)
            expect(request.preparationDeadline == deadline)
            expect(request.pid == 9 && active && toggles == [true])
        }
        request.finish() // Cancel before the field has appeared.
        expect(request.pid == nil && request.preparationDeadline == nil)
        expect(!active && toggles == [true, false])

        expect(start() == .bravePrepared)
        expect(start() == .braveWaiting)
        try request.beginRun(pid: 9, preparationID: request.preparationID)
        expect(active && request.preparationDeadline == nil)
        request.finish()
        expect(!active && toggles == [true, false, true, false])
    }

    func deadlineSurvivesDelayedTimer() throws {
        var clock: TimeInterval = 100
        let request = BraveFocus(now: { clock })
        var active = false
        var expirations = 0
        request.onExpiration = {
            expect(!active)
            expirations += 1
        }
        func start() -> StopReason {
            request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier, read: { active }, write: {
                active = $0
                return .success
            })
        }
        expect(start() == .bravePrepared)
        let id = request.preparationID
        clock = 119.99
        expect(start() == .braveWaiting)
        expect(request.preparationID == id && request.preparationDeadline == 120)
        try request.validateCapture(pid: 9, preparationID: id)
        clock = 120 // The timer hasn't run while startup was blocking.
        expect(throws: StopReason.preparationEnded) {
            try request.beginRun(pid: 9, preparationID: id)
        }
        request.expireIfNeeded()
        expect(expirations == 1 && !active && request.pid == nil && request.preparationID == nil)

        expect(start() == .bravePrepared)
        clock = 141
        expect(start() == .noFocusedField)
        expect(expirations == 2 && !active && request.preparationDeadline == nil)

        expect(start() == .bravePrepared)
        let last = request.preparationID
        clock = 162
        expect(throws: StopReason.preparationEnded) { try request.validateCapture(pid: 9, preparationID: last) }
        expect(expirations == 3 && !active && request.pid == nil)
    }

    func invalidatedCaptureCannotStart() throws {
        var clock: TimeInterval = 0
        let request = BraveFocus(now: { clock })
        var active = false
        func prepare() {
            let result = request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier,
                read: { active }, write: { active = $0; return .success })
            expect(result == .bravePrepared)
        }
        try request.beginRun(pid: 8, preparationID: nil)
        prepare()
        let first = request.preparationID
        clock = 21
        request.expireIfNeeded() // The timer fires during field capture.
        expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: first) }
        prepare()
        let second = request.preparationID
        expect(second != first)
        expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: first) }
        expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: nil) }
        expect(throws: StopReason.focus) { try request.beginRun(pid: 10, preparationID: second) }
        request.finish()
        expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: second) }
        try request.beginRun(pid: 9, preparationID: nil)
        expect(!active)
    }

    func rechecksPreparedFlagBeforeStarting() {
        for slowRead in [false, true] {
            var clock: TimeInterval = 0
            let request = BraveFocus(now: { clock })
            var active = false
            var delayed = false
            let result = request.prepare(pid: 9, bundleID: BraveFocus.bundleIdentifier, read: {
                if delayed { clock = 21 }
                return active
            }, write: { active = $0; return .success })
            expect(result == .bravePrepared)
            let id = request.preparationID
            // Either the flag changed, or reading the true flag took too long.
            active = slowRead
            delayed = slowRead
            expect(throws: StopReason.preparationEnded) { try request.beginRun(pid: 9, preparationID: id) }
            request.startFailed(StopReason.preparationEnded)
            expect(!active && request.preparationID == nil && request.pid == nil)
        }
    }

    func refusesUnconfirmedRetries() {
        let brave = "com.brave.Browser"
        let retries: [(pid_t, String, Bool?)] = [
            (10, brave, true), (9, "other.app", true), (9, brave, nil), (9, brave, false)
        ]
        for (pid, bundleID, flag) in retries {
            let request = BraveFocus()
            var active = false
            let initial = request.prepare(pid: 9, bundleID: brave, read: { active }, write: {
                active = $0
                return .success
            })
            expect(initial == .bravePrepared)
            let retry = request.prepare(pid: pid, bundleID: bundleID, read: { flag }, write: { _ in
                expect(false) // A retry must never enable or retarget the request.
                return .failure
            })
            expect(retry == .noFocusedField)
            request.startFailed(retry)
            expect(!active && request.pid == nil && request.preparationDeadline == nil)
        }
    }

    func refusesUnsupportedAndExistingState() {
        for (id, initial) in [("other.app", Optional(false)), ("com.brave.Browser", true), ("com.brave.Browser", nil)] {
            let request = BraveFocus()
            var writes = 0
            expect(throws: StopReason.noFocusedField) {
                throw request.prepare(pid: 9, bundleID: id, read: { initial }, write: { _ in
                    writes += 1
                    return .success
                })
            }
            request.finish()
            expect(writes == 0)
        }
        let request = BraveFocus()
        var toggles: [Bool] = []
        expect(throws: StopReason.noFocusedField) {
            throw request.prepare(pid: 9, bundleID: "com.brave.Browser", read: { false }, write: { flag in
                toggles.append(flag)
                return .success
            })
        }
        request.finish()
        expect(toggles == [true])
        expect(StopReason.noFocusedField.localizedDescription != StopReason.focus.localizedDescription)
        expect(StopReason.noFocusedWindow.localizedDescription != StopReason.focus.localizedDescription)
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
