import CoreGraphics
import Foundation

// MARK: - Colour utilities (ported line-by-line from painter.js)

enum ColorUtils {
    static let sRGBSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func hexToRgb(_ hex: String) -> (Double, Double, Double) {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        if h.count == 3 {
            h = h.map { "\($0)\($0)" }.joined()
        }
        let n = UInt32(h, radix: 16) ?? 0
        return (
            Double((n >> 16) & 255),
            Double((n >> 8) & 255),
            Double(n & 255)
        )
    }

    static func rgbToHex(_ r: Double, _ g: Double, _ b: Double) -> String {
        func comp(_ v: Double) -> String {
            let clamped = max(0, min(255, Int(v.rounded())))
            return String(format: "%02x", clamped)
        }
        return "#" + comp(r) + comp(g) + comp(b)
    }

    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let A = hexToRgb(a)
        let B = hexToRgb(b)
        return rgbToHex(
            A.0 + (B.0 - A.0) * t,
            A.1 + (B.1 - A.1) * t,
            A.2 + (B.2 - A.2) * t
        )
    }

    static func darken(_ c: String, _ t: Double) -> String {
        mix(c, "#000000", t)
    }

    static func lighten(_ c: String, _ t: Double) -> String {
        mix(c, "#ffffff", t)
    }

    static func luminance(_ hex: String) -> Double {
        let (r8, g8, b8) = hexToRgb(hex)
        func linear(_ v8: Double) -> Double {
            let v = v8 / 255.0
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r8) + 0.7152 * linear(g8) + 0.0722 * linear(b8)
    }

    static func cgColor(_ hex: String, alpha: Double = 1.0) -> CGColor {
        let (r, g, b) = hexToRgb(hex)
        return CGColor(
            colorSpace: sRGBSpace,
            components: [CGFloat(r / 255.0), CGFloat(g / 255.0), CGFloat(b / 255.0), CGFloat(alpha)]
        )!
    }
}

// MARK: - Coat & Theme models

enum EyeColors: Codable, Equatable {
    case single(String)
    case odd(String, String)

    var pair: (String, String) {
        switch self {
        case .single(let c): return (c, c)
        case .odd(let l, let r): return (l, r)
        }
    }

    var left: String { pair.0 }
    var right: String { pair.1 }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self = .single(str)
        } else {
            let arr = try container.decode([String].self)
            guard arr.count >= 2 else {
                self = .single(arr.first ?? "#a6d36d")
                return
            }
            self = .odd(arr[0], arr[1])
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .single(let c):
            try container.encode(c)
        case .odd(let l, let r):
            try container.encode([l, r])
        }
    }
}

struct Coat: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var base: String
    var ink: String?
    var belly: String?
    var blaze: Bool?
    var socks: String?
    var stripes: String?
    var patches: [String]?
    var points: String?
    var eyes: EyeColors
    var nose: String
    var innerEar: String
    var whisker: String
}

struct ResolvedCoat: Equatable {
    let id: String
    let name: String
    let base: String
    let ink: String
    let belly: String?
    let blaze: Bool
    let socks: String
    let stripes: String?
    let patches: (String, String)?
    let points: String?
    let eyesLR: (String, String)
    let nose: String
    let innerEar: String
    let whisker: String

    static func == (lhs: ResolvedCoat, rhs: ResolvedCoat) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.base == rhs.base &&
        lhs.ink == rhs.ink &&
        lhs.belly == rhs.belly &&
        lhs.blaze == rhs.blaze &&
        lhs.socks == rhs.socks &&
        lhs.stripes == rhs.stripes &&
        lhs.patches?.0 == rhs.patches?.0 &&
        lhs.patches?.1 == rhs.patches?.1 &&
        lhs.points == rhs.points &&
        lhs.eyesLR.0 == rhs.eyesLR.0 &&
        lhs.eyesLR.1 == rhs.eyesLR.1 &&
        lhs.nose == rhs.nose &&
        lhs.innerEar == rhs.innerEar &&
        lhs.whisker == rhs.whisker
    }
}

struct DeskTheme: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var caseColor: String
    var caseSide: String
    var key: String
    var keyLip: String
    var keyMod: String
    var keyAccent: String
    var keyLit: String
    var mouse: String
    var mouseSide: String
    var mouseLit: String
    var mat: String
    var matStitch: String
    var bubble: String
    var bubbleInk: String

    enum CodingKeys: String, CodingKey {
        case id, name
        case caseColor = "case"
        case caseSide, key, keyLip, keyMod, keyAccent, keyLit
        case mouse, mouseSide, mouseLit, mat, matStitch, bubble, bubbleInk
    }
}

private struct CoatsFileDTO: Decodable {
    let ink: String
    let coats: [Coat]
}

private struct ThemesFileDTO: Decodable {
    let themes: [DeskTheme]
}

enum Coats {
    private static let file: CoatsFileDTO = EngineResources.loadJSON(CoatsFileDTO.self, named: "coats")

    static let defaultInk: String = file.ink
    static let builtIn: [Coat] = file.coats
    static let byId: [String: Coat] = Dictionary(uniqueKeysWithValues: builtIn.map { ($0.id, $0) })

    static var defaultCoat: Coat {
        byId["tuxedo"] ?? builtIn[0]
    }

    static func resolve(_ c: Coat) -> ResolvedCoat {
        let patchesPair: (String, String)?
        if let p = c.patches, p.count >= 2 {
            patchesPair = (p[0], p[1])
        } else {
            patchesPair = nil
        }
        return ResolvedCoat(
            id: c.id,
            name: c.name,
            base: c.base,
            ink: c.ink ?? defaultInk,
            belly: c.belly,
            blaze: c.blaze ?? false,
            socks: c.socks ?? c.points ?? c.belly ?? c.base,
            stripes: c.stripes,
            patches: patchesPair,
            points: c.points,
            eyesLR: c.eyes.pair,
            nose: c.nose,
            innerEar: c.innerEar,
            whisker: c.whisker
        )
    }

    /// Line colour for features drawn directly on fur (closed eyes etc): light on very dark coats.
    static func faceInk(_ coat: ResolvedCoat) -> String {
        ColorUtils.luminance(coat.base) < 0.05 ? "#efe6da" : coat.ink
    }
}

enum Themes {
    private static let file: ThemesFileDTO = EngineResources.loadJSON(ThemesFileDTO.self, named: "themes")

    static let builtIn: [DeskTheme] = file.themes
    static let byId: [String: DeskTheme] = Dictionary(uniqueKeysWithValues: builtIn.map { ($0.id, $0) })

    static var defaultTheme: DeskTheme {
        byId["oat"] ?? builtIn[0]
    }
}
