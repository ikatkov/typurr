import CoreGraphics
import Foundation

/// Listen-only CGEventTap for global keyboard events (requires Input Monitoring only).
/// Never logs keycodes or characters.
final class KeyboardMonitor {
    var onKey: (UInt16, Bool) -> Void = { _, _ in }

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var downModifiers = Set<UInt16>()

    var isRunning: Bool { tap != nil }

    deinit {
        stop()
    }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        guard InputPermission.isGranted else { return false }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                if let refcon {
                    let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(refcon).takeUnretainedValue()
                    monitor.handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: me
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)

        self.tap = createdTap
        self.runLoopSource = source
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        downModifiers.removeAll()
    }

    func clearModifiers() {
        downModifiers.removeAll()
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            onKey(code, true)
        case .keyUp:
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            onKey(code, false)
        case .flagsChanged:
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            if code == 0x39 { // Caps Lock: arrives without separate release -> short tap
                onKey(code, true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    self?.onKey(code, false)
                }
                return
            }
            let isDown = Self.modifierIsDown(code, event.flags)
            if isDown != downModifiers.contains(code) {
                if isDown {
                    downModifiers.insert(code)
                } else {
                    downModifiers.remove(code)
                }
                onKey(code, isDown)
            }
        default:
            break
        }
    }

    /// Device-dependent bits (IOKit NX_DEVICE*KEYMASK) distinguish left from right modifiers.
    static func modifierIsDown(_ code: UInt16, _ flags: CGEventFlags) -> Bool {
        let raw = flags.rawValue
        switch code {
        case 0x3B: return (raw & 0x0000_0001) != 0 // left control
        case 0x38: return (raw & 0x0000_0002) != 0 // left shift
        case 0x3C: return (raw & 0x0000_0004) != 0 // right shift
        case 0x37: return (raw & 0x0000_0008) != 0 // left command
        case 0x36: return (raw & 0x0000_0010) != 0 // right command
        case 0x3A: return (raw & 0x0000_0020) != 0 // left option
        case 0x3D: return (raw & 0x0000_0040) != 0 // right option
        case 0x3E: return (raw & 0x0000_2000) != 0 // right control
        case 0x3F: return flags.contains(.maskSecondaryFn) // Fn / Globe
        default: return false
        }
    }
}

/// Routes macOS keycodes to CatBrain, enforcing Privacy Mode *before* the brain (SPEC §7.4).
final class InputRouter {
    private let keymap: Keymap
    private let labels: LayoutLabels
    private let brain: CatBrain
    private let settings: Settings

    init(keymap: Keymap = .shared, labels: LayoutLabels, brain: CatBrain, settings: Settings) {
        self.keymap = keymap
        self.labels = labels
        self.brain = brain
        self.settings = settings
    }

    func handleKey(code: UInt16, isDown: Bool) {
        guard let info = keymap.byMac[code] else { return }
        if settings.privacyMode {
            // Privacy by construction: only the hand crosses this boundary; key identity never reaches the brain.
            let hand = keymap.hand(of: info.key)
            if isDown {
                brain.handDown(hand)
            } else {
                brain.handUp(hand)
            }
            return
        }
        if isDown {
            let text = settings.showLabels ? labels.label(for: code, fallback: info.label) : ""
            brain.keyDown(info.key, label: text, showLabel: settings.showLabels)
        } else {
            brain.keyUp(info.key)
        }
    }
}
