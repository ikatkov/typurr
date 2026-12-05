import Foundation

struct Point2D: Codable, Equatable {
    var x: Double
    var y: Double
}

struct SceneSize: Codable, Equatable {
    let w: Double
    let h: Double
}

struct MatGeometry: Codable, Equatable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let r: Double
    let stitchInset: Double
}

struct KeyboardGeometry: Codable, Equatable {
    let topY: Double
    let bottomY: Double
    let topHalfW: Double
    let bottomHalfW: Double
    let pad: Double
    let depth: Double
    let caseR: Double
    let keyGap: Double
    let keyR: Double
    let capLip: Double
    let pressDepth: Double
}

struct MouseGeometry: Codable, Equatable {
    let x: Double
    let y: Double
    let rx: Double
    let ry: Double
    let maxTravel: Double
}

struct CatBodyGeometry: Codable, Equatable {
    let top: Double
    let bottom: Double
    let neckHalfW: Double
    let baseHalfW: Double
}

struct CatHeadGeometry: Codable, Equatable {
    let cx: Double
    let cy: Double
    let pivotY: Double
}

struct CatPupilGeometry: Codable, Equatable {
    let slitRx: Double
    let roundRx: Double
    let ry: Double
    let travel: Double
}

struct CatPawGeometry: Codable, Equatable {
    let rx: Double
    let ry: Double
}

struct CatGeometry: Codable, Equatable {
    let body: CatBodyGeometry
    let head: CatHeadGeometry
    let eyeL: Point2D
    let eyeR: Point2D
    let eyeR_: Double
    let pupil: CatPupilGeometry
    let nose: Point2D
    let shoulderL: Point2D
    let shoulderR: Point2D
    let armW: Double
    let inkW: Double
    let paw: CatPawGeometry
    let tailBase: Point2D
}

struct PawAnchors: Codable, Equatable {
    let L: Point2D
    let R: Point2D
}

struct GeometryData: Codable, Equatable {
    let SCENE: SceneSize
    let CX: Double
    let MAT: MatGeometry
    let KB: KeyboardGeometry
    let MOUSE: MouseGeometry
    let CAT: CatGeometry
    let PAW_REST: PawAnchors
    let PAW_TUCK: PawAnchors
}

struct DrawnKey: Equatable {
    let id: String
    let row: Int
    let cx: Double
    let cy: Double
    let w: Double
    let h: Double
    let x: Double
    let y: Double
}

struct KeyboardPoint: Equatable {
    let x: Double
    let y: Double
    let sx: Double
}

enum Geometry {
    static let data: GeometryData = EngineResources.loadJSON(GeometryData.self, named: "geometry")

    static var scene: SceneSize { data.SCENE }
    static var cx: Double { data.CX }
    static var mat: MatGeometry { data.MAT }
    static var kb: KeyboardGeometry { data.KB }
    static var mouse: MouseGeometry { data.MOUSE }
    static var cat: CatGeometry { data.CAT }
    static var pawRest: PawAnchors { data.PAW_REST }
    static var pawTuck: PawAnchors { data.PAW_TUCK }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    static func kbPoint(u: Double, v: Double) -> KeyboardPoint {
        let y = lerp(kb.topY, kb.bottomY, v)
        let half = lerp(kb.topHalfW, kb.bottomHalfW, v)
        return KeyboardPoint(x: cx - half + 2 * half * u, y: y, sx: half / kb.bottomHalfW)
    }

    static let keys: [DrawnKey] = {
        var result: [DrawnKey] = []
        let rows = Keymap.shared.rows
        let nRows = Double(rows.count)
        let v0 = kb.pad / (kb.bottomY - kb.topY)
        let v1 = 1.0 - v0
        let rowH = (v1 - v0) / nRows

        for (r, row) in rows.enumerated() {
            var u = 0.0
            for entry in row {
                let vc = v0 + rowH * (Double(r) + 0.5)
                let uc = (u + entry.widthUnits / 2.0) / Keymap.unitsWide
                let left = kbPoint(u: 0, v: vc)
                let right = kbPoint(u: 1, v: vc)
                let fieldL = left.x + kb.pad
                let fieldR = right.x - kb.pad
                let unit = (fieldR - fieldL) / Keymap.unitsWide
                let keyCx = fieldL + (fieldR - fieldL) * uc
                let keyCy = left.y
                let kw = entry.widthUnits * unit - kb.keyGap
                let kh = rowH * (kb.bottomY - kb.topY) - kb.keyGap
                result.append(DrawnKey(
                    id: entry.id,
                    row: r,
                    cx: keyCx,
                    cy: keyCy,
                    w: kw,
                    h: kh,
                    x: keyCx - kw / 2.0,
                    y: keyCy - kh / 2.0
                ))
                u += entry.widthUnits
            }
        }
        return result
    }()

    static let keyById: [String: DrawnKey] = {
        Dictionary(uniqueKeysWithValues: keys.map { ($0.id, $0) })
    }()

    /// Key rectangle for the current handedness. When mirrored, the whole scene is
    /// flipped, so we pre-flip keys to keep the keyboard readable (Q on the left).
    static func keyRect(_ k: DrawnKey, mirrored: Bool) -> DrawnKey {
        guard mirrored else { return k }
        let mirroredCx = 2 * cx - k.cx
        return DrawnKey(
            id: k.id,
            row: k.row,
            cx: mirroredCx,
            cy: k.cy,
            w: k.w,
            h: k.h,
            x: mirroredCx - k.w / 2.0,
            y: k.y
        )
    }
}
