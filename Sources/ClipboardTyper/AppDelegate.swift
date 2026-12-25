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
    private var starting = false
    private var activePID: pid_t?
    private let brave = BraveFocus()
    private var timer: Timer?
    private lazy var menu = StatusMenu { [weak self] action in self?.handle(action) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.onOpen = { [weak self] in self?.prepareBrowser() }
        menu.show(.ready)
        do {
            let keys = try GlobalHotKeys(shortcuts: menu.settings.shortcuts) { [weak self] slot in
                guard let self, !self.menu.intercept(slot) else { return }
                self.handle(slot.action)
            }
            hotKeys = keys
            menu.settings.registerShortcut = { [weak self] slot, shortcut in
                guard let self, let keys = self.hotKeys, self.session == nil, !self.starting else {
                    return "Finish typing before changing the shortcut."
                }
                if let error = keys.change(slot, to: shortcut) { return error }
                self.menu.configureShortcuts(keys.bindings)
                return nil
            }
            menu.configureShortcuts(keys.bindings)
        } catch {
            menu.configureShortcuts(nil, error: error.localizedDescription)
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(activated(_:)),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(interrupted(_:)), name: name, object: nil)
        }
        prepareBrowser()
    }

    @objc private func activated(_ notification: Notification) {
        prepareBrowser()
    }

    private func prepareBrowser() {
        guard session == nil, !starting else { return }
        brave.prepareFrontmost()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        session?.cancel()
        brave.finish()
        hotKeys = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func interrupted(_ notification: Notification) {
        if notification.name == NSWorkspace.didDeactivateApplicationNotification {
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard WorkspaceFocus.shouldStop(target: activePID ?? brave.pid,
                deactivated: app?.processIdentifier,
                frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier) else { return }
        }
        session?.lostFocus()
        brave.finish()
        if let session { update(session) }
        if notification.name == NSWorkspace.activeSpaceDidChangeNotification { prepareBrowser() }
    }

    private func handle(_ requested: TyperAction) {
        let action = requested.routed(runActive: session != nil)
        if action == .start {
            guard session == nil, !starting, !menu.toolOpen else { return }
            starting = true
            defer { starting = false }
            do {
                let token = brave.generation
                guard let intendedPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
                    throw StopReason.focus
                }
                let board = NSPasteboard.general
                let version = board.changeCount
                let target = try AccessibilityTarget(intendedPID: intendedPID)
                let initial = try target.checkedState()
                try brave.validateCapture(pid: target.pid, generation: token)
                let text = try ClipboardSnapshot.read(board, version: version)
                let run = try TypingSession(snapshot: text, presenter: menu.presenter, target: target,
                                            initial: initial)
                try brave.validateCapture(pid: target.pid, generation: token, handoff: true)
                activePID = target.pid
                session = run
                update(run, after: 0.20)
            } catch {
                menu.show(.stopped(error.localizedDescription))
            }
            return
        }
        guard let session else {
            if action == .cancel && starting { brave.finish() }
            return
        }
        let previous = session.phase
        switch action {
        case .pause: session.togglePause()
        case .next: session.nextSentence()
        case .rewind:
            guard previous != .rewinding else { return }
            timer?.invalidate()
            session.rewind()
            update(session)
            return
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
        case .waiting: menu.show(run.replayReady ? .replay : .waiting)
        case .rewinding: menu.show(.rewinding)
        case .cancelled: menu.show(.cancelled)
        case .completed: menu.show(.completed)
        case .stopped(let error): menu.show(.stopped(error.localizedDescription))
        }
        guard run.phase.active else {
            activePID = nil
            session = nil // Release clipboard text, the field contents and the AX handle.
            return
        }
        let fire = Date(timeIntervalSinceNow: delay ?? run.nextDelay(settings: menu.timing))
        let next = Timer(fire: fire, interval: 0, repeats: false) { [weak self, weak run] fired in
            guard let self, let run, self.timer === fired, self.session === run else { return }
            run.tick()
            self.update(run)
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }
}
