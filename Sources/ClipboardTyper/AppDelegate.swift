import AppKit

protocol ClipboardReading {
    var changeCount: Int { get }
    func string(forType type: NSPasteboard.PasteboardType) -> String?
}

extension NSPasteboard: ClipboardReading {}

struct ClipboardSnapshot {
    static func read(_ board: ClipboardReading, version: Int) throws -> String {
        guard version == board.changeCount else { throw StopReason.clipboardChanged }
        guard let text = board.string(forType: .string), !text.isEmpty else { throw StopReason.noText }
        guard version == board.changeCount else { throw StopReason.clipboardChanged }
        return text
    }
}

/// Carbon callbacks, menu actions, workspace notifications and the one-shot
/// timer all run on the main thread. No queued batch can outlive cancellation.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKeys: GlobalHotKeys?
    private var session: TypingSession?
    private var timer: Timer?
    private lazy var menu = StatusMenu { [weak self] action in self?.handle(action) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.show(.ready)
        do {
            hotKeys = try GlobalHotKeys { [weak self] action in self?.handle(action) }
        } catch {
            menu.shortcutsUnavailable(error.localizedDescription)
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(interrupted(_:)), name: name, object: nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        session?.cancel()
        hotKeys = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func interrupted(_ notification: Notification) {
        guard let session else { return }
        session.lostFocus()
        update(session)
    }

    private func handle(_ action: TyperAction) {
        if action == .start {
            guard session == nil else { return }
            do {
                let board = NSPasteboard.general
                let version = board.changeCount
                let target = try AccessibilityTarget()
                let initial = try target.checkedState()
                let text = try ClipboardSnapshot.read(board, version: version)
                let run = try TypingSession(snapshot: text, presenter: menu.presenter, target: target,
                                            initial: initial)
                session = run
                update(run, after: 0.20)
            } catch {
                menu.show(.stopped(error.localizedDescription))
            }
            return
        }
        guard let session else { return }
        let previous = session.phase
        switch action {
        case .pause: session.togglePause()
        case .next: session.nextSentence()
        case .cancel: session.cancel()
        case .start: break
        }
        if previous != session.phase { update(session, after: 0.08) }
    }

    private func update(_ run: TypingSession, after delay: TimeInterval? = nil) {
        guard session === run else { return }
        timer?.invalidate()
        timer = nil
        switch run.phase {
        case .typing: menu.show(.typing(run.position * 100 / run.plan.steps.count))
        case .paused: menu.show(.paused)
        case .waiting: menu.show(.waiting)
        case .cancelled: menu.show(.cancelled)
        case .completed: menu.show(.completed)
        case .stopped(let error): menu.show(.stopped(error.localizedDescription))
        }
        guard run.phase.active else {
            session = nil // Release clipboard text, the field contents and the AX handle.
            return
        }
        let fire = Date(timeIntervalSinceNow: delay ?? run.nextDelay(wpm: menu.wpm))
        let next = Timer(fire: fire, interval: 0, repeats: false) { [weak self, weak run] fired in
            guard let self, let run, self.timer === fired, self.session === run else { return }
            run.tick()
            self.update(run)
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }
}
