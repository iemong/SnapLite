import Carbon
import Foundation

final class HotKeyManager {
    enum Action: UInt32, CaseIterable {
        case captureRegion = 1
        case captureWindow = 2
        case captureOCR = 3
        case startRecording = 4

        var keyCode: Int {
            switch self {
            case .captureRegion:
                return kVK_ANSI_4
            case .captureWindow:
                return kVK_ANSI_5
            case .captureOCR:
                return kVK_ANSI_6
            case .startRecording:
                return kVK_ANSI_7
            }
        }
    }

    private static let signature: OSType = 0x534E4150 // "SNAP"

    private var hotKeys: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var handler: ((Action) -> Void)?

    deinit {
        unregisterAll()
    }

    func register(handler: @escaping (Action) -> Void) {
        unregisterAll()
        self.handler = handler

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, rawManager in
                guard let event, let rawManager else {
                    return noErr
                }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                let manager = Unmanaged<HotKeyManager>.fromOpaque(rawManager).takeUnretainedValue()
                guard let action = Action(rawValue: hotKeyID.id) else {
                    return noErr
                }
                DispatchQueue.main.async {
                    manager.handler?(action)
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandler
        )

        let modifiers = UInt32(controlKey | shiftKey | cmdKey)
        for action in Action.allCases {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            let status = RegisterEventHotKey(
                UInt32(action.keyCode),
                modifiers,
                id,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeys.append(ref)
            }
        }
    }

    func unregisterAll() {
        for ref in hotKeys {
            UnregisterEventHotKey(ref)
        }
        hotKeys.removeAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
        handler = nil
    }
}
