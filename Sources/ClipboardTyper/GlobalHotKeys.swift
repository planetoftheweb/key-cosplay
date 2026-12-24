import Carbon.HIToolbox
import Foundation

enum TyperAction: UInt32, CaseIterable {
    case start = 1, pause, next, cancel

    private var key: (String, Int) {
        switch self {
        case .start:  return ("V", kVK_ANSI_V)
        case .pause:  return ("P", kVK_ANSI_P)
        case .next:   return ("N", kVK_ANSI_N)
        case .cancel: return ("X", kVK_ANSI_X)
        }
    }

    var shortcut: String { "⌃⌥⌘" + key.0 }
    fileprivate var keyCode: UInt32 { UInt32(key.1) }
}

/// Owned by the app delegate on the main thread. Carbon delivers just these
/// four shortcuts, so the app never needs to monitor the user's other keys.
final class GlobalHotKeys {
    private static let signature: OSType = 0x43547970 // CTyp
    private let handler: (TyperAction) -> Void
    private var eventHandler: EventHandlerRef?
    private var registrations: [EventHotKeyRef] = []
    private var held: Set<TyperAction> = []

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

        for action in TyperAction.allCases {
            var registration: EventHotKeyRef?
            let status = RegisterEventHotKey(
                action.keyCode, UInt32(controlKey | optionKey | cmdKey),
                EventHotKeyID(signature: Self.signature, id: action.rawValue),
                target, OptionBits(kEventHotKeyExclusive), &registration
            )
            guard status == noErr, let registration else {
                throw RegistrationError(status: status, action: action)
            }
            registrations.append(registration)
        }
    }

    deinit {
        for registration in registrations { UnregisterEventHotKey(registration) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func receive(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, id.signature == Self.signature,
              let action = TyperAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }

        // Holding Next must never advance past a second sentence.
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            held.remove(action)
        } else if held.insert(action).inserted {
            handler(action)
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
