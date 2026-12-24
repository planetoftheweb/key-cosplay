import AppKit
import SwiftUI

/// The panel and status menu share one set of preferences. Previews pass no store.
final class SettingsModel: ObservableObject {
    @Published var timing: TimingSettings {
        didSet { if let store { timing.save(to: store) } }
    }
    @Published var presenter: Bool {
        didSet { store?.set(presenter, forKey: "presenter") }
    }
    @Published var runActive = false
    @Published var nextKey = TyperAction.next.shortcut
    private let store: UserDefaults?

    init(store: UserDefaults? = nil) {
        self.store = store
        timing = store.map { TimingSettings(store: $0) } ?? .defaults
        presenter = store?.bool(forKey: "presenter") ?? false
    }
}

private extension Color {
    init(_ hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

private struct StageColors {
    let dark: Bool
    let deep = Color(0x102B2E)
    let gold = Color(0xFFD07E)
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

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    let artwork: NSImage
    var type: InterfaceType = .bundled
    @Environment(\.colorScheme) private var scheme
    @State private var preview = "Ready for take two?"
    @State private var playing = false
    private var palette: StageColors { StageColors(dark: scheme == .dark) }

    var body: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 12) {
                HStack {
                    Text("Typing rhythm").font(type.display(19))
                    Spacer()
                    Button { model.timing = .defaults } label: {
                        Label("Reset timing", systemImage: "arrow.counterclockwise")
                            .font(type.body(13, weight: 660)).foregroundColor(palette.jade)
                    }.buttonStyle(.plain).help("Restore 75 WPM, 24% variation and no added pause")
                }
                VStack(spacing: 0) {
                    slider("Typing speed", "speedometer", "Average words per minute", palette.jade,
                           model.timing.wpm, TimingSettings.speeds, "WPM") { value in
                        TimingSettings(wpm: value, variationPercent: model.timing.variationPercent, wordPauseMS: model.timing.wordPauseMS)
                    }
                    rule
                    slider("Timing variation", "waveform.path", "Random delay between groups", palette.amber,
                           model.timing.variationPercent, TimingSettings.variations, "%") { value in
                        TimingSettings(wpm: model.timing.wpm, variationPercent: value, wordPauseMS: model.timing.wordPauseMS)
                    }
                    rule
                    slider("Word pause", "space", "Extra time after each word", palette.ocean,
                           model.timing.wordPauseMS, TimingSettings.wordPauses, "ms") { value in
                        TimingSettings(wpm: model.timing.wpm, variationPercent: model.timing.variationPercent, wordPauseMS: value)
                    }
                }.padding(.horizontal, 16).background(card)
                HStack(spacing: 9) {
                    Button {
                        playing.toggle()
                    } label: {
                        Label(playing ? "Stop" : "Try it", systemImage: playing ? "stop.fill" : "play.fill")
                            .font(type.body(13, weight: 710))
                            .frame(width: 92, height: 40)
                            .foregroundColor(palette.deep)
                            .background(RoundedRectangle(cornerRadius: 10).fill(palette.gold))
                    }.buttonStyle(.plain).help("Play a built-in sample here without using your clipboard")
                    HStack(spacing: 3) {
                        Text(preview).font(type.mono(15))
                        Rectangle().fill(palette.gold).frame(width: 2, height: 17)
                    }.foregroundColor(.white).padding(.leading, 6)
                    Spacer()
                }.padding(10).background(RoundedRectangle(cornerRadius: 16).fill(Color(0x18393B)))
                .task(id: playing) {
                    let sample = "Ready for take two?"
                    guard playing else { preview = sample; return }
                    preview = ""
                    let steps = TypingPlan(sample).steps
                    for (i, step) in steps.enumerated() {
                        guard !Task.isCancelled else { return }
                        preview += step.text
                        let next = i + 1 < steps.count ? steps[i + 1].text : nil
                        let delay = model.timing.delay(after: step.text, next: next)
                        do { try await Task.sleep(nanoseconds: UInt64(1e9 * delay)) } catch { return }
                    }
                    playing = false
                }
                Button {
                    if !model.runActive { model.presenter.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person.wave.2.fill").font(.system(size: 20))
                            .foregroundColor(palette.jade).frame(width: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Presenter mode").font(type.body(15, weight: 680))
                            Text(model.runActive ? "Change between runs" : "Wait for " + model.nextKey + " after each sentence")
                                .font(type.body(13)).foregroundColor(palette.muted)
                        }
                        Spacer()
                        Capsule().fill(model.presenter ? palette.jade : palette.track)
                            .frame(width: 37, height: 22)
                            .overlay(Circle().fill(palette.dark ? palette.deep : Color.white).frame(width: 18, height: 18)
                                .offset(x: model.presenter ? 7.5 : -7.5))
                    }.padding(14).background(card).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(model.runActive)
                    .accessibilityValue(model.presenter ? "On" : "Off")
            }.padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 464)
        .foregroundColor(palette.ink)
        .background(palette.base)
        .fixedSize(horizontal: true, vertical: true)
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
                    .frame(width: 128, height: 128)
                    .shadow(color: .black.opacity(0.32), radius: 5, y: 3)
                    .padding(.trailing, 24).accessibilityHidden(true)
            }
        }.frame(height: 124).clipped()
    }

    private var rule: some View { Rectangle().fill(palette.line).frame(height: 1) }
    private var card: some View {
        RoundedRectangle(cornerRadius: 16,style: .continuous).fill(palette.panel)
            .overlay(RoundedRectangle(cornerRadius: 16,style: .continuous).stroke(palette.line,lineWidth: 1))
    }

    private func slider(_ title: String, _ symbol: String, _ hint: String, _ tint: Color,
                        _ value: Int, _ limits: ClosedRange<Int>, _ unit: String,
                        change: @escaping (Int) -> TimingSettings) -> some View {
        let fraction = CGFloat(value - limits.lowerBound) / CGFloat(limits.upperBound - limits.lowerBound)
        let label = unit == "%" ? "±\(value)%" : "\(value) \(unit)"
        let step = unit == "ms" ? 5 : 1
        func set(_ proposed: Int) { model.timing = change(min(limits.upperBound, max(limits.lowerBound, proposed))) }
        return VStack(spacing: 8) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                    .frame(width: 33, height: 33).foregroundColor(tint)
                    .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.09)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(type.body(15, weight: 680))
                    Text(hint).font(type.body(13)).foregroundColor(palette.muted)
                }
                Spacer()
                Text(label).font(type.mono(15))
                    .foregroundColor(tint)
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
                    let number = CGFloat(limits.lowerBound) + ratio * CGFloat(limits.upperBound - limits.lowerBound)
                    set(Int((number / CGFloat(step)).rounded()) * step)
                })
            }.frame(height: 22)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(label)
        .accessibilityAdjustableAction { dir in set(value + (dir == .increment ? step : -step)) }
        .help("\(hint) · \(limits.lowerBound)–\(limits.upperBound) \(unit)")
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
