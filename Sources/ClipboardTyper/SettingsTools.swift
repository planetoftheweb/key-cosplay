import AppKit
import SwiftUI
import Carbon.HIToolbox

enum SettingsTool { case shortcuts, rehearsal }

/// Only the explicitly opened tools take keyboard focus. The original
/// timing panel remains non-activating and usable during a run.
final class SettingsToolPanel: NSPanel {
    private let model: SettingsModel
    private let preview: Rehearsal?
    var isRehearsal: Bool { preview != nil }
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }

    init(kind: SettingsTool, model: SettingsModel) {
        self.model = model
        let view: NSView
        switch kind {
        case .shortcuts:
            preview = nil
            view = NSHostingView(rootView: ShortcutEditor(model: model))
        case .rehearsal:
            model.beginRehearsal()
            let player = Rehearsal()
            preview = player
            view = NSHostingView(rootView: RehearsalView(model: model, preview: player))
        }
        super.init(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = kind == .shortcuts ? "Key Cosplay · Shortcuts" : "Key Cosplay · Try it"
        isReleasedWhenClosed = false
        isRestorable = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        contentView = view
        center()
    }

    // Carbon already owns these shortcuts. Keep the editor and rehearsal
    // routes separate, and never fall through to an external command.
    func handleShortcut(_ slot: ShortcutSlot) {
        guard isKeyWindow else { return }
        if let preview {
            preview.handle(slot.action, draft: model.rehearsalDraft)
        } else {
            model.capture(model.shortcuts[slot])
        }
    }

    override func resignKey() {
        model.record(nil)
        super.resignKey()
    }

    override func close() {
        model.record(nil)
        preview?.reset()
        contentView = nil
        super.close()
        onClose?()
        onClose = nil
    }

    // AppKit can route command combinations as equivalents before sendEvent.
    // Only consume keystrokes in this window, never in another application.
    private func consume(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if model.recording != nil {
            if !event.isARepeat {
                if event.keyCode == UInt16(kVK_Escape) { model.record(nil) }
                else { model.capture(Shortcut(code: UInt32(event.keyCode), flags: event.modifierFlags)) }
            }
            return true
        }
        // This accessory app has no Edit menu. Dispatch only to the local editor.
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        guard let editor = firstResponder as? NSTextView, editor.isEditable else { return false }
        switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "a"): editor.selectAll(nil)
        case (.command, "c"): editor.copy(nil)
        case (.command, "x"): editor.cut(nil)
        case (.command, "v"), ([.command, .option, .shift], "v"): editor.pasteAsPlainText(nil)
        case (.command, "z"): editor.undoManager?.undo()
        case ([.command, .shift], "z"): editor.undoManager?.redo()
        default: return false
        }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        consume(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if !consume(event) { super.sendEvent(event) }
    }
}

private struct ShortcutEditor: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keyboard shortcuts").font(.title2.bold())
            Text("Type Clipboard also pauses and resumes. Click a shortcut and press ⌃, ⌥ or ⌘ with a key, or an F-key. Changes take effect immediately. Labels use US key positions.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(ShortcutSlot.allCases, id: \.self) { slot in
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(slot.title).fontWeight(.medium)
                        if let issue = model.unavailable[slot] {
                            Text(issue).font(.caption).foregroundColor(.red).lineLimit(1)
                        }
                    }
                    Spacer()
                    let editing = model.recording == slot
                    Button { model.record(slot) } label: {
                        Text(editing ? "Press keys…" : model.shortcuts[slot].label)
                            .font(.system(.body, design: .monospaced).bold()).frame(width: 116)
                    }
                    .accessibilityLabel(slot.title + ", " + model.shortcuts[slot].label)
                    .disabled(model.recording != nil && !editing)
                    Button("Restore") { model.restore(slot) }
                        .help("Restore " + slot.standard.label)
                        .disabled(model.recording != nil)
                }.frame(height: 34)
            }
            Divider()
            HStack {
                if let error = model.shortcutError {
                    Text(error).foregroundColor(.red)
                } else if model.recording != nil {
                    Text("Esc cancels. If macOS intercepts a shortcut, try another.")
                } else {
                    Text("Close this window to resume global shortcuts.").foregroundStyle(.secondary)
                }
                Spacer()
                if model.recording != nil {
                    Button("Cancel") { model.record(nil) }
                }
            }.frame(height: 50)
        }.padding(22).frame(width: 520)
    }
}

/// A local display buffer with no target, pasteboard, or keyboard delivery.
final class Rehearsal: ObservableObject {
    // A new token invalidates a sleeping task even when pause and resume
    // happen before SwiftUI has rendered the intervening state.
    enum Phase: Equatable {
        case idle, playing(UUID), paused, waiting, replay, finished
    }

    private var steps: [TypingPlan.Step] = []
    private var takeStart = 0
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var output = ""
    private(set) var position = 0
    var finished: Bool { position == steps.count }
    var active: Bool { phase != .idle && phase != .finished }
    var canRewind: Bool { active && position > takeStart }
    var waiting: Bool { phase == .waiting || phase == .replay }

    init(_ text: String = "") {
        if !text.isEmpty { handle(.start, draft: text) }
    }

    func reset() {
        phase = .idle
        steps = []
        position = 0
        takeStart = 0
        output = ""
    }

    func handle(_ action: TyperAction, draft: String = "") {
        switch action.routed(runActive: active) {
        case .start:
            guard !draft.isEmpty, draft.utf8.count <= FieldState.maximumBytes else { return }
            reset()
            steps = TypingPlan(draft).steps
            phase = .playing(UUID())
        case .pause:
            switch phase {
            case .playing: phase = .paused
            case .paused: phase = .playing(UUID())
            default: break
            }
        case .next:
            guard waiting else { return }
            takeStart = position
            phase = .playing(UUID())
        case .rewind:
            guard canRewind else { return }
            position = takeStart
            output = steps[..<position].map(\.text).joined()
            phase = .replay
        case .cancel:
            if active { phase = .idle }
        }
    }

    func presenterChanged(_ enabled: Bool) {
        // A retake and a manual pause still require an explicit action.
        if !enabled && phase == .waiting { handle(.next) }
    }

    func advance(_ timing: TimingSettings, presenter: Bool = false) -> TimeInterval? {
        guard case .playing = phase, !finished else { return nil }
        if position > 0 && steps[position - 1].pauseAfter { takeStart = position }
        let step = steps[position]
        output += step.text
        position += 1
        if finished { phase = .finished; return nil }
        if presenter && step.pauseAfter { phase = .waiting; return nil }
        return timing.delay(in: steps, before: position)
    }
}

private struct RehearsalView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var preview: Rehearsal
    @FocusState private var editing: Bool
    @Environment(\.colorScheme) private var scheme
    private var light: Bool { scheme == .light }
    private var palette: StageColors { StageColors(dark: !light) }
    private var secondary: AnyShapeStyle {
        light ? AnyShapeStyle(palette.muted) : AnyShapeStyle(.secondary)
    }

    private var tooLong: Bool { model.rehearsalDraft.utf8.count > FieldState.maximumBytes }
    private static let sample = """
    You’re recording a coding demo. You get all the way to the last line, hit Play and spot a typo in your own name. Take two!

    Ready? Take a breath, slow down a little, and try again. A comma buys you a moment; a period gives you time to think.

    let greeting = "Hello, world!"
    print(greeting)
    """

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Try your timing").font(.title2.bold())
                Spacer()
                Button("Reset to default") { model.resetTiming() }
                    .help(model.resetTimingHelp)
            }
            Text("Playback stays here. Your text stays in memory until you quit Key Cosplay.")
                .foregroundStyle(secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Your text").font(.headline)
                Spacer()
                Button("Use sample") {
                    model.rehearsalDraft = Self.sample
                    editing = true
                }.disabled(preview.active)
            }
            TextEditor(text: $model.rehearsalDraft).font(.system(.body, design: .monospaced))
                .focused($editing).disableAutocorrection(true)
                .padding(6).background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .frame(height: 120).accessibilityLabel("Your text")
                .onAppear { editing = true }
                .onChange(of: model.rehearsalDraft) { _ in preview.reset() }
            VStack(spacing: 10) {
                TimingControls(model: model, compact: true)
                HStack(spacing: 8) {
                    Text("Pause after").fixedSize()
                    TextField("No marks", text: Binding(get: { model.timing.punctuationMarks },
                                                       set: { model.setPunctuationMarks($0) }))
                        .font(.system(.body, design: .monospaced))
                        .disableAutocorrection(true)
                        .frame(width: 74)
                        .accessibilityLabel("Punctuation marks")
                        .help("Enter up to 32 different marks. Clear the field to turn off the extra pause.")
                    Button(action: model.restorePunctuationMarks) {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Restore marks")
                    .help("Restore the original punctuation marks (\(TimingSettings.standardMarks)).")
                    .disabled(model.timing.punctuationMarks == TimingSettings.standardMarks)
                    ShortPauseControl(editable: true, model: model)
                }
                Divider()
                HStack {
                    Toggle("Presenter mode", isOn: $model.presenter)
                        .toggleStyle(.switch).font(.headline)
                    Spacer()
                    Text(model.unavailable[.next] == nil
                         ? "Wait for Next (\(model.nextKey)) after each sentence"
                         : "Wait for Next after each sentence")
                        .font(.callout).foregroundStyle(secondary)
                    PresenterDefaultPin(model: model)
                }
                .onChange(of: model.presenter) { preview.presenterChanged($0) }
            }.padding(12)
                .background(light ? AnyShapeStyle(palette.rehearsalControls) : AnyShapeStyle(.quaternary),
                            in: RoundedRectangle(cornerRadius: 10))
            playbackControls
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: preview.output).font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("end")
                    }.padding(12)
                }.frame(height: 138).foregroundColor(light ? palette.ink : .white)
                    .background(light ? palette.rehearsalOutput : Color(red: 0.07, green: 0.21, blue: 0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .onChange(of: preview.position) { _ in scroll.scrollTo("end", anchor: .bottom) }
            }
        }.padding(22).frame(width: 620)
        .foregroundColor(light ? palette.ink : nil)
        .background(light ? palette.rehearsalBase : Color.clear)
        .tint(light ? palette.jade : nil)
        .task(id: preview.phase) { [phase = preview.phase] in
            guard case .playing = phase else { return }
            while !Task.isCancelled && preview.phase == phase {
                guard let delay = preview.advance(model.timing, presenter: model.presenter) else { return }
                do { try await Task.sleep(nanoseconds: UInt64(1e9 * delay)) } catch { return }
            }
        }
    }

    private func perform(_ action: TyperAction) {
        preview.handle(action, draft: model.rehearsalDraft)
    }

    private var playbackControls: some View {
        HStack {
            Text("Preview").font(.headline)
            if tooLong {
                Text("Use up to 1 MB of text.").foregroundColor(.red)
            } else if preview.phase == .waiting {
                Text("Waiting for Next").foregroundStyle(secondary)
            } else if preview.phase == .replay {
                Text("Ready to replay").foregroundStyle(secondary)
            } else if preview.phase == .paused {
                Text("Paused").foregroundStyle(secondary)
            } else if preview.phase == .finished {
                Text("Done").foregroundStyle(secondary)
            }
            Spacer()
            if preview.active {
                Button("Rewind") { perform(.rewind) }.disabled(!preview.canRewind)
                Button("Stop") { perform(.cancel) }
                if preview.waiting {
                    Button(preview.phase == .replay ? "Replay Take" : "Next Sentence") { perform(.next) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(preview.phase == .paused ? "Resume" : "Pause") { perform(.pause) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Button(preview.output.isEmpty ? "Play" : "Replay") { perform(.start) }
                    .buttonStyle(.borderedProminent).disabled(model.rehearsalDraft.isEmpty || tooLong)
            }
        }.frame(height: 26)
    }
}
