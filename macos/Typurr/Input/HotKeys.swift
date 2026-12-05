import Carbon
import Foundation

enum HotKeyAction: UInt32, CaseIterable {
    case toggleVisible = 1
    case toggleLock = 2
    case togglePrivacy = 3
}

/// Global Carbon hotkeys (RegisterEventHotKey) that work even when the cat window is click-through.
final class HotKeys {
    private static let signature: OSType = 0x54595052 // 'TYPR'

    var onAction: ((HotKeyAction) -> Void)?

    private var eventHandler: EventHandlerRef?
    private var hotKeyRefs: [HotKeyAction: EventHotKeyRef] = [:]

    init() {
        installHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandler {
            RemoveEventHandler(handler)
        }
    }

    func register(
        toggleVisible: HotKeyCombo,
        toggleLock: HotKeyCombo,
        togglePrivacy: HotKeyCombo
    ) {
        unregisterAll()
        registerOne(.toggleVisible, combo: toggleVisible)
        registerOne(.toggleLock, combo: toggleLock)
        registerOne(.togglePrivacy, combo: togglePrivacy)
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func registerOne(_ action: HotKeyAction, combo: HotKeyCombo) {
        var hotKeyRef: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hkID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let ref = hotKeyRef {
            hotKeyRefs[action] = ref
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hkID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard status == noErr, hkID.signature == HotKeys.signature,
                      let action = HotKeyAction(rawValue: hkID.id) else {
                    return noErr
                }
                let hotKeys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    hotKeys.onAction?(action)
                }
                return noErr
            },
            1,
            &eventType,
            me,
            &eventHandler
        )
    }
}
