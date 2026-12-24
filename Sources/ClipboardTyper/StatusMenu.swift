import AppKit
import ApplicationServices

/// Native status menu. The only overlay is a click-through explanation on failure.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let accessStatus = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let presenterItem = NSMenuItem(title: "Presenter Mode", action: nil, keyEquivalent: "")
    private let settings = SettingsModel(store: .standard)
    private lazy var panel = TimingPanel(model: settings)
    private let settingsItem = NSMenuItem(title: "Typing Settings…", action: nil, keyEquivalent: ",")
    var timing: TimingSettings { settings.timing }
    var presenter: Bool { settings.presenter }
    private var commands = [TyperAction: NSMenuItem]()
    private var warning: NSPanel?
    private var resetTimer: Timer?
    private var lastDisplay: Display?
    private let startStatus = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var bindings: ShortcutBindings?
    var onOpen: (() -> Void)?
    private let performAction: (TyperAction) -> Void
    init(performAction: @escaping (TyperAction) -> Void) {
        self.performAction = performAction
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.setAccessibilityLabel(AppIdentity.displayName)
        menu.addItem(header())
        accessStatus.isEnabled = false
        menu.addItem(accessStatus)
        startStatus.isEnabled = false
        menu.addItem(startStatus)
        menu.addItem(.separator())
        addCommand(.start, "Type Clipboard", "play.fill")
        addCommand(.pause, "Pause", "pause.fill")
        addCommand(.next, "Next Sentence", "arrow.right.circle.fill")
        addCommand(.rewind, "Rewind Take", "arrow.left.circle.fill")
        addCommand(.cancel, "Cancel", "stop.fill")
        menu.addItem(.separator())
        presenterItem.target = self
        presenterItem.action = #selector(togglePresenter)
        presenterItem.state = presenter ? .on : .off
        presenterItem.toolTip = "Wait after each sentence until you press " + TyperAction.next.shortcut
        menu.addItem(presenterItem)
        settingsItem.target = self
        settingsItem.action = #selector(openSettings)
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        let rehearsal = menu.addItem(withTitle: "Open Offline Rehearsal…", action: #selector(openRehearsal), keyEquivalent: "")
        rehearsal.target = self
        menu.addItem(withTitle: "Quit " + AppIdentity.displayName, action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
        show(.ready)
    }

    private func header() -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 298, height: 68))
        let title = NSTextField(labelWithString: AppIdentity.displayName)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.frame = NSRect(x: 14, y: 43, width: 270, height: 19)
        detail.frame = NSRect(x: 14, y: 2, width: 270, height: 40)
        detail.font = .systemFont(ofSize: 11.5)
        detail.textColor = .secondaryLabelColor
        view.addSubview(title)
        view.addSubview(detail)
        let header = NSMenuItem()
        header.view = view
        return header
    }

    private func addCommand(_ action: TyperAction, _ title: String, _ symbol: String) {
        let command = NSMenuItem(title: title, action: #selector(selected(_:)),
                                 keyEquivalent: action.shortcut.suffix(1).lowercased())
        if action == .rewind {
            command.keyEquivalent = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        }
        command.keyEquivalentModifierMask = [.control, .option, .command]
        command.tag = Int(action.rawValue)
        command.target = self
        command.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        commands[action] = command
        menu.addItem(command)
    }

    func menuWillOpen(_ menu: NSMenu) {
        onOpen?()
        // The menu shows the error itself. Keep the overlay out of its way.
        warning?.orderOut(nil)
        // Check this process without prompting, reading a field or starting a take.
        accessStatus.title = AXIsProcessTrusted() ? "Accessibility granted" : "Accessibility not granted"
        if let bindings { startStatus.title = bindings.startStatus }
        presenterItem.state = presenter ? .on : .off
        settingsItem.title = "Typing Settings…  ·  \(timing.wpm) WPM"
        if case .ready = lastDisplay { show(.ready) }
    }

    @objc private func openSettings() {
        panel.orderFrontRegardless()
    }

    func configureShortcuts(_ keys: ShortcutBindings?, error: String? = nil) {
        bindings = keys
        startStatus.title = keys?.startStatus ?? "Shortcuts unavailable · Use Type Clipboard"
        for (action, command) in commands where keys?.available(action) != true {
            command.keyEquivalent = ""
            command.toolTip = (keys?.failure(action) ?? "Shortcut unavailable") + ". Use this menu item."
        }
        if keys?.nextArrowAvailable == true {
            commands[.next]?.keyEquivalent = String(UnicodeScalar(NSRightArrowFunctionKey)!)
            commands[.next]?.toolTip = keys?.failure(.next) ?? "Also available with " + TyperAction.next.shortcut
            settings.nextKey = TyperAction.nextArrowShortcut
        } else {
            settings.nextKey = keys?.available(.next) == true ? TyperAction.next.shortcut : "Next Sentence"
        }
        presenterItem.toolTip = "Wait for " + settings.nextKey + " after each sentence."
        let unavailable = [TyperAction.start, .cancel, .pause, .next].compactMap { keys?.failure($0) }
        if let error { show(.stopped(error)) }
        else if !unavailable.isEmpty { show(.stopped(unavailable.joined(separator: ", ") + ". Use the menu.")) }
        else { show(.ready) }
    }

    @objc private func selected(_ sender: NSMenuItem) {
        if let action = TyperAction(rawValue: UInt32(sender.tag)) { performAction(action) }
    }

    @objc private func togglePresenter() {
        settings.presenter.toggle()
        presenterItem.state = presenter ? .on : .off
        show(.ready)
    }

    @objc private func openRehearsal() {
        if let file = Bundle.main.url(forResource: "chat", withExtension: "html") {
            NSWorkspace.shared.open(file)
        }
    }

    enum Display: Equatable {
        case ready, typing(Int), paused, waiting, rewinding, replay, completed, cancelled, stopped(String)

        enum WarningAction { case show, clear, preserve }

        var warningAction: WarningAction {
            switch self {
            case .ready: return .preserve
            case .stopped: return .show
            default: return .clear
            }
        }

        var runActive: Bool {
            switch self {
            case .typing, .paused, .waiting, .rewinding, .replay: return true
            default: return false
            }
        }

        func allows(_ action: TyperAction) -> Bool {
            switch action {
            case .start: return !runActive
            case .cancel: return runActive
            case .next: return self == .waiting || self == .replay
            case .pause: return runActive && self != .waiting && self != .replay && self != .rewinding
            case .rewind: return runActive && self != .replay && self != .rewinding
            }
        }
    }

    func show(_ display: Display) {
        if lastDisplay == display && display.runActive { return }
        lastDisplay = display
        // Refreshing the menu must not discard an actionable error.
        if display.warningAction != .preserve || warning == nil {
            resetTimer?.invalidate()
            warning?.orderOut(nil)
            warning = nil
        }
        let text: String
        let badge: String
        var symbol = "keyboard"
        let active = display.runActive
        let error = display.warningAction == .show
        switch display {
        case .ready:
            badge = ""
            if bindings?.available(.start) != true {
                text = "Focus a field, then choose Type Clipboard from this menu."
            } else if presenter {
                text = "Focus a field and press \(TyperAction.start.shortcut).\nUse \(settings.nextKey) after each sentence."
            } else {
                text = "Copy text, focus a field and press \(TyperAction.start.shortcut).\nYou decide when to send."
            }
        case .typing(let percent):
            badge = "\(percent)%"
            text = "Typing · \(percent)% complete\nKeep the caret in place."
        case .paused:
            badge = "Paused"
            symbol = "pause.circle.fill"
            text = bindings?.available(.pause) == true ? "Paused · \(TyperAction.pause.shortcut) to resume.\nKeep the caret in place."
                                : "Paused. Choose Resume when you’re ready."
        case .waiting:
            badge = "Next"
            symbol = "forward.end.circle.fill"
            text = bindings?.available(.next) == true ? "Waiting for you. Press \(settings.nextKey)\nto type the next sentence."
                                : "Waiting for you. Choose Next Sentence to continue."
        case .rewinding:
            badge = "Checking"
            symbol = "hourglass"
            text = "Checking the rewind. Keep the field focused and wait for Replay."
        case .replay:
            badge = "Replay"
            symbol = "arrow.counterclockwise.circle.fill"
            text = "Take removed. Use \(settings.nextKey) to replay it."
        case .completed:
            badge = "Done"
            symbol = "checkmark.circle.fill"
            text = "Typing complete. Review the text and send it yourself when you’re ready."
        case .cancelled:
            badge = "Cancelled"
            symbol = "stop.circle"
            text = "Cancelled. An edit in progress can still finish. Check the draft and selection."
        case .stopped(let reason):
            badge = "Stopped"
            symbol = "exclamationmark.triangle.fill"
            text = reason
        }
        detail.stringValue = text
        detail.textColor = error ? .labelColor : .secondaryLabelColor
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppIdentity.displayName)
        item.button?.title = badge.isEmpty ? "" : " " + badge
        item.button?.toolTip = AppIdentity.displayName + "\n" + text
        if settings.runActive != active { settings.runActive = active }
        for (action, command) in commands { command.isEnabled = display.allows(action) }
        commands[.pause]?.title = "Pause"
        commands[.pause]?.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: nil)
        presenterItem.isEnabled = !active
        commands[.next]?.title = display == .replay ? "Replay Take" : "Next Sentence"
        if case .paused = display {
            commands[.pause]?.title = "Resume"
            commands[.pause]?.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        }
        if error { displayWarning(text, title: "Key Cosplay stopped") }
        if error || (!active && !badge.isEmpty) {
            resetTimer = Timer.scheduledTimer(withTimeInterval: error ? 6 : 3, repeats: false) { [weak self] _ in
                if error {
                    self?.warning?.orderOut(nil)
                    self?.warning = nil
                    self?.item.button?.title = ""
                } else { self?.show(.ready) }
            }
        }
    }

    private func displayWarning(_ message: String, title heading: String) {
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let box = NSRect(x: frame.maxX - 360, y: frame.maxY - 90, width: 344, height: 78)
        let panel = NSPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: box.size))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        let title = NSTextField(labelWithString: heading)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.frame = NSRect(x: 16, y: 48, width: 312, height: 18)
        let reason = NSTextField(wrappingLabelWithString: message)
        reason.font = .systemFont(ofSize: 12)
        reason.frame = NSRect(x: 16, y: 4, width: 312, height: 41)
        background.addSubview(title)
        background.addSubview(reason)
        panel.contentView = background
        warning = panel
        panel.orderFrontRegardless()
    }
}
