import Carbon
import Foundation

/// Resolves layout-aware display glyphs (AZERTY, QWERTZ, etc.) via UCKeyTranslate,
/// cached per active keyboard input source. Never logs keycodes or glyphs.
final class LayoutLabels {
    private var cache: [UInt16: String?] = [:]
    private var observer: NSObjectProtocol?

    init() {
        let name = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        observer = DistributedNotificationCenter.default().addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cache.removeAll()
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    func invalidateCache() {
        cache.removeAll()
    }

    /// Returns the display label for a macOS virtual keycode, using the active layout for
    /// single-character printable keys and keeping the fallback for symbols/modifiers.
    func label(for keyCode: UInt16, fallback: String) -> String {
        guard Keymap.isPrintableLayoutLabel(fallback) else {
            return fallback
        }
        if let cached = cache[keyCode] {
            return cached ?? fallback
        }
        let translated = translate(keyCode: keyCode)
        cache[keyCode] = translated
        return translated ?? fallback
    }

    private func translate(keyCode: UInt16) -> String? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)

        let status: OSStatus = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                base,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                chars.count,
                &length,
                &chars
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length).uppercased()
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }
}
