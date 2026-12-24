import AppKit
import ApplicationServices

/// No browser, pasteboard, or system preferences. Reproduce the observed Brave
/// contract: the setter can report notImplemented but change the runtime flag.
struct BraveFocusTests {
    func coldStart() {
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
        request.beginRun(pid: 9)
        expect(active)
        request.finish()
        request.finish()
        expect(!active && toggles == [true, false] && request.pid == nil)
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
