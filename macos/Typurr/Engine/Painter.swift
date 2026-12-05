import CoreGraphics
import CoreText
import Foundation

/// CoreGraphics immediate-mode 2D vector API matching demo/src/painter.js 1:1.
final class Painter {
    private static let kBezierCircle: Double = 0.5522847498

    let ctx: CGContext
    private var path = CGMutablePath()
    private var alpha: Double = 1.0
    private var alphaStack: [Double] = []
    private var currentPoint: CGPoint? = nil
    private var startPoint: CGPoint? = nil

    init(context: CGContext) {
        self.ctx = context
    }

    // MARK: - State

    func save() {
        alphaStack.append(alpha)
        ctx.saveGState()
    }

    func restore() {
        if let prev = alphaStack.popLast() {
            alpha = prev
        }
        ctx.restoreGState()
    }

    func translate(_ x: Double, _ y: Double) {
        ctx.translateBy(x: CGFloat(x), y: CGFloat(y))
    }

    func rotate(_ a: Double) {
        ctx.rotate(by: CGFloat(a))
    }

    func scale(_ sx: Double, _ sy: Double? = nil) {
        ctx.scaleBy(x: CGFloat(sx), y: CGFloat(sy ?? sx))
    }

    func rotateAbout(_ a: Double, _ x: Double, _ y: Double) {
        translate(x, y)
        rotate(a)
        translate(-x, -y)
    }

    func scaleAbout(_ sx: Double, _ sy: Double, _ x: Double, _ y: Double) {
        translate(x, y)
        scale(sx, sy)
        translate(-x, -y)
    }

    func setAlpha(_ a: Double) {
        alpha = a
    }

    func multiplyAlpha(_ a: Double) {
        alpha *= a
    }

    // MARK: - Path building

    @discardableResult
    func beginPath() -> Painter {
        path = CGMutablePath()
        currentPoint = nil
        startPoint = nil
        return self
    }

    @discardableResult
    func moveTo(_ x: Double, _ y: Double) -> Painter {
        let pt = CGPoint(x: x, y: y)
        path.move(to: pt)
        currentPoint = pt
        startPoint = pt
        return self
    }

    @discardableResult
    func lineTo(_ x: Double, _ y: Double) -> Painter {
        let pt = CGPoint(x: x, y: y)
        path.addLine(to: pt)
        currentPoint = pt
        return self
    }

    @discardableResult
    func bezierTo(_ c1x: Double, _ c1y: Double, _ c2x: Double, _ c2y: Double, _ x: Double, _ y: Double) -> Painter {
        let pt = CGPoint(x: x, y: y)
        path.addCurve(
            to: pt,
            control1: CGPoint(x: c1x, y: c1y),
            control2: CGPoint(x: c2x, y: c2y)
        )
        currentPoint = pt
        return self
    }

    @discardableResult
    func quadTo(_ cx: Double, _ cy: Double, _ x: Double, _ y: Double) -> Painter {
        let pt = CGPoint(x: x, y: y)
        path.addQuadCurve(to: pt, control: CGPoint(x: cx, y: cy))
        currentPoint = pt
        return self
    }

    @discardableResult
    func closePath() -> Painter {
        path.closeSubpath()
        if let start = startPoint {
            currentPoint = start
        }
        return self
    }

    @discardableResult
    func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Painter {
        let kx = rx * Self.kBezierCircle
        let ky = ry * Self.kBezierCircle
        moveTo(cx + rx, cy)
        bezierTo(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry)
        bezierTo(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy)
        bezierTo(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry)
        bezierTo(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy)
        return closePath()
    }

    @discardableResult
    func circle(_ cx: Double, _ cy: Double, _ r: Double) -> Painter {
        ellipse(cx, cy, r, r)
    }

    @discardableResult
    func arc(_ cx: Double, _ cy: Double, _ r: Double, _ a0: Double, _ a1: Double, connect: Bool = false) -> Painter {
        let n = max(1, Int(ceil(abs(a1 - a0) / (Double.pi / 2.0))))
        let da = (a1 - a0) / Double(n)
        let k = (4.0 / 3.0) * tan(da / 4.0)
        var x0 = cx + r * cos(a0)
        var y0 = cy + r * sin(a0)
        if connect && currentPoint != nil {
            lineTo(x0, y0)
        } else {
            moveTo(x0, y0)
        }
        for i in 0..<n {
            let b0 = a0 + Double(i) * da
            let b1 = b0 + da
            let x1 = cx + r * cos(b1)
            let y1 = cy + r * sin(b1)
            bezierTo(
                x0 - k * r * sin(b0), y0 + k * r * cos(b0),
                x1 + k * r * sin(b1), y1 - k * r * cos(b1),
                x1, y1
            )
            x0 = x1
            y0 = y1
        }
        return self
    }

    @discardableResult
    func roundRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ rIn: Double) -> Painter {
        let r = max(0, min(rIn, min(w / 2.0, h / 2.0)))
        if r <= 0 {
            moveTo(x, y)
            lineTo(x + w, y)
            lineTo(x + w, y + h)
            lineTo(x, y + h)
            return closePath()
        }
        let k = r * (1.0 - Self.kBezierCircle)
        moveTo(x + r, y)
        lineTo(x + w - r, y)
        bezierTo(x + w - k, y, x + w, y + k, x + w, y + r)
        lineTo(x + w, y + h - r)
        bezierTo(x + w, y + h - k, x + w - k, y + h, x + w - r, y + h)
        lineTo(x + r, y + h)
        bezierTo(x + k, y + h, x, y + h - k, x, y + h - r)
        lineTo(x, y + r)
        bezierTo(x, y + k, x + k, y, x + r, y)
        return closePath()
    }

    @discardableResult
    func roundPoly(_ pts: [(Double, Double)], _ r: Double) -> Painter {
        let n = pts.count
        guard n >= 3 else { return self }
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % n]
            let d1 = hypot(p0.0 - p1.0, p0.1 - p1.1)
            let d2 = hypot(p2.0 - p1.0, p2.1 - p1.1)
            let rr = min(r, min(d1 / 2.0, d2 / 2.0))
            let ax = p1.0 + ((p0.0 - p1.0) / d1) * rr
            let ay = p1.1 + ((p0.1 - p1.1) / d1) * rr
            let bx = p1.0 + ((p2.0 - p1.0) / d2) * rr
            let by = p1.1 + ((p2.1 - p1.1) / d2) * rr
            if i == 0 {
                moveTo(ax, ay)
            } else {
                lineTo(ax, ay)
            }
            quadTo(p1.0, p1.1, bx, by)
        }
        return closePath()
    }

    // MARK: - Paint

    @discardableResult
    func fill(_ color: String, alpha a: Double = 1.0, evenOdd: Bool = false) -> Painter {
        guard !path.isEmpty else { return self }
        ctx.addPath(path)
        ctx.setFillColor(ColorUtils.cgColor(color, alpha: a * alpha))
        ctx.fillPath(using: evenOdd ? .evenOdd : .winding)
        return self
    }

    @discardableResult
    func stroke(
        _ color: String,
        _ width: Double,
        cap: CGLineCap = .round,
        join: CGLineJoin = .round,
        alpha a: Double = 1.0,
        dash: [Double]? = nil
    ) -> Painter {
        guard !path.isEmpty else { return self }
        ctx.addPath(path)
        ctx.setStrokeColor(ColorUtils.cgColor(color, alpha: a * alpha))
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(cap)
        ctx.setLineJoin(join)
        if let dash, !dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) })
        } else {
            ctx.setLineDash(phase: 0, lengths: [])
        }
        ctx.strokePath()
        if dash != nil {
            ctx.setLineDash(phase: 0, lengths: [])
        }
        return self
    }

    @discardableResult
    func clip() -> Painter {
        guard !path.isEmpty else { return self }
        ctx.addPath(path)
        ctx.clip()
        return self
    }

    @discardableResult
    func fillRadial(_ cx: Double, _ cy: Double, _ r: Double, stops: [(Double, String, Double)]) -> Painter {
        guard !path.isEmpty else { return self }
        var colors: [CGColor] = []
        var locations: [CGFloat] = []
        for (offset, col, stopAlpha) in stops {
            colors.append(ColorUtils.cgColor(col, alpha: stopAlpha * alpha))
            locations.append(CGFloat(offset))
        }
        guard let gradient = CGGradient(
            colorsSpace: ColorUtils.sRGBSpace,
            colors: colors as CFArray,
            locations: locations
        ) else { return self }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let center = CGPoint(x: cx, y: cy)
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: CGFloat(r),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
        return self
    }

    enum TextAlign {
        case left, center, right
    }

    func text(
        _ str: String,
        _ x: Double,
        _ y: Double,
        size: Double = 12,
        weight: Double = 700,
        color: String = "#000000",
        align: TextAlign = .center,
        alpha a: Double = 1.0
    ) {
        let font = Self.makeRoundedFont(size: CGFloat(size), weight: weight)
        let cgCol = ColorUtils.cgColor(color, alpha: a * alpha)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: cgCol,
        ]
        let attrStr = CFAttributedStringCreate(nil, str as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)

        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)

        let drawX: Double
        switch align {
        case .left: drawX = x
        case .center: drawX = x - width / 2.0
        case .right: drawX = x - width
        }
        // Centre vertically in y-down coordinates
        let drawY = y + Double(ascent - descent) / 2.0

        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static var fontCache: [String: CTFont] = [:]

    private static func makeRoundedFont(size: CGFloat, weight: Double) -> CTFont {
        let key = "\(Int((size * 10).rounded()))-\(Int(weight))"
        if let cached = fontCache[key] { return cached }

        // Map CSS numeric weight (100..900) to CoreText weight trait (-1..1)
        let ctWeight: CGFloat
        if weight >= 800 {
            ctWeight = 0.56 // heavy
        } else if weight >= 700 {
            ctWeight = 0.40 // bold
        } else if weight >= 600 {
            ctWeight = 0.23 // semibold
        } else {
            ctWeight = 0.0
        }

        let baseFont = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
        let baseDesc = CTFontCopyFontDescriptor(baseFont)
        let traits: [CFString: Any] = [
            kCTFontWeightTrait: ctWeight,
        ]
        let attrs: [CFString: Any] = [
            kCTFontTraitsAttribute: traits,
            "NSCTFontUIUsageAttribute" as CFString: "CTFontRegularUsage",
        ]
        let weightedDesc = CTFontDescriptorCreateCopyWithAttributes(baseDesc, attrs as CFDictionary)
        let finalFont = CTFontCreateWithFontDescriptor(weightedDesc, size, nil)
        fontCache[key] = finalFont
        return finalFont
    }
}
