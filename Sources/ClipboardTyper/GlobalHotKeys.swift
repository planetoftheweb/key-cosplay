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
    private static let signature: OSType = 0x43547970 // CTyp
    private let handler: (TyperAction) -> Void
    private var eventHandler: EventHandlerRef?
    private var registrations: [UInt32: (ref: EventHotKeyRef, action: TyperAction)] = [:]
    private var held: Set<UInt32> = []
    private(set) var nextArrowAvailable = false
    private(set) var rewindAvailable = false

    init(handler: @escaping (TyperAction) -> Void) throws {
        self.handler = handler
        let target = GetApplicationEventTarget()
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            return Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue().receive(event)
        }, types.count, types, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard status == noErr else { throw RegistrationError(status: status, action: nil) }

        // All bindings use the same modifiers. Their physical key codes give
        // N and Right Arrow independent press and release IDs for Next.
        func register(_ action: TyperAction, code: UInt32) -> OSStatus {
            var registration: EventHotKeyRef?
            let status = RegisterEventHotKey(
                code, UInt32(controlKey | optionKey | cmdKey),
                EventHotKeyID(signature: Self.signature, id: code),
                target, OptionBits(kEventHotKeyExclusive), &registration
            )
            guard status == noErr else { return status }
            guard let registration else { return OSStatus(paramErr) }
            registrations[code] = (registration, action)
            return noErr
        }

        for action in [TyperAction.start, .pause, .next, .cancel] {
            let status = register(action, code: action.keyCode)
            guard status == noErr else { throw RegistrationError(status: status, action: action) }
        }
        nextArrowAvailable = register(.next, code: UInt32(kVK_RightArrow)) == noErr
        rewindAvailable = register(.rewind, code: TyperAction.rewind.keyCode) == noErr
    }

    deinit {
        for binding in registrations.values { UnregisterEventHotKey(binding.ref) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func receive(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, id.signature == Self.signature,
              let binding = registrations[id.id] else { return OSStatus(eventNotHandledErr) }

        // Holding Next must never advance past a second sentence.
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            held.remove(id.id)
        } else if held.insert(id.id).inserted {
            handler(binding.action)
        }
        return noErr
    }

    private struct RegistrationError: LocalizedError {
        let status: OSStatus
        let action: TyperAction?

        var errorDescription: String? {
            guard let action else { return "Couldn't install shortcut handler (\(status))." }
            if status == OSStatus(eventHotKeyExistsErr) {
                return "\(action.shortcut) is in use. Free the shortcut and relaunch Key Cosplay."
            }
            return "Couldn't register \(action.shortcut) (\(status))."
        }
    }
}
