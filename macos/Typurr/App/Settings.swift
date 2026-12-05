import AppKit
import Carbon
import Combine
import Foundation

enum CatSizePreset: String, CaseIterable, Codable, Identifiable {
    case mini
    case small
    case medium
    case large

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mini: return "Mini"
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var widthPoints: CGFloat {
        switch self {
        case .mini: return 200
        case .small: return 300
        case .medium: return 440
        case .large: return 620
        }
    }

    var heightPoints: CGFloat {
        (widthPoints * CGFloat(Geometry.scene.h / Geometry.scene.w)).rounded()
    }

    var size: NSSize {
        NSSize(width: widthPoints, height: heightPoints)
    }
}

struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultToggleVisible = HotKeyCombo(keyCode: 0x28, carbonModifiers: UInt32(cmdKey | optionKey)) // ⌘⌥K
    static let defaultToggleLock = HotKeyCombo(keyCode: 0x25, carbonModifiers: UInt32(cmdKey | optionKey))    // ⌘⌥L
    static let defaultTogglePrivacy = HotKeyCombo(keyCode: 0x23, carbonModifiers: UInt32(cmdKey | optionKey)) // ⌘⌥P

    var cocoaModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return flags
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return mods
    }

    var keyEquivalentString: String {
        if let info = Keymap.shared.byMac[UInt16(keyCode)] {
            return info.label.lowercased()
        }
        return ""
    }

    var displayString: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        let keyLabel = Keymap.shared.byMac[UInt16(keyCode)]?.label.uppercased() ?? String(format: "0x%02X", keyCode)
        return parts + keyLabel
    }
}

struct SavedWindowPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// Persistent app settings backed by UserDefaults (no key/typing data is ever persisted).
final class Settings: ObservableObject {
    private let defaults: UserDefaults

    private enum Keys {
        static let coatId = "coatId"
        static let themeId = "themeId"
        static let customCoats = "customCoats"
        static let customThemes = "customThemes"
        static let eyesFollowPointer = "eyesFollowPointer"
        static let showLabels = "showLabels"
        static let leftHanded = "leftHanded"
        static let showMat = "showMat"
        static let greenScreen = "greenScreen"
        static let sizePreset = "sizePreset"
        static let opacity = "opacity"
        static let locked = "locked"
        static let isVisible = "isVisible"
        static let showOnAllSpaces = "showOnAllSpaces"
        static let floatOverFullScreen = "floatOverFullScreen"
        static let hideFromScreenRecordings = "hideFromScreenRecordings"
        static let daydreamAfter = "daydreamAfter"
        static let sleepAfter = "sleepAfter"
        static let reduceMotionOverride = "reduceMotionOverride"
        static let privacyMode = "privacyMode"
        static let hotkeyToggleVisible = "hotkeyToggleVisible"
        static let hotkeyToggleLock = "hotkeyToggleLock"
        static let hotkeyTogglePrivacy = "hotkeyTogglePrivacy"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let windowPositions = "windowPositionsByDisplay"
    }

    // MARK: - Cat
    @Published var coatId: String {
        didSet { defaults.set(coatId, forKey: Keys.coatId) }
    }
    @Published var customCoats: [Coat] {
        didSet { saveCodable(customCoats, forKey: Keys.customCoats) }
    }
    @Published var eyesFollowPointer: Bool {
        didSet { defaults.set(eyesFollowPointer, forKey: Keys.eyesFollowPointer) }
    }
    @Published var showLabels: Bool {
        didSet { defaults.set(showLabels, forKey: Keys.showLabels) }
    }
    @Published var leftHanded: Bool {
        didSet { defaults.set(leftHanded, forKey: Keys.leftHanded) }
    }

    // MARK: - Desk
    @Published var themeId: String {
        didSet { defaults.set(themeId, forKey: Keys.themeId) }
    }
    @Published var customThemes: [DeskTheme] {
        didSet { saveCodable(customThemes, forKey: Keys.customThemes) }
    }
    @Published var showMat: Bool {
        didSet { defaults.set(showMat, forKey: Keys.showMat) }
    }
    @Published var greenScreen: Bool {
        didSet { defaults.set(greenScreen, forKey: Keys.greenScreen) }
    }

    // MARK: - Window
    @Published var sizePreset: CatSizePreset {
        didSet { defaults.set(sizePreset.rawValue, forKey: Keys.sizePreset) }
    }
    @Published var opacity: Double {
        didSet { defaults.set(opacity, forKey: Keys.opacity) }
    }
    @Published var locked: Bool {
        didSet { defaults.set(locked, forKey: Keys.locked) }
    }
    @Published var isVisible: Bool {
        didSet { defaults.set(isVisible, forKey: Keys.isVisible) }
    }
    @Published var showOnAllSpaces: Bool {
        didSet { defaults.set(showOnAllSpaces, forKey: Keys.showOnAllSpaces) }
    }
    @Published var floatOverFullScreen: Bool {
        didSet { defaults.set(floatOverFullScreen, forKey: Keys.floatOverFullScreen) }
    }
    @Published var hideFromScreenRecordings: Bool {
        didSet { defaults.set(hideFromScreenRecordings, forKey: Keys.hideFromScreenRecordings) }
    }

    // MARK: - Behaviour
    @Published var daydreamAfter: Double {
        didSet { defaults.set(daydreamAfter, forKey: Keys.daydreamAfter) }
    }
    @Published var sleepAfter: Double {
        didSet { defaults.set(sleepAfter, forKey: Keys.sleepAfter) }
    }
    @Published var reduceMotionOverride: Bool? {
        didSet {
            if let v = reduceMotionOverride {
                defaults.set(v, forKey: Keys.reduceMotionOverride)
            } else {
                defaults.removeObject(forKey: Keys.reduceMotionOverride)
            }
        }
    }

    // MARK: - Privacy
    @Published var privacyMode: Bool {
        didSet { defaults.set(privacyMode, forKey: Keys.privacyMode) }
    }

    // MARK: - Hotkeys
    @Published var hotkeyToggleVisible: HotKeyCombo {
        didSet { saveCodable(hotkeyToggleVisible, forKey: Keys.hotkeyToggleVisible) }
    }
    @Published var hotkeyToggleLock: HotKeyCombo {
        didSet { saveCodable(hotkeyToggleLock, forKey: Keys.hotkeyToggleLock) }
    }
    @Published var hotkeyTogglePrivacy: HotKeyCombo {
        didSet { saveCodable(hotkeyTogglePrivacy, forKey: Keys.hotkeyTogglePrivacy) }
    }

    // MARK: - Onboarding
    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.coatId = defaults.string(forKey: Keys.coatId) ?? Coats.defaultCoat.id
        self.customCoats = Self.loadCodable([Coat].self, from: defaults, key: Keys.customCoats) ?? []
        self.eyesFollowPointer = defaults.object(forKey: Keys.eyesFollowPointer) as? Bool ?? true
        self.showLabels = defaults.object(forKey: Keys.showLabels) as? Bool ?? true
        self.leftHanded = defaults.object(forKey: Keys.leftHanded) as? Bool ?? false

        self.themeId = defaults.string(forKey: Keys.themeId) ?? Themes.defaultTheme.id
        self.customThemes = Self.loadCodable([DeskTheme].self, from: defaults, key: Keys.customThemes) ?? []
        self.showMat = defaults.object(forKey: Keys.showMat) as? Bool ?? false
        self.greenScreen = defaults.object(forKey: Keys.greenScreen) as? Bool ?? false

        if let rawSize = defaults.string(forKey: Keys.sizePreset), let preset = CatSizePreset(rawValue: rawSize) {
            self.sizePreset = preset
        } else {
            self.sizePreset = .small
        }
        let savedOpacity = defaults.object(forKey: Keys.opacity) as? Double ?? 1.0
        self.opacity = max(0.3, min(1.0, savedOpacity))
        self.locked = defaults.object(forKey: Keys.locked) as? Bool ?? false
        self.isVisible = defaults.object(forKey: Keys.isVisible) as? Bool ?? true
        self.showOnAllSpaces = defaults.object(forKey: Keys.showOnAllSpaces) as? Bool ?? true
        self.floatOverFullScreen = defaults.object(forKey: Keys.floatOverFullScreen) as? Bool ?? true
        self.hideFromScreenRecordings = defaults.object(forKey: Keys.hideFromScreenRecordings) as? Bool ?? false

        self.daydreamAfter = defaults.object(forKey: Keys.daydreamAfter) as? Double ?? Timing.defaults.daydreamAfter
        self.sleepAfter = defaults.object(forKey: Keys.sleepAfter) as? Double ?? Timing.defaults.sleepAfter
        self.reduceMotionOverride = defaults.object(forKey: Keys.reduceMotionOverride) as? Bool

        self.privacyMode = defaults.object(forKey: Keys.privacyMode) as? Bool ?? false

        self.hotkeyToggleVisible = Self.loadCodable(HotKeyCombo.self, from: defaults, key: Keys.hotkeyToggleVisible) ?? .defaultToggleVisible
        self.hotkeyToggleLock = Self.loadCodable(HotKeyCombo.self, from: defaults, key: Keys.hotkeyToggleLock) ?? .defaultToggleLock
        self.hotkeyTogglePrivacy = Self.loadCodable(HotKeyCombo.self, from: defaults, key: Keys.hotkeyTogglePrivacy) ?? .defaultTogglePrivacy

        self.hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
    }

    // MARK: - Derived helpers

    var allCoats: [Coat] {
        Coats.builtIn + customCoats
    }

    var allThemes: [DeskTheme] {
        Themes.builtIn + customThemes
    }

    var activeCoat: Coat {
        allCoats.first(where: { $0.id == coatId }) ?? Coats.defaultCoat
    }

    var activeTheme: DeskTheme {
        allThemes.first(where: { $0.id == themeId }) ?? Themes.defaultTheme
    }

    var renderOptions: RenderOptions {
        RenderOptions(showMat: showMat, greenScreen: greenScreen)
    }

    var effectiveTiming: Timing {
        var t = Timing.defaults
        t.daydreamAfter = daydreamAfter
        t.sleepAfter = sleepAfter
        return t
    }

    var effectiveReduceMotion: Bool {
        reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Window position persistence per display arrangement

    func savedWindowOrigin(for fingerprint: String) -> NSPoint? {
        let map = Self.loadCodable([String: SavedWindowPoint].self, from: defaults, key: Keys.windowPositions) ?? [:]
        guard let pt = map[fingerprint] else { return nil }
        return NSPoint(x: pt.x, y: pt.y)
    }

    func saveWindowOrigin(_ origin: NSPoint, for fingerprint: String) {
        var map = Self.loadCodable([String: SavedWindowPoint].self, from: defaults, key: Keys.windowPositions) ?? [:]
        map[fingerprint] = SavedWindowPoint(x: Double(origin.x), y: Double(origin.y))
        saveCodable(map, forKey: Keys.windowPositions)
    }

    func clearSavedWindowOrigin(for fingerprint: String) {
        var map = Self.loadCodable([String: SavedWindowPoint].self, from: defaults, key: Keys.windowPositions) ?? [:]
        map.removeValue(forKey: fingerprint)
        saveCodable(map, forKey: Keys.windowPositions)
    }

    // MARK: - Codable UserDefaults helpers

    private func saveCodable<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
