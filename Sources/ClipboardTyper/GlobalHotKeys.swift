import Carbon.HIToolbox
import Foundation

enum TyperAction: UInt32, CaseIterable {
    case start = 1, pause, next, cancel, rewind

    private var key: (String, Int) {
        switch self {
        case .start:  return ("V", kVK_ANSI_V)
        case .pause:  return ("P", kVK_ANSI_P)
        case .next:   return ("N", kVK_ANSI_N)
        case .cancel: return ("X", kVK_ANSI_X)
        case .rewind: return ("←", kVK_LeftArrow)
        }
    }

    var shortcut: String { "⌃⌥⌘" + key.0 }
    static var nextArrowShortcut: String { "⌃⌥⌘→" }
    fileprivate var keyCode: UInt32 { UInt32(key.1) }
}

/// Carbon delivers only the registered shortcuts, so the app never needs to
/// monitor the user's other keys.
final class GlobalHotKeys {
    let bindings = ShortcutBindings()
    private let handler: (TyperAction) -> Void
    private var eventHandler: EventHandlerRef?
    private var registrations: [EventHotKeyRef] = []

    init(handler: @escaping (TyperAction) -> Void) throws {
        self.handler = handler
        let target = GetApplicationEventTarget()
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            return keys.bindings.receive(event, handler: keys.handler)
        }, types.count, types, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard status == noErr else { throw RegistrationError(status: status) }

        bindings.register { code, id in
            var registration: EventHotKeyRef?
            let result = RegisterEventHotKey(code, UInt32(controlKey | optionKey | cmdKey), id,
                                             target, OptionBits(kEventHotKeyExclusive), &registration)
            guard result == noErr else { return result }
            guard let registration else { return OSStatus(paramErr) }
            registrations.append(registration)
            return noErr
        }
    }

    deinit {
        for ref in registrations { UnregisterEventHotKey(ref) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private struct RegistrationError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "Couldn't install shortcut handler (\(status)). Use the menu." }
    }
}

/// Keep registration separate from delivery. A conflict on another command
/// must never tear down a successfully registered Type shortcut.
final class ShortcutBindings {
    private static let signature: OSType = 0x43547970 // CTyp
    private var actions: [UInt32: TyperAction] = [:]
    private var failures: [UInt32: OSStatus] = [:]
    private var held: Set<UInt32> = []
    private(set) var startPresses = 0

    func register(_ attempt: (UInt32, EventHotKeyID) -> OSStatus) {
        func bind(_ action: TyperAction, _ code: UInt32) {
            let status = attempt(code, EventHotKeyID(signature: Self.signature, id: code))
            if status == noErr { actions[code] = action }
            else { failures[code] = status }
        }
        for action in TyperAction.allCases { bind(action, action.keyCode) }
        bind(.next, UInt32(kVK_RightArrow))
    }

    var nextArrowAvailable: Bool { actions[UInt32(kVK_RightArrow)] == .next }

    func available(_ action: TyperAction) -> Bool { actions.values.contains(action) }

    func failure(_ action: TyperAction) -> String? {
        guard let status = failures[action.keyCode] else { return nil }
        return status == OSStatus(eventHotKeyExistsErr) ? "\(action.shortcut) in use"
            : "\(action.shortcut) unavailable (\(status))"
    }

    var startStatus: String {
        if let failure = failure(.start) { return failure + " · Use Type Clipboard" }
        let key = TyperAction.start
        if held.contains(key.keyCode) { return "\(key.shortcut) held · \(startPresses) received · Release V" }
        return "\(key.shortcut) registered · \(startPresses) received"
    }

    func receive(_ event: EventRef, handler: (TyperAction) -> Void) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, GetEventClass(event) == OSType(kEventClassKeyboard),
              id.signature == Self.signature,
              let action = actions[id.id] else { return OSStatus(eventNotHandledErr) }

        // A missing release must never turn a held key into another Start.
        switch GetEventKind(event) {
        case UInt32(kEventHotKeyReleased):
            held.remove(id.id)
        case UInt32(kEventHotKeyPressed):
            if held.insert(id.id).inserted {
                if action == .start { startPresses += 1 }
                handler(action)
            }
        default: return OSStatus(eventNotHandledErr)
        }
        return noErr
    }
}
