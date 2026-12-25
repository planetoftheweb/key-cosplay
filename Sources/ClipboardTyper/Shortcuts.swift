import AppKit
import Carbon.HIToolbox

enum TyperAction: UInt32, CaseIterable {
    case start = 1, pause, next, cancel, rewind

    // Share the pause path, including its Presenter and rewind guards.
    func routed(runActive: Bool) -> Self {
        self == .start && runActive ? .pause : self
    }
}

enum ShortcutSlot: String, CaseIterable {
    case start, pause, next, rewind, cancel

    private var definition: (action: TyperAction, title: String, code: Int) {
        switch self {
        case .start: return (.start, "Type Clipboard", kVK_ANSI_T)
        case .pause: return (.pause, "Pause / Resume", kVK_ANSI_P)
        case .next: return (.next, "Next / Replay", kVK_RightArrow)
        case .rewind: return (.rewind, "Rewind Take", kVK_LeftArrow)
        case .cancel: return (.cancel, "Cancel Typing", kVK_ANSI_Period)
        }
    }
    var action: TyperAction { definition.action }
    var title: String { definition.title }
    var standard: Shortcut {
        var flags: NSEvent.ModifierFlags = [.option, .command]
        switch self {
        case .next, .rewind: flags.insert(.shift)
        case .pause: flags.insert(.control)
        case .start, .cancel: break
        }
        return Shortcut(code: UInt32(definition.code), flags: flags)!
    }
}

/// Like Carbon, store physical keys. Names describe US key positions.
struct Shortcut: Hashable {
    let code: UInt32
    let mask: UInt32
    private static let names: [UInt32: String] = [
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",
        12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",
        22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",
        32:"U",33:"[",34:"I",35:"P",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",
        43:",",44:"/",45:"N",46:"M",47:".",49:"Space",50:"`",51:"Delete",
        64:"F17",65:"Num .",67:"Num *",69:"Num +",71:"Clear",75:"Num /",78:"Num -",
        79:"F18",80:"F19",81:"Num =",82:"Num 0",83:"Num 1",84:"Num 2",85:"Num 3",
        86:"Num 4",87:"Num 5",88:"Num 6",89:"Num 7",90:"F20",91:"Num 8",92:"Num 9",
        96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",103:"F11",105:"F13",
        106:"F16",107:"F14",109:"F10",111:"F12",113:"F15",114:"Help",115:"Home",
        116:"PgUp",117:"Del",118:"F4",119:"End",120:"F2",121:"PgDn",122:"F1",
        123:"←",124:"→",125:"↓",126:"↑"
    ]
    private static let modifiers: [(NSEvent.ModifierFlags, UInt32, String)] = [
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]
    var name: String { Self.names[code]! }
    var label: String {
        Self.modifiers.filter { mask & $0.1 != 0 }.map { $0.2 }.joined() + name
    }

    init?(code: UInt32, flags: NSEvent.ModifierFlags) {
        guard let name = Self.names[code] else { return nil }
        let functionKey = name.hasPrefix("F") && name.count > 1
        // AppKit also sets .function for arrows, navigation and F keys.
        if flags.contains(.function) && !functionKey && !(114...126).contains(code) { return nil }
        let mask = Self.modifiers.reduce(UInt32(0)) { $0 | (flags.contains($1.0) ? $1.1 : 0) }
        guard functionKey || mask & UInt32(controlKey | optionKey | cmdKey) != 0 else { return nil }
        if mask == UInt32(cmdKey), ["A","C","V","X","Z","Q","W",","].contains(name) { return nil }
        self.code = code
        self.mask = mask
    }

    fileprivate init?(saved: [UInt32]) {
        guard saved.count == 2 else { return nil }
        var flags = NSEvent.ModifierFlags()
        for (flag, bit, _) in Self.modifiers where saved[1] & bit != 0 { flags.insert(flag) }
        self.init(code: saved[0], flags: flags)
        guard mask == saved[1] else { return nil }
    }

    fileprivate static func legacy(_ pair: [String]) -> Shortcut? {
        let flags: [String: NSEvent.ModifierFlags] = [
            "optionCommand": [.option, .command], "controlCommand": [.control, .command],
            "controlOptionCommand": [.control, .option, .command], "shiftOptionCommand": [.shift, .option, .command]
        ]
        guard pair.count == 2, let modifiers = flags[pair[0]], pair[1].count == 1,
              "ABCDEFGHIJKLMNOPQRSTUVWXYZ".contains(pair[1]),
              let code = names.first(where: { $0.value == pair[1] })?.key else { return nil }
        return Shortcut(code: code, flags: modifiers)
    }
}

struct ShortcutSet: Equatable {
    private var values = Dictionary(uniqueKeysWithValues: ShortcutSlot.allCases.map { ($0, $0.standard) })
    subscript(slot: ShortcutSlot) -> Shortcut {
        get { values[slot]! }
        set { values[slot] = newValue }
    }

    func conflict(_ slot: ShortcutSlot, _ key: Shortcut) -> String? {
        guard let other = ShortcutSlot.allCases.first(where: { $0 != slot && self[$0] == key }) else { return nil }
        return "\(key.label) already controls \(other.title). Choose another shortcut."
    }

    static func load(_ store: UserDefaults) -> Self {
        var result = Self()
        // Read only live slots. An obsolete alternate must never replace the
        // primary Next choice or invalidate the rest of a saved set.
        if let saved = store.object(forKey: "shortcuts") as? [String: Any] {
            var seen = Set<Shortcut>()
            for slot in ShortcutSlot.allCases {
                guard let pair = saved[slot.rawValue] as? [UInt32], let key = Shortcut(saved: pair),
                      seen.insert(key).inserted else { return Self() }
                result[slot] = key
            }
        } else if let pair = store.object(forKey: "typeShortcut") as? [String],
                  let key = Shortcut.legacy(pair), result.conflict(.start, key) == nil {
            result[.start] = key
        }
        return result
    }

    func save(_ store: UserDefaults) {
        let pairs = ShortcutSlot.allCases.map { ($0.rawValue, [self[$0].code, self[$0].mask]) }
        store.set(Dictionary(uniqueKeysWithValues: pairs), forKey: "shortcuts")
    }
}
