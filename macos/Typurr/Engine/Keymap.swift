import Foundation

enum KeyHand: String, Codable, Equatable {
    case left = "L"
    case right = "R"
    case thumb = "thumb"
}

enum KeyCapClass: String, Codable, Equatable {
    case normal
    case mod
    case accent
}

struct KeyRowEntry: Equatable {
    let id: String
    let widthUnits: Double
}

struct KeyInputInfo: Equatable {
    let web: String
    let mac: UInt16?
    let key: String
    let label: String
}

private struct KeyboardFileDTO: Decodable {
    let rows: [[RowElement]]
    let keys: [KeyMetaDTO]
    let input: [InputEntryDTO]

    struct RowElement: Decodable {
        let id: String
        let widthUnits: Double

        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            self.id = try container.decode(String.self)
            self.widthUnits = try container.decode(Double.self)
        }
    }

    struct KeyMetaDTO: Decodable {
        let id: String
        let hand: String
        let cap: String
    }

    struct InputEntryDTO: Decodable {
        let web: String
        let mac: Int?
        let key: String
        let label: String
    }
}

final class Keymap {
    static let shared = Keymap()

    static let unitsWide: Double = 16

    let rows: [[KeyRowEntry]]
    let inputMap: [KeyInputInfo]
    let byWeb: [String: KeyInputInfo]
    let byMac: [UInt16: KeyInputInfo]
    let leftHand: Set<String>
    let thumb: Set<String>
    let accent: Set<String>
    let mod: Set<String>

    init() {
        let dto = EngineResources.loadJSON(KeyboardFileDTO.self, named: "keyboard")
        self.rows = dto.rows.map { row in
            row.map { KeyRowEntry(id: $0.id, widthUnits: $0.widthUnits) }
        }
        self.inputMap = dto.input.map {
            KeyInputInfo(
                web: $0.web,
                mac: $0.mac.map { UInt16($0) },
                key: $0.key,
                label: $0.label
            )
        }

        var webMap: [String: KeyInputInfo] = [:]
        var macMap: [UInt16: KeyInputInfo] = [:]
        for entry in inputMap {
            webMap[entry.web] = entry
            if let mac = entry.mac {
                macMap[mac] = entry
            }
        }
        self.byWeb = webMap
        self.byMac = macMap

        var leftSet: Set<String> = []
        var thumbSet: Set<String> = []
        var accentSet: Set<String> = []
        var modSet: Set<String> = []

        for keyMeta in dto.keys {
            if keyMeta.hand == "L" { leftSet.insert(keyMeta.id) }
            if keyMeta.hand == "thumb" { thumbSet.insert(keyMeta.id) }
            if keyMeta.cap == "accent" { accentSet.insert(keyMeta.id) }
            if keyMeta.cap == "mod" { modSet.insert(keyMeta.id) }
        }

        self.leftHand = leftSet
        self.thumb = thumbSet
        self.accent = accentSet
        self.mod = modSet
    }

    func hand(of keyId: String) -> KeyHand {
        if thumb.contains(keyId) { return .thumb }
        return leftHand.contains(keyId) ? .left : .right
    }

    func isAccent(_ keyId: String) -> Bool {
        accent.contains(keyId)
    }

    func isMod(_ keyId: String) -> Bool {
        mod.contains(keyId)
    }

    /// True if the fallback label represents a single printable ASCII/Unicode character
    /// whose glyph should follow the active keyboard layout (AZERTY, QWERTZ, etc.).
    static func isPrintableLayoutLabel(_ label: String) -> Bool {
        guard label.count == 1, let scalar = label.unicodeScalars.first else { return false }
        // Exclude symbol glyphs like ⌫ ⌦ ⇥ ⇞ ⇪ ⏎ ⇟ ⇧ ↑ ⌃ ⌥ ⌘ ← ↓ →
        if scalar.value < 0x21 || scalar.value > 0x7E {
            // Allow § (IntlBackslash) and ¥ (IntlYen)
            return scalar == "§" || scalar == "¥"
        }
        return true
    }
}
