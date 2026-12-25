import AppKit
import ApplicationServices

/// Native status menu. The only overlay is a click-through explanation on failure.
final class StatusMenu: NSObject, NSMenuDelegate {
    // Jade's helmet, crest, visor and keyboard grille. Knock the details
    // out of a solid silhouette so macOS can tint it on either menu bar.
    static let helmet: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            c.setFillColor(NSColor.black.cgColor)
            c.move(to: CGPoint(x: 2, y: 10))
            c.addCurve(to: CGPoint(x: 18, y: 10), control1: CGPoint(x: 2, y: 20.4),
                       control2: CGPoint(x: 18, y: 20.4))
            for (x, y) in [(19, 7), (17.6, 7), (20, 3.7), (16.5, 1.5), (14, 2),
                           (12, 0.4), (8, 0.4), (6, 2), (3.5, 1.5), (0, 3.7),
                           (2.4, 7), (1, 7)] {
                c.addLine(to: CGPoint(x: x, y: y))
            }
            c.closePath()
            c.fillPath()
            c.setBlendMode(.clear)
            c.setLineWidth(1)
            c.move(to: CGPoint(x: 2, y: 11))
            c.addQuadCurve(to: CGPoint(x: 18, y: 11), control: CGPoint(x: 10, y: 15))
            c.strokePath()
            c.fillEllipse(in: CGRect(x: 8, y: 11, width: 4, height: 4))
            c.setBlendMode(.normal)
            c.fillEllipse(in: CGRect(x: 9, y: 12, width: 2, height: 2))
            c.setBlendMode(.clear)
            c.move(to: CGPoint(x: 4, y: 9))
            c.addQuadCurve(to: CGPoint(x: 16, y: 9), control: CGPoint(x: 10, y: 11))
            c.addLine(to: CGPoint(x: 14.5, y: 7))
            c.addQuadCurve(to: CGPoint(x: 5.5, y: 7), control: CGPoint(x: 10, y: 6))
            c.fillPath()
            for x: CGFloat in [6, 9, 12] { c.fill(CGRect(x: x, y: 4, width: 2, height: 1.5)) }
            c.fill(CGRect(x: 7, y: 2, width: 6, height: 1))
            c.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = AppIdentity.displayName
        return image
    }()

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let accessStatus = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let presenterItem = NSMenuItem(title: "Presenter Mode", action: nil, keyEquivalent: "")
    let settings = SettingsModel(store: .standard)
    private var tool: SettingsToolPanel?
    var toolOpen: Bool { tool != nil }
    private lazy var panel = TimingPanel(model: settings)
    private let tryItem = NSMenuItem(title: "Try it…", action: #selector(openTryIt), keyEquivalent: "")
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
        settings.openTool = { [weak self] kind in self?.openTool(kind) }
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.setAccessibilityLabel(AppIdentity.displayName)
        menu.addItem(header())
        addCommand(.start, "Type Clipboard", "play.fill")
        addCommand(.pause, "Pause", "pause.fill")
        addCommand(.next, "Next Sentence", "arrow.right.circle.fill")
        addCommand(.rewind, "Rewind Take", "arrow.left.circle.fill")
        addCommand(.cancel, "Cancel", "stop.fill")
        menu.addItem(.separator())
        presenterItem.target = self
        presenterItem.action = #selector(togglePresenter)
        presenterItem.state = presenter ? .on : .off
        presenterItem.toolTip = "Wait after each sentence until you press " + settings.nextKey
        tryItem.target = self
        tryItem.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: nil)
        menu.addItem(tryItem)
        settingsItem.target = self
        settingsItem.action = #selector(openSettings)
        settingsItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        menu.addItem(settingsItem)
        menu.addItem(presenterItem)
        let status = NSMenu(title: "Status")
        status.autoenablesItems = false
        for row in [accessStatus, startStatus] {
            row.isEnabled = false
            status.addItem(row)
        }
        menu.addItem(withTitle: "Status", action: nil, keyEquivalent: "").submenu = status
        menu.addItem(.separator())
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
        // Carbon owns delivery. Display the registered labels separately so
        // menu equivalents cannot trigger a second action or a retired key.
        let command = NSMenuItem(title: title, action: #selector(selected(_:)), keyEquivalent: "")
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
        startStatus.title = bindings?.startStatus ?? "Shortcuts unavailable · Use Type Clipboard"
        if toolOpen { startStatus.title = "Close Try it or Shortcuts to resume external typing." }
        presenterItem.state = presenter ? .on : .off
        settingsItem.title = "Typing Settings…"
        if case .ready = lastDisplay { show(.ready) }
    }

    @objc private func openTryIt() {
        guard !settings.runActive else { return }
        if tool?.isRehearsal == false { tool?.close() }
        openTool(.rehearsal)
    }

    @objc private func openSettings() {
        panel.orderFrontRegardless()
    }

    private func openTool(_ kind: SettingsTool) {
        guard !settings.runActive else { return }
        if let tool {
            NSApp.activate(ignoringOtherApps: true)
            tool.makeKeyAndOrderFront(nil)
            return
        }
        let window = SettingsToolPanel(kind: kind, model: settings)
        tool = window
        commands[.start]?.isEnabled = false
        window.onClose = { [weak self] in
            guard let self else { return }
            self.tool = nil
            self.commands[.start]?.isEnabled = !self.settings.runActive
            if case .ready = self.lastDisplay { self.show(.ready) }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // Registered combinations arrive here instead of as local keyDown events.
    func intercept(_ slot: ShortcutSlot) -> Bool {
        guard let tool else { return false }
        tool.handleShortcut(slot)
        return true
    }

    func configureShortcuts(_ keys: ShortcutBindings?, error: String? = nil) {
        bindings = keys
        startStatus.title = keys?.startStatus ?? "Shortcuts unavailable · Use Type Clipboard"
        settings.nextKey = keys?.preferred(.next)?.label ?? "Next Sentence"
        presenterItem.toolTip = "Wait for " + settings.nextKey + " after each sentence."
        var failures = [ShortcutSlot: String]()
        for slot in ShortcutSlot.allCases {
            failures[slot] = error ?? keys?.failure(slot)
        }
        settings.unavailable = failures
        let unavailable = ShortcutSlot.allCases.compactMap { failures[$0] }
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
        var symbol: String? = nil
        let active = display.runActive
        let error = display.warningAction == .show
        let toggles = ShortcutSlot.allCases.filter {
            $0.action.routed(runActive: true) == .pause && bindings?.available($0) == true
        }.map { settings.shortcuts[$0].label }.joined(separator: " or ")
        switch display {
        case .ready:
            badge = ""
            let trigger = bindings?.shortcuts[.start].label ?? settings.shortcuts[.start].label
            if toolOpen {
                text = "External typing is off while Try it or Shortcuts is open."
            } else if bindings?.available(.start) != true {
                text = "Focus a field, then choose Type Clipboard from this menu."
            } else if presenter {
                text = "Focus a field and press \(trigger).\nUse \(settings.nextKey) after each sentence."
            } else {
                text = "Copy text, focus a field and press \(trigger).\nYou decide when to send."
            }
        case .typing(let percent):
            badge = "\(percent)%"
            text = "Typing · \(percent)% complete\n" + (toggles.isEmpty ? "Keep the caret in place." : "Press \(toggles) to pause.")
        case .paused:
            badge = "Paused"
            symbol = "pause.circle.fill"
            text = !toggles.isEmpty ? "Paused · \(toggles) to resume.\nKeep the caret in place."
                                : "Paused. Choose Resume when you’re ready."
        case .waiting:
            badge = "Next"
            symbol = "forward.end.circle.fill"
            text = bindings?.preferred(.next) != nil ? "Waiting for you. Press \(settings.nextKey)\nto type the next sentence."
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
        item.button?.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: AppIdentity.displayName) } ?? Self.helmet
        item.button?.title = badge.isEmpty ? "" : " " + badge
        item.button?.toolTip = AppIdentity.displayName + "\n" + text
        if settings.runActive != active { settings.runActive = active }
        tryItem.isEnabled = !active
        presenterItem.isEnabled = !active
        let titles: [TyperAction: String] = [
            .start: "Type Clipboard", .pause: display == .paused ? "Resume" : "Pause",
            .next: display == .replay ? "Replay Take" : "Next Sentence",
            .rewind: "Rewind Take", .cancel: "Cancel"
        ]
        for (action, command) in commands {
            command.isEnabled = display.allows(action) && !(action == .start && toolOpen)
            // While running, show both registered toggles on the one Pause / Resume command.
            command.isHidden = action == .start ? active : !display.allows(action)
            let labels = ShortcutSlot.allCases.filter {
                $0.action.routed(runActive: active) == action && bindings?.available($0) == true
            }.compactMap { bindings?.shortcuts[$0].label }
            command.title = (titles[action] ?? "") + (labels.isEmpty ? "" : "     " + labels.joined(separator: "  /  "))
            command.toolTip = labels.isEmpty ? "Shortcut unavailable. Use this menu item." : nil
        }
        commands[.pause]?.image = NSImage(systemSymbolName: display == .paused ? "play.fill" : "pause.fill",
                                         accessibilityDescription: nil)
        if error { displayWarning(text, title: "Key Cosplay stopped") }
        if error || (!active && !badge.isEmpty) {
            let timer = Timer(timeInterval: error ? 6 : 3, repeats: false) { [weak self] _ in
                if error {
                    self?.warning?.orderOut(nil)
                    self?.warning = nil
                    // Keep the stop reason in the menu and tooltip after the badge expires.
                    self?.item.button?.image = Self.helmet
                    self?.item.button?.title = ""
                } else { self?.show(.ready) }
            }
            resetTimer = timer
            RunLoop.main.add(timer, forMode: error ? .common : .default)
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
