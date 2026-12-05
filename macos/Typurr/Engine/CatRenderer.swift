import CoreGraphics
import Foundation

struct RenderOptions: Codable, Equatable {
    var showMat: Bool
    var greenScreen: Bool
    var showKeyboard: Bool
    var showMouse: Bool
    var showTail: Bool

    init(
        showMat: Bool = false,
        greenScreen: Bool = false,
        showKeyboard: Bool = true,
        showMouse: Bool = true,
        showTail: Bool = true
    ) {
        self.showMat = showMat
        self.greenScreen = greenScreen
        self.showKeyboard = showKeyboard
        self.showMouse = showMouse
        self.showTail = showTail
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.showMat = try c.decodeIfPresent(Bool.self, forKey: .showMat) ?? false
        self.greenScreen = try c.decodeIfPresent(Bool.self, forKey: .greenScreen) ?? false
        self.showKeyboard = try c.decodeIfPresent(Bool.self, forKey: .showKeyboard) ?? true
        self.showMouse = try c.decodeIfPresent(Bool.self, forKey: .showMouse) ?? true
        self.showTail = try c.decodeIfPresent(Bool.self, forKey: .showTail) ?? true
    }
}

/// 2D vector renderer matching demo/src/renderer.js.
enum CatRenderer {
    private static let tau = Double.pi * 2.0

    private static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
        max(a, min(b, v))
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    static func render(
        _ p: Painter,
        pose: Pose,
        coat coatIn: Coat,
        theme: DeskTheme,
        options o: RenderOptions = RenderOptions()
    ) {
        let coat = Coats.resolve(coatIn)
        let ink = coat.ink

        p.save()
        if o.greenScreen {
            p.beginPath().roundRect(0, 0, Geometry.scene.w, Geometry.scene.h, 0).fill("#00b140")
        }
        if pose.mirrored {
            p.translate(Geometry.scene.w, 0)
            p.scale(-1, 1)
        }

        if o.showMat { drawMat(p, theme) }
        if o.showTail { drawTail(p, pose, coat) }
        drawBody(p, pose, coat)
        drawHead(p, pose, coat)
        if o.showKeyboard { drawKeyboard(p, pose, theme, ink) }
        if o.showMouse { drawMouse(p, pose, theme, ink) }
        drawArms(p, pose, coat)
        drawOverlays(p, pose, theme, ink)
        p.restore()
    }

    // MARK: - Desk mat

    private static func drawMat(_ p: Painter, _ t: DeskTheme) {
        let m = Geometry.mat
        p.beginPath().ellipse(m.x + m.w / 2.0, m.y + m.h + 6, m.w / 2.0 + 6, 9).fill("#000000", alpha: 0.10)
        p.beginPath().roundRect(m.x, m.y + 3, m.w, m.h, m.r).fill(ColorUtils.darken(t.mat, 0.18))
        p.beginPath().roundRect(m.x, m.y, m.w, m.h, m.r).fill(t.mat)
        let i = m.stitchInset
        p.beginPath().roundRect(m.x + i, m.y + i, m.w - 2 * i, m.h - 2 * i, m.r - i)
            .stroke(t.matStitch, 1.6, alpha: 0.75, dash: [5, 4])
    }

    // MARK: - Body

    private static func bodyTransform(_ p: Painter, _ pose: Pose) {
        let b = Geometry.cat.body
        let cx = Geometry.cx
        p.translate(pose.bodyX, pose.bodyY)
        p.rotateAbout(pose.bodyTilt, cx, b.bottom)
        let s = pose.breath * pose.breathAmp
        p.scaleAbout(1 - s * 0.45, 1 + s, cx, b.bottom)
    }

    private static func bodyPoint(_ pose: Pose, _ x: Double, _ y: Double) -> Point2D {
        let b = Geometry.cat.body
        let cx = Geometry.cx
        let s = pose.breath * pose.breathAmp
        var px = cx + (x - cx) * (1 - s * 0.45)
        var py = b.bottom + (y - b.bottom) * (1 + s)
        let c = cos(pose.bodyTilt)
        let si = sin(pose.bodyTilt)
        let dx = px - cx
        let dy = py - b.bottom
        px = cx + dx * c - dy * si
        py = b.bottom + dx * si + dy * c
        return Point2D(x: px + pose.bodyX, y: py + pose.bodyY)
    }

    @discardableResult
    private static func bodyPath(_ p: Painter) -> Painter {
        let b = Geometry.cat.body
        let cx = Geometry.cx
        let top = b.top, bottom = b.bottom, n = b.neckHalfW, w = b.baseHalfW
        return p.beginPath()
            .moveTo(cx - n, top + 6)
            .bezierTo(cx - n - 34, top + 22, cx - w, top + 74, cx - w - 2, bottom)
            .lineTo(cx + w + 2, bottom)
            .bezierTo(cx + w, top + 74, cx + n + 34, top + 22, cx + n, top + 6)
            .quadTo(cx, top - 10, cx - n, top + 6)
            .closePath()
    }

    private static func drawBody(_ p: Painter, _ pose: Pose, _ coat: ResolvedCoat) {
        let top = Geometry.cat.body.top
        let bottom = Geometry.cat.body.bottom
        let cx = Geometry.cx
        p.save()
        bodyTransform(p, pose)
        bodyPath(p).stroke(coat.ink, Geometry.cat.inkW * 2)
        bodyPath(p).fill(coat.base)
        p.save()
        bodyPath(p).clip()
        if let (a, b) = coat.patches {
            if coat.id == "tortie" {
                blob(p, cx - 70, top + 52, 46, 38, 0.4).fill(a)
                blob(p, cx + 62, top + 96, 40, 34, 1.3).fill(a)
                blob(p, cx - 22, top + 118, 30, 22, 2.1).fill(b)
                blob(p, cx + 18, top + 40, 22, 16, 0.2).fill(b)
            } else {
                blob(p, cx - 74, top + 62, 46, 40, 0.3).fill(a)
                blob(p, cx + 82, top + 104, 46, 44, 1.1).fill(b)
                blob(p, cx + 70, top + 30, 20, 16, 2.0).fill(a)
            }
        }
        if let stripes = coat.stripes {
            for i in 0..<4 {
                let y = top + 34 + Double(i) * 24
                for s in [-1.0, 1.0] {
                    p.beginPath()
                        .moveTo(cx + s * 120, y + 10)
                        .quadTo(cx + s * 96, y - 2, cx + s * (78 - Double(i) * 2), y + 7)
                        .stroke(stripes, 7.5, alpha: 0.9)
                }
            }
        }
        if let belly = coat.belly {
            p.beginPath()
                .moveTo(cx - 36, top)
                .bezierTo(cx - 56, top + 52, cx - 52, top + 112, cx, bottom + 4)
                .bezierTo(cx + 52, top + 112, cx + 56, top + 52, cx + 36, top)
                .closePath()
                .fill(belly)
        }
        if let points = coat.points {
            bodyPath(p).fillRadial(cx, bottom + 40, 150, stops: [
                (0, points, 0.35),
                (1, points, 0),
            ])
        }
        p.restore()
        p.restore()
    }

    @discardableResult
    private static func blob(_ p: Painter, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ seed: Double) -> Painter {
        let n = 7
        var pts: [(Double, Double)] = []
        pts.reserveCapacity(n)
        for i in 0..<n {
            let a = (Double(i) / Double(n)) * tau
            let w = 1.0 + 0.16 * sin(seed * 3.1 + Double(i) * 2.3)
            pts.append((cx + cos(a) * rx * w, cy + sin(a) * ry * w))
        }
        p.beginPath()
        smoothClosed(p, pts)
        return p
    }

    private static func smoothClosed(_ p: Painter, _ pts: [(Double, Double)]) {
        let n = pts.count
        func mid(_ a: (Double, Double), _ b: (Double, Double)) -> (Double, Double) {
            ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0)
        }
        let m0 = mid(pts[n - 1], pts[0])
        p.moveTo(m0.0, m0.1)
        for i in 0..<n {
            let m = mid(pts[i], pts[(i + 1) % n])
            p.quadTo(pts[i].0, pts[i].1, m.0, m.1)
        }
        p.closePath()
    }

    // MARK: - Tail

    private static func tailPoints(_ pose: Pose) -> [(Double, Double)] {
        let base = bodyPoint(pose, Geometry.cat.tailBase.x, Geometry.cat.tailBase.y)
        let n = 12
        let seg = 11.5
        let d = clamp(pose.tail.down, 0, 1)
        let e = pose.tail.energy
        var a = lerp(Double.pi * 0.9, Double.pi * 0.62, d)
        var pts: [(Double, Double)] = [(base.x, base.y)]
        var x = base.x
        var y = base.y
        for i in 0..<n {
            let k = lerp(0.165, 0.12, d) + (i > n - 4 ? lerp(0.1, 0.32, d) : 0)
            let sway = sin(pose.tail.phase - Double(i) * 0.55) * lerp(0.11, 0.035, d) * e * (0.4 + Double(i) / Double(n))
            a += k + sway
            x += cos(a) * seg
            y += sin(a) * seg
            pts.append((x, y))
        }
        return pts
    }

    @discardableResult
    private static func polyPath(_ p: Painter, _ pts: [(Double, Double)], from: Int = 0, to toIn: Int? = nil) -> Painter {
        let to = toIn ?? (pts.count - 1)
        p.beginPath().moveTo(pts[from].0, pts[from].1)
        if from + 1 < to {
            for i in (from + 1)..<to {
                let mx = (pts[i].0 + pts[i + 1].0) / 2.0
                let my = (pts[i].1 + pts[i + 1].1) / 2.0
                p.quadTo(pts[i].0, pts[i].1, mx, my)
            }
        }
        p.lineTo(pts[to].0, pts[to].1)
        return p
    }

    private static func drawTail(_ p: Painter, _ pose: Pose, _ coat: ResolvedCoat) {
        let pts = tailPoints(pose)
        let W = 19.0
        polyPath(p, pts).stroke(coat.ink, W + Geometry.cat.inkW * 2)
        polyPath(p, pts).stroke(coat.base, W)
        let tip: String? = coat.points ?? ((coat.patches != nil && coat.id != "tortie") ? coat.patches?.1 : nil)
        if let tip {
            polyPath(p, pts, from: 4).stroke(tip, W)
        }
        if let points = coat.points {
            polyPath(p, pts, from: 2, to: 5).stroke(ColorUtils.mix(coat.base, points, 0.5), W)
        }
        if let stripes = coat.stripes {
            for i in [3, 5, 7, 9] {
                let (x0, y0) = pts[i]
                let (x1, y1) = pts[i + 1]
                let a = atan2(y1 - y0, x1 - x0) + Double.pi / 2.0
                let r = W / 2.0 - 1
                p.beginPath()
                    .moveTo(x0 - cos(a) * r, y0 - sin(a) * r)
                    .lineTo(x0 + cos(a) * r, y0 + sin(a) * r)
                    .stroke(stripes, 5.5)
            }
        }
        if let belly = coat.belly, coat.id == "tuxedo" {
            polyPath(p, pts, from: pts.count - 2).stroke(belly, W)
        }
    }

    // MARK: - Head

    @discardableResult
    private static func headPath(_ p: Painter) -> Painter {
        p.beginPath()
            .moveTo(0, -70)
            .bezierTo(52, -70, 88, -48, 94, -10)
            .bezierTo(97, 4, 102, 14, 110, 24)
            .bezierTo(103, 28, 101, 32, 103, 38)
            .bezierTo(88, 62, 50, 72, 0, 72)
            .bezierTo(-50, 72, -88, 62, -103, 38)
            .bezierTo(-101, 32, -103, 28, -110, 24)
            .bezierTo(-102, 14, -97, 4, -94, -10)
            .bezierTo(-88, -48, -52, -70, 0, -70)
            .closePath()
    }

    @discardableResult
    private static func earPath(_ p: Painter, _ side: Double) -> Painter {
        let s = side
        return p.beginPath()
            .moveTo(s * 98, -14)
            .bezierTo(s * 104, -58, s * 100, -86, s * 92, -98)
            .quadTo(s * 87, -104, s * 79, -99)
            .bezierTo(s * 64, -90, s * 48, -76, s * 30, -60)
            .closePath()
    }

    @discardableResult
    private static func innerEarPath(_ p: Painter, _ side: Double) -> Painter {
        let s = side
        return p.beginPath()
            .moveTo(s * 86, -34)
            .bezierTo(s * 90, -62, s * 88, -78, s * 85, -87)
            .quadTo(s * 83, -91, s * 79, -88)
            .bezierTo(s * 69, -80, s * 58, -70, s * 46, -58)
            .closePath()
    }

    private static func drawHead(_ p: Painter, _ pose: Pose, _ coat: ResolvedCoat) {
        let H = Geometry.cat.head
        let cx = Geometry.cx
        let pivot = bodyPoint(pose, cx, H.pivotY)
        p.save()
        p.translate(pivot.x - cx + pose.headX, pivot.y - H.pivotY + pose.headY)
        p.rotateAbout(pose.headTilt + pose.bodyTilt * 0.6, cx, H.pivotY)
        p.translate(H.cx, H.cy)

        // ears (behind head)
        for side in [-1.0, 1.0] {
            let rot = side < 0 ? -pose.earL : pose.earR
            p.save()
            p.rotateAbout(rot, side * 62, -52)
            var earCol = coat.points ?? coat.base
            if let patches = coat.patches, coat.id == "calico" {
                earCol = side < 0 ? patches.0 : patches.1
            }
            if let patches = coat.patches, coat.id == "tortie" {
                earCol = side < 0 ? patches.0 : coat.base
            }
            earPath(p, side).stroke(coat.ink, Geometry.cat.inkW * 2)
            earPath(p, side).fill(earCol)
            let innerCol = coat.points != nil ? ColorUtils.mix(coat.innerEar, coat.points!, 0.3) : coat.innerEar
            innerEarPath(p, side).fill(innerCol)
            p.restore()
        }

        headPath(p).stroke(coat.ink, Geometry.cat.inkW * 2)
        headPath(p).fill(coat.base)
        p.save()
        headPath(p).clip()
        drawHeadMarkings(p, coat)
        p.restore()
        drawFace(p, pose, coat)
        p.restore()
    }

    private static func drawHeadMarkings(_ p: Painter, _ coat: ResolvedCoat) {
        if let (a, b) = coat.patches {
            if coat.id == "tortie" {
                blob(p, -52, -30, 52, 44, 0.9).fill(a)
                blob(p, 60, 30, 34, 26, 2.2).fill(a)
                blob(p, 30, -50, 26, 18, 1.4).fill(b)
            } else {
                blob(p, -64, -40, 50, 42, 0.5).fill(a)
                blob(p, 66, -48, 44, 36, 1.7).fill(b)
            }
        }
        if let stripes = coat.stripes {
            for (x, len) in [(-16.0, 18.0), (0.0, 24.0), (16.0, 18.0)] {
                p.beginPath().moveTo(x, -66).lineTo(x * 0.8, -66 + len).stroke(stripes, 5.5)
            }
            for s in [-1.0, 1.0] {
                p.beginPath().moveTo(s * 108, 12).quadTo(s * 96, 10, s * 84, 16).stroke(stripes, 5)
                p.beginPath().moveTo(s * 106, 26).quadTo(s * 96, 26, s * 86, 32).stroke(stripes, 4.5)
                p.beginPath().moveTo(s * 92, -34).quadTo(s * 80, -30, s * 74, -22).stroke(stripes, 4.5)
            }
        }
        if let belly = coat.belly {
            p.beginPath()
                .moveTo(-46, 74)
                .bezierTo(-54, 46, -34, 14, -12, 14)
                .quadTo(0, 6, 12, 14)
                .bezierTo(34, 14, 54, 46, 46, 74)
                .closePath()
                .fill(belly)
            if coat.blaze {
                p.beginPath()
                    .moveTo(-12, 16)
                    .bezierTo(-8, -10, -6, -40, 0, -72)
                    .bezierTo(6, -40, 8, -10, 12, 16)
                    .closePath()
                    .fill(belly)
            }
        }
        if let points = coat.points {
            headPath(p).fillRadial(0, 24, 58, stops: [
                (0, points, 0.97),
                (0.5, points, 0.85),
                (0.78, points, 0.35),
                (1, points, 0),
            ])
        }
    }

    private static func drawFace(_ p: Painter, _ pose: Pose, _ coat: ResolvedCoat) {
        let ink = coat.ink
        let dark = ColorUtils.luminance(coat.base) < 0.05
        let fInk = Coats.faceInk(coat)

        // blush
        if pose.blush > 0.01 {
            for s in [-1.0, 1.0] {
                p.beginPath().ellipse(s * 64, 30, 12.5, 7)
                    .fill(dark ? "#ff9db5" : "#ff8fa3", alpha: pose.blush * (dark ? 0.45 : 1.0))
            }
        }

        // whiskers: drawn in ink, then re-drawn in whisker colour clipped to head
        func drawWhiskers(_ color: String) {
            for s in [-1.0, 1.0] {
                p.beginPath().moveTo(s * 80, 22).quadTo(s * 104, 14, s * 128, 13).stroke(color, 1.7)
                p.beginPath().moveTo(s * 80, 30).quadTo(s * 106, 30, s * 130, 35).stroke(color, 1.7)
            }
        }
        drawWhiskers(ink)
        p.save()
        headPath(p).clip()
        drawWhiskers(coat.whisker)
        p.restore()

        // eyes
        let lidColor = coat.points != nil ? ColorUtils.mix(coat.base, coat.points!, 0.55) : coat.base
        drawEye(p, -38, 4, pose, coat.eyesLR.0, lidColor, ink, fInk)
        drawEye(p, 38, 4, pose, coat.eyesLR.1, lidColor, ink, fInk)

        // nose
        let nx = 0.0, ny = 26.0
        func nosePath() -> Painter {
            p.beginPath()
                .moveTo(nx - 7.5, ny - 3)
                .quadTo(nx, ny - 6.5, nx + 7.5, ny - 3)
                .quadTo(nx + 3, ny + 5, nx, ny + 5)
                .quadTo(nx - 3, ny + 5, nx - 7.5, ny - 3)
                .closePath()
        }
        nosePath().fill(coat.nose)
        nosePath().stroke(ink, 1.5, alpha: 0.7)

        // mouth
        let mInk = coat.belly != nil ? ink : fInk
        if pose.mouth == .o {
            p.beginPath().ellipse(0, 39, 5.5, 6.5).fill("#8c3f4a")
            p.beginPath().ellipse(0, 39, 5.5, 6.5).stroke(ink, 2)
        } else {
            p.beginPath().moveTo(0, ny + 5).lineTo(0, ny + 8).stroke(mInk, 2.2)
            p.beginPath()
                .moveTo(-9.5, ny + 8)
                .quadTo(-4.75, ny + 15, 0, ny + 8)
                .quadTo(4.75, ny + 15, 9.5, ny + 8)
                .stroke(mInk, 2.2)
        }

        // sleep nose bubble
        if pose.noseBubble > 0.02 {
            let r = 2.0 + 10.0 * pose.noseBubble
            let bx = 8.0 + r * 0.7
            let by = ny + 2.0 + r * 0.25
            p.beginPath().circle(bx, by, r).fill("#d6ecff", alpha: 0.55)
            p.beginPath().circle(bx, by, r).stroke("#7fb3e0", 1.3, alpha: 0.9)
            p.beginPath().circle(bx - r * 0.35, by - r * 0.35, r * 0.22).fill("#ffffff", alpha: 0.9)
        }
    }

    private static func drawEye(
        _ p: Painter,
        _ cx: Double,
        _ cy: Double,
        _ pose: Pose,
        _ eyeCol: String,
        _ lidColor: String,
        _ ink: String,
        _ fInk: String
    ) {
        let R = Geometry.cat.eyeR_
        if pose.eyeMode == .happy {
            p.beginPath().moveTo(cx - 13, cy + 5).quadTo(cx, cy - 10, cx + 13, cy + 5).stroke(fInk, 3.6)
            return
        }
        if pose.eyeMode == .sleep || pose.eyeOpen < 0.06 {
            p.beginPath().moveTo(cx - 14, cy).quadTo(cx, cy + 9, cx + 14, cy).stroke(fInk, 3.4)
            return
        }
        let wide = pose.eyeMode == .wide
        let r = wide ? R * 1.08 : R
        p.save()
        p.beginPath().circle(cx, cy, r).fillRadial(cx - 3, cy - 5, r * 1.25, stops: [
            (0, ColorUtils.lighten(eyeCol, 0.35), 1.0),
            (0.6, eyeCol, 1.0),
            (1, ColorUtils.darken(eyeCol, 0.25), 1.0),
        ])
        p.beginPath().circle(cx, cy, r).clip()

        // pupil
        let pr = wide ? 0.0 : pose.pupilRound
        let rx = wide ? 5.5 : lerp(Geometry.cat.pupil.slitRx, Geometry.cat.pupil.roundRx, pr)
        let ry = wide ? 5.5 : lerp(Geometry.cat.pupil.ry, 11.5, pr)
        let tx = Geometry.cat.pupil.travel * clamp(pose.pupilX, -1, 1)
        let ty = Geometry.cat.pupil.travel * 0.75 * clamp(pose.pupilY, -1, 1)
        p.beginPath().ellipse(cx + tx, cy + ty, rx, ry).fill("#17110f")

        // highlights
        p.beginPath().circle(cx - 6 + tx * 0.3, cy - 7 + ty * 0.3, 5).fill("#ffffff")
        p.beginPath().circle(cx + 5.5 + tx * 0.3, cy + 6.5 + ty * 0.3, 2.2).fill("#ffffff", alpha: 0.9)

        // eyelid (blink)
        let shut = 1.0 - clamp(pose.eyeOpen, 0, 1)
        if shut > 0.01 {
            let lidY = cy - r + shut * 2.0 * r
            p.beginPath()
                .moveTo(cx - r - 2, cy - r - 2)
                .lineTo(cx + r + 2, cy - r - 2)
                .lineTo(cx + r + 2, lidY)
                .quadTo(cx, lidY + 5 * shut, cx - r - 2, lidY)
                .closePath()
                .fill(lidColor)
            p.beginPath()
                .moveTo(cx - r - 2, lidY)
                .quadTo(cx, lidY + 5 * shut, cx + r + 2, lidY)
                .stroke(fInk, 2.6)
        }
        p.restore()
        p.beginPath().circle(cx, cy, r).stroke(ink, 2.6)
    }

    // MARK: - Keyboard

    private static func drawKeyboard(_ p: Painter, _ pose: Pose, _ t: DeskTheme, _ ink: String) {
        let kb = Geometry.kb
        let tl = Geometry.kbPoint(u: 0, v: 0)
        let tr = Geometry.kbPoint(u: 1, v: 0)
        let bl = Geometry.kbPoint(u: 0, v: 1)
        let br = Geometry.kbPoint(u: 1, v: 1)
        let top = [(tl.x, tl.y), (tr.x, tr.y), (br.x, br.y), (bl.x, bl.y)]
        let front = top.map { ($0.0, $0.1 + kb.depth) }
        let shadow = front.map { ($0.0, $0.1 + 3.0) }

        p.beginPath().roundPoly(shadow, kb.caseR).fill("#000000", alpha: 0.14)
        p.beginPath().roundPoly(front, kb.caseR).stroke(ink, 2.4 * 2)
        p.beginPath().roundPoly(front, kb.caseR).fill(t.caseSide)
        p.beginPath().roundPoly(top, kb.caseR).stroke(ink, 2.4 * 2)
        p.beginPath().roundPoly(top, kb.caseR).fill(t.caseColor)

        let km = Keymap.shared
        for k0 in Geometry.keys {
            let k = Geometry.keyRect(k0, mirrored: pose.mirrored)
            let lit = pose.keys[k.id] ?? 0
            let sink = kb.pressDepth * min(1.0, lit * 1.4)
            let capH = k.h - kb.capLip
            p.beginPath().roundRect(k.x, k.y + kb.capLip * 0.6, k.w, capH, kb.keyR).fill(t.keyLip)
            var cap = km.isAccent(k.id) ? t.keyAccent : km.isMod(k.id) ? t.keyMod : t.key
            if lit > 0 {
                cap = ColorUtils.mix(cap, t.keyLit, min(1.0, lit))
            }
            p.beginPath().roundRect(k.x, k.y + sink * 0.6, k.w, capH, kb.keyR).fill(cap)
            p.beginPath().roundRect(k.x, k.y + sink * 0.6, k.w, capH, kb.keyR).stroke(ink, 0.8, alpha: 0.28)
            if lit > 0.05 {
                p.beginPath()
                    .roundRect(k.x - 1.5, k.y - 1.5 + sink * 0.6, k.w + 3, capH + 3, kb.keyR + 1.5)
                    .stroke(t.keyLit, 2, alpha: 0.7 * lit)
            }
        }
    }

    // MARK: - Mouse

    private static func drawMouse(_ p: Painter, _ pose: Pose, _ t: DeskTheme, _ ink: String) {
        let m = pose.mouse
        let x = Geometry.mouse.x + m.dx
        let y = Geometry.mouse.y + m.dy
        let rx = Geometry.mouse.rx
        let ry = Geometry.mouse.ry

        p.beginPath().ellipse(x + 1, y + 6, rx + 1, ry - 2).fill("#000000", alpha: 0.14)
        p.beginPath().ellipse(x, y + 3.5, rx, ry).stroke(ink, 4.8)
        p.beginPath().ellipse(x, y + 3.5, rx, ry).fill(t.mouseSide)
        p.beginPath().ellipse(x, y, rx, ry).stroke(ink, 4.8)
        p.beginPath().ellipse(x, y, rx, ry).fill(t.mouse)

        p.save()
        p.beginPath().ellipse(x, y, rx, ry).clip()
        let leftSideX = pose.mirrored ? x : x - rx
        let rightSideX = pose.mirrored ? x - rx : x
        if m.left > 0.01 {
            p.beginPath().roundRect(leftSideX, y - ry, rx, ry * 0.85, 0).fill(t.mouseLit, alpha: m.left)
        }
        if m.right > 0.01 {
            p.beginPath().roundRect(rightSideX, y - ry, rx, ry * 0.85, 0).fill(t.mouseLit, alpha: m.right)
        }
        p.beginPath().moveTo(x - rx, y - ry * 0.15).quadTo(x, y - ry * 0.02, x + rx, y - ry * 0.15).stroke(ink, 1.4, alpha: 0.35)
        p.restore()

        p.beginPath().moveTo(x, y - ry).lineTo(x, y - ry * 0.15).stroke(ink, 1.6, alpha: 0.6)

        // wheel
        let wy = y - ry * 0.62
        let wheelCol = m.middle > 0.01 ? ColorUtils.mix("#5b5350", t.mouseLit, m.middle) : "#5b5350"
        p.beginPath().roundRect(x - 3.4, wy - 6, 6.8, 12, 3.4).fill(wheelCol)
        p.save()
        p.beginPath().roundRect(x - 3.4, wy - 6, 6.8, 12, 3.4).clip()
        let rawMod = (m.wheel * 12.0).truncatingRemainder(dividingBy: 4.0)
        let posMod = (rawMod + 4.0).truncatingRemainder(dividingBy: 4.0)
        for i in -1...2 {
            let ly = wy - 6.0 + posMod + Double(i) * 4.0
            p.beginPath().moveTo(x - 3.4, ly).lineTo(x + 3.4, ly).stroke("#2b2523", 1.1, alpha: 0.8)
        }
        p.restore()
    }

    // MARK: - Arms

    private static func quadEval(_ a: Double, _ b: Double, _ c: Double, _ t: Double) -> Double {
        let u = 1.0 - t
        return u * u * a + 2 * u * t * b + t * t * c
    }

    private static func drawArms(_ p: Painter, _ pose: Pose, _ coat: ResolvedCoat) {
        let cat = Geometry.cat
        for side in [PawSide.L, PawSide.R] {
            let s = side == .L ? -1.0 : 1.0
            let shAnchor = side == .L ? cat.shoulderL : cat.shoulderR
            let sh = bodyPoint(pose, shAnchor.x, shAnchor.y)
            let paw = side == .L ? pose.paws.L : pose.paws.R
            let px = paw.x
            let py = paw.y - paw.lift * 9.0 + paw.press * 1.5
            let cx = sh.x + (px - sh.x) * 0.35 + s * 9.0
            let cy = sh.y + (py - sh.y) * 0.72
            let W = cat.armW
            let armCol = coat.points != nil ? ColorUtils.mix(coat.base, coat.points!, 0.45) : coat.base
            let sc = 1.0 + paw.lift * 0.1 - paw.press * 0.06
            let prx = cat.paw.rx * sc
            let pry = cat.paw.ry * sc

            func armPath() -> Painter {
                p.beginPath().moveTo(sh.x, sh.y - 6).quadTo(cx, cy, px, py)
            }

            // outline pass
            armPath().stroke(coat.ink, W + cat.inkW * 2)
            p.beginPath().ellipse(px, py, prx + cat.inkW, pry + cat.inkW).fill(coat.ink)

            // fill pass
            armPath().stroke(armCol, W)
            if let stripes = coat.stripes {
                for tt in [0.42, 0.62] {
                    let ax = quadEval(sh.x, cx, px, tt)
                    let ay = quadEval(sh.y - 6, cy, py, tt)
                    let dx = quadEval(sh.x, cx, px, tt + 0.01) - ax
                    let dy = quadEval(sh.y - 6, cy, py, tt + 0.01) - ay
                    let a = atan2(dy, dx) + Double.pi / 2.0
                    let r = W / 2.0 - 1
                    p.beginPath()
                        .moveTo(ax - cos(a) * r, ay - sin(a) * r)
                        .lineTo(ax + cos(a) * r, ay + sin(a) * r)
                        .stroke(stripes, 5)
                }
            }
            p.beginPath().ellipse(px, py, prx, pry).fill(coat.socks)

            // toes
            for t in [-5.0, 5.0] {
                p.beginPath()
                    .moveTo(px + t, py + pry - 0.5)
                    .lineTo(px + t * 0.9, py + pry - 5.5)
                    .stroke(coat.ink, 1.6, alpha: 0.5)
            }
        }
    }

    // MARK: - Overlays

    private static func drawOverlays(_ p: Painter, _ pose: Pose, _ t: DeskTheme, _ ink: String) {
        if pose.mirrored {
            p.save()
            p.translate(Geometry.scene.w, 0)
            p.scale(-1, 1)
        }
        func mx(_ x: Double) -> Double {
            pose.mirrored ? Geometry.scene.w - x : x
        }

        for h in pose.hearts {
            drawHeart(p, mx(h.x), h.y, h.s, h.a, ink)
        }
        for z in pose.zs {
            drawZ(p, mx(z.x), z.y, z.s, z.a, z.r, ink)
        }
        if pose.thought > 0.01 {
            drawThought(p, mx(Geometry.cx + 142), 34 + pose.thoughtBob, pose.thought, ink, t)
        }
        for l in pose.labels {
            drawLabel(p, mx(l.x), l.y, l.text, l.s, l.a, t)
        }
        if pose.mirrored {
            p.restore()
        }
    }

    private static func drawLabel(_ p: Painter, _ x: Double, _ y: Double, _ text: String, _ s: Double, _ a: Double, _ t: DeskTheme) {
        guard a > 0.01 else { return }
        p.save()
        p.multiplyAlpha(a)
        p.scaleAbout(s, s, x, y + 12)
        let w = max(19.0, Double(text.count) * 7.2 + 10.0)
        let h = 19.0
        p.beginPath().roundRect(x - w / 2.0, y - h / 2.0, w, h, 6.5).stroke(t.bubbleInk, 3.6)
        p.beginPath().moveTo(x - 4, y + h / 2.0 - 0.5).lineTo(x, y + h / 2.0 + 4.5).lineTo(x + 4, y + h / 2.0 - 0.5).closePath().stroke(t.bubbleInk, 3.6)
        p.beginPath().roundRect(x - w / 2.0, y - h / 2.0, w, h, 6.5).fill(t.bubble)
        p.beginPath().moveTo(x - 4, y + h / 2.0 - 1.0).lineTo(x, y + h / 2.0 + 4.5).lineTo(x + 4, y + h / 2.0 - 1.0).closePath().fill(t.bubble)
        p.text(text, x, y + 0.5, size: text.count > 2 ? 10 : 12, weight: 800, color: t.bubbleInk)
        p.restore()
    }

    private static func drawZ(_ p: Painter, _ x: Double, _ y: Double, _ s: Double, _ a: Double, _ r: Double, _ ink: String) {
        guard a > 0.01 else { return }
        p.save()
        p.multiplyAlpha(a)
        p.rotateAbout(r, x, y)
        let h = s / 2.0
        func zPath() -> Painter {
            p.beginPath().moveTo(x - h, y - h).lineTo(x + h, y - h).lineTo(x - h, y + h).lineTo(x + h, y + h)
        }
        zPath().stroke("#fffdf8", s * 0.22 + 4.5)
        zPath().stroke(ink, s * 0.22)
        p.restore()
    }

    @discardableResult
    private static func heartPath(_ p: Painter, _ x: Double, _ y: Double, _ s: Double) -> Painter {
        p.beginPath()
            .moveTo(x, y + s * 0.42)
            .bezierTo(x - s * 1.05, y - s * 0.2, x - s * 0.5, y - s * 1.0, x, y - s * 0.42)
            .bezierTo(x + s * 0.5, y - s * 1.0, x + s * 1.05, y - s * 0.2, x, y + s * 0.42)
            .closePath()
    }

    private static func drawHeart(_ p: Painter, _ x: Double, _ y: Double, _ s: Double, _ a: Double, _ ink: String) {
        guard a > 0.01 else { return }
        p.save()
        p.multiplyAlpha(a)
        heartPath(p, x, y, s).stroke(ink, 3.2)
        heartPath(p, x, y, s).fill("#ff7d97")
        p.beginPath().circle(x - s * 0.38, y - s * 0.45, s * 0.12).fill("#ffffff", alpha: 0.8)
        p.restore()
    }

    private static func drawThought(_ p: Painter, _ x: Double, _ y: Double, _ a: Double, _ ink: String, _ t: DeskTheme) {
        p.save()
        p.multiplyAlpha(a)
        let puffs: [(Double, Double, Double)] = [
            (0, 0, 22), (-20, 5, 16), (20, 5, 16), (-10, -12, 15), (11, -12, 15),
        ]
        for (dx, dy, r) in puffs {
            p.beginPath().circle(x + dx, y + dy, r).stroke(ink, 4.6)
        }
        p.beginPath().circle(x - 26, y + 36, 5.5).stroke(ink, 4.4)
        p.beginPath().circle(x - 31, y + 52, 3.2).stroke(ink, 4)
        for (dx, dy, r) in puffs {
            p.beginPath().circle(x + dx, y + dy, r).fill(t.bubble)
        }
        p.beginPath().circle(x - 26, y + 36, 5.5).fill(t.bubble)
        p.beginPath().circle(x - 31, y + 52, 3.2).fill(t.bubble)

        // a little fish
        let fx = x - 2.0, fy = y + 1.0
        p.beginPath().moveTo(fx + 9, fy).lineTo(fx + 17, fy - 6).lineTo(fx + 17, fy + 6).closePath().fill("#6fa8dc")
        p.beginPath().ellipse(fx, fy, 11, 7).fill("#6fa8dc")
        p.beginPath().circle(fx - 5, fy - 1.5, 1.6).fill("#17110f")
        p.beginPath().moveTo(fx + 1, fy - 5).quadTo(fx + 3.5, fy, fx + 1, fy + 5).stroke("#3f7fb8", 1.2)
        p.restore()
    }
}
