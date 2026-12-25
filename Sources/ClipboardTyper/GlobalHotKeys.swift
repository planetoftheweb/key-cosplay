import AppKit
import Carbon.HIToolbox

/// Carbon delivers only the registered shortcuts.
final class GlobalHotKeys {
    let bindings = ShortcutBindings()
    private let handler: (ShortcutSlot) -> Void
    private var eventHandler: EventHandlerRef?
    private var registrations: [UInt32: EventHotKeyRef] = [:]

    init(shortcuts: ShortcutSet, handler: @escaping (ShortcutSlot) -> Void) throws {
        self.handler = handler
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            return keys.bindings.receive(event, handler: keys.handler)
        }, types.count, types, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard status == noErr else { throw RegistrationError(status: status) }
        bindings.register(shortcuts: shortcuts, attempt: register)
    }

    private func register(_ code: UInt32, _ modifiers: UInt32, _ id: EventHotKeyID) -> OSStatus {
        var registration: EventHotKeyRef?
        let result = RegisterEventHotKey(code, modifiers, id, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &registration)
        guard result == noErr else { return result }
        guard let registration else { return OSStatus(paramErr) }
        registrations[id.id] = registration
        return noErr
    }

    func change(_ slot: ShortcutSlot, to shortcut: Shortcut) -> String? {
        bindings.change(slot, to: shortcut, attempt: register) { id in
            guard let ref = registrations[id] else { return false }
            guard UnregisterEventHotKey(ref) == noErr else { return false }
            registrations[id] = nil
            return true
        }
    }

    deinit {
        for ref in registrations.values { UnregisterEventHotKey(ref) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private struct RegistrationError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "Couldn't install shortcut handler (\(status)). Use the menu." }
    }
}

final class ShortcutBindings {
    typealias Register = (UInt32, UInt32, EventHotKeyID) -> OSStatus
    private static let signature: OSType = 0x43547970 // CTyp
    private var slots: [UInt32: ShortcutSlot] = [:]
    private var failures: [ShortcutSlot: OSStatus] = [:]
    private var held: Set<UInt32> = []
    private var nextID: UInt32 = 256
    private(set) var shortcuts = ShortcutSet()
    private(set) var startPresses = 0

    func register(shortcuts: ShortcutSet = ShortcutSet(), attempt: Register) {
        self.shortcuts = shortcuts
        for slot in ShortcutSlot.allCases {
            let key = shortcuts[slot]
            let id = nextID
            nextID += 1
            let status = attempt(key.code, key.mask, EventHotKeyID(signature: Self.signature, id: id))
            if status == noErr { slots[id] = slot }
            else { failures[slot] = status }
        }
    }

    // Acquire first. On conflict the old binding and stored choice stay intact.
    // Never reuse an ID. A queued press for a retired binding must be ignored.
    func change(_ slot: ShortcutSlot, to key: Shortcut, attempt: Register, remove: (UInt32) -> Bool) -> String? {
        if let conflict = shortcuts.conflict(slot, key) { return conflict }
        let old = slots.first { $0.value == slot }?.key
        if key == shortcuts[slot] && old != nil { return nil }
        let id = nextID
        nextID += 1
        let status = attempt(key.code, key.mask, EventHotKeyID(signature: Self.signature, id: id))
        guard status == noErr else { return Self.message(key.label, status) }
        if let old {
            guard remove(old) else {
                _ = remove(id)
                return "Couldn’t release the previous shortcut. Restart Key Cosplay."
            }
            slots[old] = nil
            held.remove(old)
        }
        failures[slot] = nil
        shortcuts[slot] = key
        slots[id] = slot
        if slot == .start { startPresses = 0 }
        return nil
    }

    func available(_ slot: ShortcutSlot) -> Bool { slots.values.contains(slot) }

    func preferred(_ action: TyperAction) -> Shortcut? {
        guard let slot = slots.values.first(where: { $0.action == action }) else { return nil }
        return shortcuts[slot]
    }

    private static func message(_ shortcut: String, _ status: OSStatus) -> String {
        status == OSStatus(eventHotKeyExistsErr) ? "\(shortcut) in use" : "\(shortcut) unavailable (\(status))"
    }

    func failure(_ slot: ShortcutSlot) -> String? {
        guard let status = failures[slot] else { return nil }
        return Self.message(shortcuts[slot].label, status)
    }

    var startStatus: String {
        if let failure = failure(.start) { return failure + " · Use Type Clipboard" }
        let start = shortcuts[.start]
        if held.contains(where: { slots[$0] == .start }) {
            return "\(start.label) held · \(startPresses) received · Release \(start.name)"
        }
        return "\(start.label) registered · \(startPresses) received"
    }

    func receive(_ event: EventRef, handler: (ShortcutSlot) -> Void) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, GetEventClass(event) == OSType(kEventClassKeyboard),
              id.signature == Self.signature,
              let slot = slots[id.id] else { return OSStatus(eventNotHandledErr) }
        switch GetEventKind(event) {
        case UInt32(kEventHotKeyReleased):
            held.remove(id.id)
        case UInt32(kEventHotKeyPressed):
            if held.insert(id.id).inserted {
                if slot == .start { startPresses += 1 }
                handler(slot)
            }
        default: return OSStatus(eventNotHandledErr)
        }
        return noErr
    }
}
