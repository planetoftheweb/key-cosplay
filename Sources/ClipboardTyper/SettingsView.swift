import AppKit
import SwiftUI
import ServiceManagement

/// Missing timing pins use factory defaults. Fresh profiles start with Presenter pinned off.
struct PinnedDefaults {
    var speed: Int?
    var variation: Int?
    var wordPause: Int?
    var punctuationPause: Int?
    var commaReduction: Int?
    var presenter: Bool?

    init(store: UserDefaults?) {
        let saved = store?.object(forKey: "pinnedDefaults") as? [String: Any] ?? [:]
        func number(_ key: String, in range: ClosedRange<Int>) -> Int? {
            guard let value = saved[key] as? Int, range.contains(value) else { return nil }
            return value
        }
        speed = number("speed", in: TimingSettings.speeds)
        variation = number("variation", in: TimingSettings.variations)
        wordPause = number("wordPause", in: TimingSettings.wordPauses)
        punctuationPause = number("punctuationPause", in: TimingSettings.punctuationPauses)
        commaReduction = number("commaReduction", in: TimingSettings.commaReductions)
        presenter = saved["presenter"] as? Bool
        if store?.object(forKey: "presenter") == nil && store?.object(forKey: "pinnedDefaults") == nil {
            presenter = false
        }
    }

    func save(to store: UserDefaults) {
        var saved: [String: Any] = [:]
        saved["speed"] = speed
        saved["variation"] = variation
        saved["wordPause"] = wordPause
        saved["punctuationPause"] = punctuationPause
        saved["commaReduction"] = commaReduction
        saved["presenter"] = presenter
        store.set(saved, forKey: "pinnedDefaults")
    }

    func applying(to timing: TimingSettings) -> TimingSettings {
        timing.changing(speed: speed, variationPercent: variation, wordPauseMS: wordPause,
                        punctuationPauseMS: punctuationPause, commaReductionPercent: commaReduction)
    }
}

/// The panel and status menu share one set of preferences. Previews pass no store.
final class SettingsModel: ObservableObject {
    @Published var pinned: PinnedDefaults {
        didSet {
            guard let store else { return }
            pinned.save(to: store)
            if oldValue.presenter != nil && pinned.presenter == nil {
                store.set(presenter, forKey: "presenter")
            }
        }
    }
    // Live slider changes are experiments. Never write them over saved defaults.
    @Published var timing: TimingSettings
    private var hasOpenedRehearsal = false
    @Published var presenter: Bool {
        didSet {
            if pinned.presenter == nil { store?.set(presenter, forKey: "presenter") }
        }
    }
    @Published var runActive = false
    // Lives across tool windows, never written to preferences.
    @Published var rehearsalDraft = ""
    @Published var nextKey: String
    @Published private(set) var shortcuts: ShortcutSet
    @Published var unavailable: [ShortcutSlot: String] = [:]
    @Published private(set) var recording: ShortcutSlot?
    @Published private(set) var shortcutError: String?
    var registerShortcut: ((ShortcutSlot, Shortcut) -> String?)?
    var openTool: ((SettingsTool) -> Void)?
    private let store: UserDefaults?

    var timingDefaults: TimingSettings {
        pinned.applying(to: .defaults.changing(punctuationMarks: timing.punctuationMarks, shortMarks: timing.shortMarks))
    }

    func setPunctuationMarks(_ marks: String) {
        let updated = timing.changing(punctuationMarks: marks)
        guard updated != timing else { return }
        timing = updated
        store?.set(updated.punctuationMarks, forKey: "punctuationMarks")
    }

    func setShortMarks(_ marks: String) {
        let updated = timing.changing(shortMarks: marks)
        guard updated != timing else { return }
        timing = updated
        store?.set(updated.shortMarks, forKey: "shortMarks")
    }

    func restorePunctuationMarks() {
        setPunctuationMarks(TimingSettings.standardMarks)
    }

    var resetTimingHelp: String {
        let defaults = timingDefaults
        return "Restore speed \(defaults.speed), ±\(defaults.variationPercent)% variation, \(defaults.wordPauseMS) ms word pause and \(defaults.punctuationPauseMS) ms punctuation pause. Selected marks will be \(defaults.commaReductionPercent)% shorter."
    }

    func beginRehearsal() {
        guard !hasOpenedRehearsal else { return }
        hasOpenedRehearsal = true
        // Leave last-used preferences from older versions untouched on first open.
        timing = timingDefaults
    }

    func resetTiming() {
        timing = timingDefaults
        if let store { timing.save(to: store) }
    }

    func record(_ slot: ShortcutSlot?) {
        recording = runActive ? nil : slot
        shortcutError = nil
    }

    func capture(_ key: Shortcut?) {
        guard let slot = recording, !runActive else { return }
        guard let key else {
            shortcutError = "Unsupported key. Try ⌃, ⌥ or ⌘ with a different key, or use an F-key."
            return
        }
        apply(slot, key)
    }

    func restore(_ slot: ShortcutSlot) {
        guard recording == nil else { return }
        apply(slot, slot.standard)
    }

    private func apply(_ slot: ShortcutSlot, _ key: Shortcut) {
        guard !runActive else { return }
        guard let registerShortcut else {
            shortcutError = "Shortcut handler unavailable. Use the menu."
            return
        }
        shortcutError = shortcuts.conflict(slot, key) ?? registerShortcut(slot, key)
        guard shortcutError == nil else { return }
        shortcuts[slot] = key
        if let store { shortcuts.save(store) }
        record(nil)
    }

    init(store: UserDefaults? = nil) {
        self.store = store
        let loaded = store.map(ShortcutSet.load) ?? ShortcutSet()
        shortcuts = loaded
        nextKey = loaded[.next].label
        let defaults = PinnedDefaults(store: store)
        pinned = defaults
        timing = defaults.applying(to: store.map { TimingSettings(store: $0) } ?? .defaults)
        presenter = defaults.presenter ?? store?.bool(forKey: "presenter") ?? false
    }
}

private extension Color {
    init(_ hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct StageColors {
    let dark: Bool
    let deep = Color(0x102B2E)
    let gold = Color(0xFFD07E)
    let rehearsalBase = Color(0xF6F5EF)
    let rehearsalControls = Color(0xE3F0E9)
    let rehearsalOutput = Color(0xE4EFF2)
    var base: Color { dark ? deep : Color(0xFDFBF6) }
    var panel: Color { Color(dark ? 0x1C393A : 0xFFFFFF) }
    var ink: Color { Color(dark ? 0xF4F4EA : 0x18393B) }
    var muted: Color { Color(dark ? 0xBCCFCA : 0x4C6364) }
    var line: Color { Color(dark ? 0x365652 : 0xDFE5DC) }
    var jade: Color { Color(dark ? 0x60EBC0 : 0x00705B) }
    var ocean: Color { Color(dark ? 0x74D6EB : 0x116787) }
    var amber: Color { Color(dark ? 0xFFD07E : 0x97510A) }
    var track: Color { Color(dark ? 0x8DA59F : 0x7B8E89) }
}

/// An experiment leaves the old default intact until the user clicks again.
struct DefaultPin<Value: Equatable>: View {
    let title: String
    let current: Value
    @Binding var pinned: Value?
    let format: (Value) -> String
    @Environment(\.colorScheme) private var scheme

    // Timing always has a default. Presenter can still follow the last toggle.
    var factory: Value? = nil
    private var saved: Value? { pinned ?? factory }
    var isCurrent: Bool { saved == current }

    var rollover: String {
        if isCurrent {
            if factory != nil {
                return "\(title) defaults to \(format(current)). Change the value, then click the pin to save a new default."
            }
            return "\(title) defaults to \(format(current)). Click to unpin and remember the last value you use."
        }
        if let saved {
            return "Click to change the \(title) default from \(format(saved)) to \(format(current))."
        }
        return "Click to make \(format(current)) your default for \(title)."
    }

    func toggle() {
        guard !isCurrent || factory == nil else { return }
        pinned = isCurrent ? nil : current
    }

    var body: some View {
        let palette = StageColors(dark: scheme == .dark)
        Button(action: toggle) {
            Image(systemName: isCurrent ? "pin.fill" : "pin")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(isCurrent ? (palette.dark ? palette.deep : .white) : palette.muted)
                .frame(width: 26, height: 26)
                .background(Circle().fill(isCurrent ? palette.jade : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) default")
        .accessibilityValue(saved.map(format) ?? "Last used value")
        .accessibilityHint(rollover)
        .help(rollover)
    }
}

struct PresenterDefaultPin: View {
    @ObservedObject var model: SettingsModel
    var body: some View {
        DefaultPin(title: "Presenter mode", current: model.presenter, pinned: $model.pinned.presenter,
                   format: { $0 ? "On" : "Off" })
            .disabled(model.runActive)
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var login = LoginItem()
    let artwork: NSImage
    var type: InterfaceType = .bundled
    @Environment(\.colorScheme) private var scheme
    private var palette: StageColors { StageColors(dark: scheme == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 9) {
                HStack {
                    Text("Typing rhythm").font(type.display(19))
                    Spacer()
                    Button { model.resetTiming() } label: {
                        Label("Reset timing", systemImage: "arrow.counterclockwise")
                            .font(type.body(13, weight: 660)).foregroundColor(palette.jade)
                    }.buttonStyle(.plain).help(model.resetTimingHelp)
                }
                TimingControls(model: model, type: type, compact: false)
                    .padding(.horizontal, 16).background(card)
                VStack(spacing: 9) {
                    presenterRow
                    Divider()
                    loginRow
                }.padding(.horizontal, 14).padding(.vertical, 10).background(card)
                HStack(spacing: 12) {
                    Button { model.openTool?(.rehearsal) } label: {
                        Label("Try it…", systemImage: "play.fill").font(type.body(14, weight: 710))
                            .frame(width: 120, height: 40).foregroundColor(palette.deep)
                            .background(RoundedRectangle(cornerRadius: 10).fill(palette.gold))
                    }.help("Paste or edit text and preview it here")
                    Button { model.openTool?(.shortcuts) } label: {
                        HStack {
                            Label("Shortcuts…", systemImage: "command").font(type.body(14, weight: 680))
                            Spacer()
                            Text(model.shortcuts[.start].label).font(type.mono(14)).foregroundColor(palette.gold)
                        }.foregroundColor(.white).padding(.horizontal, 10).frame(height: 40)
                            .contentShape(Rectangle())
                    }
                }.buttonStyle(.plain).disabled(model.runActive).padding(10)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(0x18393B)))
            }.padding(.horizontal, 24).padding(.vertical, 10)
        }
        .frame(width: 464)
        .foregroundColor(palette.ink)
        .background(palette.base)
        .fixedSize(horizontal: true, vertical: true)
    }

    private var loginRow: some View {
        HStack {
            Toggle("Launch at Login", isOn: Binding(get: { login.enabled }, set: { login.setEnabled($0) }))
                .toggleStyle(.checkbox).font(type.body(15, weight: 680))
                .disabled(login.status == .requiresApproval || login.status == .notFound)
                .help("Open Key Cosplay in the menu bar when you log in to this Mac.")
            Spacer()
            if login.needsSettings {
                Button(login.status == .requiresApproval ? "Approve in Settings…" : "Check Login Items…") {
                    SMAppService.openSystemSettingsLoginItems()
                }.font(type.body(13)).help(login.error ?? "Manage Login Items in System Settings.")
            }
        }
        .onAppear { login.refresh() }
        .onHover { if $0 { login.refresh() } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            login.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in
            login.refresh()
        }
    }

    private var presenterRow: some View {
        HStack(spacing: 11) {
            Button {
                if !model.runActive { model.presenter.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.wave.2.fill").font(.system(size: 20))
                        .foregroundColor(palette.jade).frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Presenter mode").font(type.body(15, weight: 680))
                        Text(model.runActive ? "Change between runs" : "Next sentence with " + model.nextKey)
                            .font(type.body(13)).foregroundColor(palette.muted)
                    }
                    Spacer()
                    Capsule().fill(model.presenter ? palette.jade : palette.track)
                        .frame(width: 37, height: 22)
                        .overlay(Circle().fill(palette.dark ? palette.deep : Color.white).frame(width: 18, height: 18)
                            .offset(x: model.presenter ? 7.5 : -7.5))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(model.runActive)
                .accessibilityValue(model.presenter ? "On" : "Off")
            PresenterDefaultPin(model: model)
        }
    }

    private var hero: some View {
        ZStack(alignment: .leading) {
            palette.deep
            Canvas { context, size in
                // Echo the headband, visor and armor in the diagonal stripes.
                for (offset, width, color) in [(0.0, 12.0, 0xF1B65A), (20.0, 29.0, 0x49CCA2), (57.0, 122.0, 0x096956)] {
                    let x = size.width - 215 + offset
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + width, y: size.height))
                    path.addLine(to: CGPoint(x: x + width + 78, y: 0))
                    path.addLine(to: CGPoint(x: x + 78, y: 0))
                    path.closeSubpath()
                    context.fill(path, with: .color(Color(color)))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("TYPING SETTINGS").font(type.body(12,weight: 720)).tracking(1.8)
                    .foregroundColor(palette.gold)
                Text("Key Cosplay").font(type.display(34,weight: 810))
                    .foregroundColor(Color(0xFDFBF6))
            }.padding(.leading, 24).padding(.top, 14)
            HStack {
                Spacer()
                Image(nsImage: artwork).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 116, height: 116)
                    .shadow(color: .black.opacity(0.32), radius: 5, y: 3)
                    .padding(.trailing, 24).accessibilityHidden(true)
            }
        }.frame(height: 112).clipped()
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 16,style: .continuous).fill(palette.panel)
            .overlay(RoundedRectangle(cornerRadius: 16,style: .continuous).stroke(palette.line,lineWidth: 1))
    }
}

/// Each drag starts at a slider stop. Lock the axis so diagonal movement
/// can't flip the sign or compound the translation as SwiftUI redraws.
struct TimingValueDrag {
    private let start: Int
    private let horizontal: Bool

    init(index: Int, translation: CGSize) {
        start = index
        horizontal = abs(translation.width) >= abs(translation.height)
    }

    func index(at translation: CGSize, last: Int) -> Int {
        let distance = horizontal ? translation.width : -translation.height
        return min(last, max(0, start + Int((distance / 4).rounded())))
    }
}

private struct DraggableTimingValue: View {
    let title: String
    let label: String
    let index: Int
    let last: Int
    let set: (Int) -> Void
    @State private var drag: TimingValueDrag?

    var body: some View {
        Text(label).monospacedDigit()
            .frame(width: 92, height: 26)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { event in
                    let origin = drag ?? TimingValueDrag(index: index, translation: event.translation)
                    if drag == nil { drag = origin }
                    set(origin.index(at: event.translation, last: last))
                }
                .onEnded { _ in drag = nil })
            .help("Drag right or up to increase, left or down to decrease.")
            .accessibilityLabel(title).accessibilityValue(label)
            .accessibilityAdjustableAction { dir in set(index + (dir == .increment ? 1 : -1)) }
    }
}

/// A percentage reduction applies to the extra punctuation delay only.
struct ShortPauseControl: View {
    var editable = false
    @ObservedObject var model: SettingsModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let percent = model.timing.commaReductionPercent
        let title = "Pause reduction"
        let format: (Int) -> String = { "\($0)% shorter" }
        let label = format(percent)
        let tint = StageColors(dark: scheme == .dark).jade
        let set: (Int) -> Void = { value in
            let updated = model.timing.changing(commaReductionPercent: value)
            if updated != model.timing { model.timing = updated }
        }
        HStack(spacing: 8) {
            Text("Shorter for").font(.callout).fixedSize()
            if editable {
                TextField("None", text: Binding(get: { model.timing.shortMarks }, set: model.setShortMarks))
                    .font(.system(.body, design: .monospaced))
                    .disableAutocorrection(true).frame(width: 58)
                    .accessibilityLabel("Shorter pause marks")
                    .help("Choose marks from Pause after. Clear this field for full pauses on all marks.")
                Button { model.setShortMarks(TimingSettings.standardShortMarks) } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Restore shorter pause marks")
                .help("Restore comma and semicolon for shorter pauses.")
                .disabled(model.timing.shortMarks == TimingSettings.standardShortMarks)
            } else {
                Button { model.openTool?(.rehearsal) } label: {
                    Text(verbatim: model.timing.shortMarks.isEmpty ? "None" : model.timing.shortMarks)
                        .font(.system(.body, design: .monospaced)).lineLimit(1)
                        .frame(width: 62, alignment: .leading).foregroundColor(tint)
                }.buttonStyle(.plain).disabled(model.runActive).help("Edit shorter pause marks in Try it.")
            }
            Slider(value: Binding(get: { Double(percent) }, set: { set(Int($0.rounded())) }),
                   in: 0...Double(TimingSettings.commaReductions.upperBound)) { Text(title) }
                .labelsHidden().tint(tint).accessibilityValue(label)
                .accessibilityAdjustableAction { dir in set(percent + (dir == .increment ? 1 : -1)) }
                .help("Extra pause for selected marks is \(model.timing.commaPauseMS.formatted()) ms. Drag right to shorten it.")
            DraggableTimingValue(title: title, label: label, index: percent,
                                 last: TimingSettings.commaReductions.upperBound, set: set)
                .foregroundColor(scheme == .light ? tint : nil)
            DefaultPin(title: title, current: percent, pinned: $model.pinned.commaReduction,
                       format: format, factory: TimingSettings.defaults.commaReductionPercent)
                .disabled(model.runActive)
        }
    }
}

/// Both panels edit the same preferences and use the same discrete stops.
struct TimingControls: View {
    @ObservedObject var model: SettingsModel
    var type: InterfaceType = .bundled
    let compact: Bool
    @Environment(\.colorScheme) private var scheme
    private var palette: StageColors { StageColors(dark: scheme == .dark) }

    var body: some View {
        VStack(spacing: compact ? 8 : 0) {
            slider("Speed", "speedometer", "Higher numbers type faster", palette.jade,
                   model.timing.speed, TimingSettings.speedSteps, "",
                   $model.pinned.speed, TimingSettings.defaults.speed) { value in
                model.timing.changing(speed: value)
            }
            if !compact { Divider() }
            slider("Timing variation", "waveform.path", "Vary the typing rhythm", palette.amber,
                   model.timing.variationPercent, TimingSettings.variationSteps, "%",
                   $model.pinned.variation, TimingSettings.defaults.variationPercent) { value in
                model.timing.changing(variationPercent: value)
            }
            if !compact { Divider() }
            slider("Word pause", "space", "Extra time after each word", palette.ocean,
                   model.timing.wordPauseMS, TimingSettings.wordPauseSteps, "ms",
                   $model.pinned.wordPause, TimingSettings.defaults.wordPauseMS) { value in
                model.timing.changing(wordPauseMS: value)
            }
            if !compact { Divider() }
            slider("Punctuation pause", "text.quote", "Extra pause for the selected marks", palette.jade,
                   model.timing.punctuationPauseMS, TimingSettings.punctuationSteps, "ms",
                   $model.pinned.punctuationPause, TimingSettings.defaults.punctuationPauseMS, editMarks: true) { value in
                model.timing.changing(punctuationPauseMS: value)
            }
            if !compact {
                ShortPauseControl(model: model).padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder
    private func slider(_ title: String, _ symbol: String, _ hint: String, _ tint: Color,
                        _ value: Int, _ stops: [Int], _ unit: String, _ pinned: Binding<Int?>, _ factory: Int,
                        editMarks: Bool = false, change: @escaping (Int) -> TimingSettings) -> some View {
        let last = stops.count - 1
        let index = stops.firstIndex(where: { $0 >= value }) ?? last
        let fraction = CGFloat(index) / CGFloat(last)
        let suffix = unit.isEmpty ? "" : " " + unit
        let format: (Int) -> String = { unit == "%" ? "±\($0)%" : "\($0)\(suffix)" }
        let label = format(value)
        let pin = DefaultPin(title: title, current: value, pinned: pinned, format: format, factory: factory)
            .disabled(model.runActive)
        let set: (Int) -> Void = { proposed in
            let updated = change(stops[min(last, max(0, proposed))])
            if updated != model.timing { model.timing = updated }
        }
        if compact {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20).foregroundColor(tint)
                Text(title).frame(width: 128, alignment: .leading)
                Slider(value: Binding(get: { Double(index) }, set: { set(Int($0.rounded())) }),
                       in: 0...Double(last)) { Text(title) }
                    .labelsHidden().tint(tint).accessibilityValue(label).help(hint)
                    .accessibilityAdjustableAction { dir in set(index + (dir == .increment ? 1 : -1)) }
                DraggableTimingValue(title: title, label: label, index: index, last: last, set: set)
                    .foregroundColor(scheme == .light ? tint : nil)
                pin
            }
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 11) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                        .frame(width: 33, height: 33).foregroundColor(tint)
                        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.09)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(type.body(15, weight: 680))
                        if editMarks {
                            Button { model.openTool?(.rehearsal) } label: {
                                HStack(spacing: 5) {
                                    Text("Edit marks in Try it…").font(type.body(13))
                                    Text(verbatim: model.timing.punctuationMarks).font(type.mono(13))
                                        .lineLimit(1).frame(maxWidth: 75, alignment: .leading)
                                }.foregroundColor(palette.jade)
                            }.buttonStyle(.plain).disabled(model.runActive).help(hint)
                        } else {
                            Text(hint).font(type.body(13)).foregroundColor(palette.muted)
                        }
                    }
                    Spacer()
                    Text(label).font(type.mono(15))
                        .foregroundColor(tint)
                    pin
                }
                GeometryReader { geo in
                    let width = max(1, geo.size.width - 18)
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.track).frame(height: 6)
                        Capsule().fill(tint).frame(width: 9 + fraction * width,height: 6)
                        Circle().fill(palette.panel).overlay(Circle().stroke(tint,lineWidth: 3))
                            .frame(width: 16,height: 16).shadow(color: Color.black.opacity(0.16),radius: 2,y: 1)
                            .offset(x: 1 + fraction * width)
                    }.frame(height: 22).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                        let ratio = min(1,max(0,(g.location.x-9) / width))
                        set(Int((ratio * CGFloat(last)).rounded()))
                    })
                }.frame(height: 22)
                .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(label)
                .accessibilityAdjustableAction { dir in set(index + (dir == .increment ? 1 : -1)) }
                .help("\(hint) · \(stops[0])–\(stops[last])\(suffix)")
            }
            .padding(.vertical, 8)
        }
    }
}

/// Non-activating so adjustments don't take the caret away from the target.
final class TimingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(model: SettingsModel) {
        let image = Bundle.main.url(forResource: "Jade", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) } ?? NSImage(size: .zero)
        let view = NSHostingView(rootView: SettingsView(model: model, artwork: image))
        super.init(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                   styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = "Key Cosplay · Typing Settings"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = view
        center()
    }
}
