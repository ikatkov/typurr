import AppKit
import CoreGraphics
import Foundation

/// Generates flat-illustrated procedural sRGB CGImage textures for the unified 3D SceneKit cat and desk mat.
/// Mirrors demo/src/renderer3d.js so every built-in and custom coat renders identically.
enum CatTextureGenerator {
    private static let tau = CGFloat.pi * 2.0
    private static let catTotalH: CGFloat = 2.34

    static func furCrease(_ coat: ResolvedCoat) -> String {
        let dark = ColorUtils.luminance(coat.base) < 0.06
        return dark ? ColorUtils.lighten(coat.base, 0.28) : ColorUtils.darken(coat.base, 0.46)
    }

    static func pawOutlineColor(_ coat: ResolvedCoat) -> String {
        let dark = ColorUtils.luminance(coat.base) < 0.06
        return dark ? ColorUtils.lighten(coat.base, 0.26) : ColorUtils.darken(coat.base, 0.44)
    }

    static func furRim(_ coat: ResolvedCoat) -> String {
        let l = ColorUtils.luminance(coat.base)
        if l < 0.06 { return ColorUtils.lighten(coat.base, 0.22) }
        if l > 0.72 { return ColorUtils.darken(coat.base, 0.20) }
        return ColorUtils.darken(coat.base, 0.18)
    }

    static func nsColor(_ hex: String, alpha: CGFloat = 1.0) -> NSColor {
        let (r, g, b) = ColorUtils.hexToRgb(hex)
        return NSColor(
            srgbRed: CGFloat(r / 255.0),
            green: CGFloat(g / 255.0),
            blue: CGFloat(b / 255.0),
            alpha: alpha
        )
    }

    private static func renderBitmap(width: Int, height: Int, draw: (CGContext, CGFloat, CGFloat) -> Void) -> CGImage? {
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: ColorUtils.sRGBSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx, w, h)
        return ctx.makeImage()
    }

    private static func addBlobPath(to ctx: CGContext, cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, seed: CGFloat) {
        let n = 7
        var pts: [(CGFloat, CGFloat)] = []
        pts.reserveCapacity(n)
        for i in 0..<n {
            let a = (CGFloat(i) / CGFloat(n)) * tau
            let w = 1.0 + 0.16 * sin(seed * 3.1 + CGFloat(i) * 2.3)
            pts.append((cx + cos(a) * rx * w, cy + sin(a) * ry * w))
        }
        func mid(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> (CGFloat, CGFloat) {
            ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0)
        }
        let m0 = mid(pts[n - 1], pts[0])
        ctx.beginPath()
        ctx.move(to: CGPoint(x: m0.0, y: m0.1))
        for i in 0..<n {
            let m = mid(pts[i], pts[(i + 1) % n])
            ctx.addQuadCurve(to: CGPoint(x: m.0, y: m.1), control: CGPoint(x: pts[i].0, y: pts[i].1))
        }
        ctx.closePath()
    }

    /// ONE unified continuous UV texture (1024x1024) for the entire skinned cat mesh
    /// from crown (y = 2.34, canvas y = 0) through chin, neck, chest, to desk (y = 0, canvas y = H).
    static func unifiedCatTexture(for coat: ResolvedCoat) -> CGImage? {
        renderBitmap(width: 1024, height: 1024) { ctx, W, H in
            func yToPy(_ worldY: CGFloat) -> CGFloat {
                H * (1.0 - worldY / catTotalH)
            }

            ctx.setFillColor(ColorUtils.cgColor(coat.base))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

            if let (a, b) = coat.patches {
                if coat.id == "tortie" {
                    ctx.setFillColor(ColorUtils.cgColor(a))
                    addBlobPath(to: ctx, cx: W * 0.41, cy: yToPy(2.04), rx: 92, ry: 74, seed: 0.9); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.60, cy: yToPy(1.66), rx: 72, ry: 54, seed: 2.2); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.37, cy: yToPy(1.06), rx: 118, ry: 96, seed: 0.4); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.63, cy: yToPy(0.64), rx: 108, ry: 92, seed: 1.3); ctx.fillPath()
                    ctx.setFillColor(ColorUtils.cgColor(b))
                    addBlobPath(to: ctx, cx: W * 0.56, cy: yToPy(2.14), rx: 52, ry: 40, seed: 1.4); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.47, cy: yToPy(0.46), rx: 78, ry: 58, seed: 2.1); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.56, cy: yToPy(1.30), rx: 62, ry: 46, seed: 0.2); ctx.fillPath()
                } else {
                    ctx.setFillColor(ColorUtils.cgColor(a))
                    addBlobPath(to: ctx, cx: W * 0.39, cy: yToPy(2.04), rx: 100, ry: 74, seed: 0.5); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.36, cy: yToPy(0.84), rx: 120, ry: 108, seed: 0.3); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.60, cy: yToPy(1.38), rx: 64, ry: 46, seed: 2.0); ctx.fillPath()
                    ctx.setFillColor(ColorUtils.cgColor(b))
                    addBlobPath(to: ctx, cx: W * 0.61, cy: yToPy(2.06), rx: 88, ry: 68, seed: 1.7); ctx.fillPath()
                    addBlobPath(to: ctx, cx: W * 0.64, cy: yToPy(0.48), rx: 116, ry: 114, seed: 1.1); ctx.fillPath()
                }
            }

            if let stripes = coat.stripes {
                ctx.setStrokeColor(ColorUtils.cgColor(stripes, alpha: 0.84))
                ctx.setLineCap(.round)

                ctx.setLineWidth(14)
                for (dx, topY, botY) in [(-0.026, 2.20, 2.05), (0.0, 2.23, 2.03), (0.026, 2.20, 2.05)] as [(CGFloat, CGFloat, CGFloat)] {
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: W * (0.5 + dx), y: yToPy(topY)))
                    ctx.addLine(to: CGPoint(x: W * (0.5 + dx * 0.8), y: yToPy(botY)))
                    ctx.strokePath()
                }

                ctx.setLineWidth(12)
                for s in [-1.0, 1.0] as [CGFloat] {
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: W * (0.5 + s * 0.21), y: yToPy(1.86)))
                    ctx.addQuadCurve(to: CGPoint(x: W * (0.5 + s * 0.12), y: yToPy(1.82)), control: CGPoint(x: W * (0.5 + s * 0.16), y: yToPy(1.87)))
                    ctx.strokePath()

                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: W * (0.5 + s * 0.20), y: yToPy(1.75)))
                    ctx.addQuadCurve(to: CGPoint(x: W * (0.5 + s * 0.12), y: yToPy(1.71)), control: CGPoint(x: W * (0.5 + s * 0.15), y: yToPy(1.76)))
                    ctx.strokePath()
                }

                ctx.setLineWidth(18)
                for i in 0..<5 {
                    let wy = 1.24 - CGFloat(i) * 0.23
                    let py = yToPy(wy)
                    for s in [-1.0, 1.0] as [CGFloat] {
                        ctx.beginPath()
                        ctx.move(to: CGPoint(x: W * (0.5 + s * 0.28), y: py + 12))
                        ctx.addQuadCurve(
                            to: CGPoint(x: W * (0.5 + s * (0.12 - CGFloat(i) * 0.004)), y: py + 8),
                            control: CGPoint(x: W * (0.5 + s * 0.20), y: py - 8)
                        )
                        ctx.strokePath()
                    }
                }
            }

            // Sleek tuxedo/tabby chin -> upper chest bib tapering naturally between the closely-placed front legs
            if let belly = coat.belly {
                ctx.setFillColor(ColorUtils.cgColor(belly))
                let nosePy = yToPy(1.81)
                let chinPy = yToPy(1.56)
                let neckPy = yToPy(1.30)
                let chestPy = yToPy(0.96)
                let midPy = yToPy(0.54)
                let botPy = yToPy(0.10)

                ctx.beginPath()
                ctx.move(to: CGPoint(x: W * 0.5, y: nosePy))
                ctx.addCurve(
                    to: CGPoint(x: W * 0.538, y: chinPy),
                    control1: CGPoint(x: W * 0.534, y: nosePy),
                    control2: CGPoint(x: W * 0.552, y: chinPy - 22)
                )
                ctx.addCurve(
                    to: CGPoint(x: W * 0.516, y: midPy),
                    control1: CGPoint(x: W * 0.526, y: neckPy),
                    control2: CGPoint(x: W * 0.514, y: chestPy)
                )
                ctx.addCurve(
                    to: CGPoint(x: W * 0.521, y: botPy),
                    control1: CGPoint(x: W * 0.518, y: midPy + 70),
                    control2: CGPoint(x: W * 0.520, y: botPy)
                )
                ctx.addQuadCurve(to: CGPoint(x: W * 0.479, y: botPy), control: CGPoint(x: W * 0.5, y: yToPy(0.01)))
                ctx.addCurve(
                    to: CGPoint(x: W * 0.484, y: midPy),
                    control1: CGPoint(x: W * 0.480, y: botPy),
                    control2: CGPoint(x: W * 0.482, y: midPy + 70)
                )
                ctx.addCurve(
                    to: CGPoint(x: W * 0.462, y: chinPy),
                    control1: CGPoint(x: W * 0.486, y: chestPy),
                    control2: CGPoint(x: W * 0.474, y: neckPy)
                )
                ctx.addCurve(
                    to: CGPoint(x: W * 0.5, y: nosePy),
                    control1: CGPoint(x: W * 0.448, y: chinPy - 22),
                    control2: CGPoint(x: W * 0.466, y: nosePy)
                )
                ctx.closePath()
                ctx.fillPath()

                if coat.blaze {
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: W * 0.482, y: nosePy + 10))
                    ctx.addCurve(
                        to: CGPoint(x: W * 0.5, y: yToPy(2.26)),
                        control1: CGPoint(x: W * 0.487, y: yToPy(1.96)),
                        control2: CGPoint(x: W * 0.493, y: yToPy(2.12))
                    )
                    ctx.addCurve(
                        to: CGPoint(x: W * 0.518, y: nosePy + 10),
                        control1: CGPoint(x: W * 0.507, y: yToPy(2.12)),
                        control2: CGPoint(x: W * 0.513, y: yToPy(1.96))
                    )
                    ctx.closePath()
                    ctx.fillPath()
                }
            }

            if let points = coat.points {
                if let maskGrad = CGGradient(
                    colorsSpace: ColorUtils.sRGBSpace,
                    colors: [
                        ColorUtils.cgColor(points, alpha: 0.94),
                        ColorUtils.cgColor(points, alpha: 0.94),
                        ColorUtils.cgColor(ColorUtils.mix(points, coat.base, 0.55), alpha: 0.72),
                        ColorUtils.cgColor(points, alpha: 0.0),
                    ] as CFArray,
                    locations: [0.0, 0.45, 0.76, 1.0]
                ) {
                    let c = CGPoint(x: W * 0.5, y: yToPy(1.88))
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: 0, y: 0, width: W, height: H * 0.48))
                    ctx.drawRadialGradient(maskGrad, startCenter: c, startRadius: 24, endCenter: c, endRadius: 175, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    ctx.restoreGState()
                }
                if let haunchGrad = CGGradient(
                    colorsSpace: ColorUtils.sRGBSpace,
                    colors: [ColorUtils.cgColor(points, alpha: 0.30), ColorUtils.cgColor(points, alpha: 0.0)] as CFArray,
                    locations: [0.0, 1.0]
                ) {
                    let c = CGPoint(x: W * 0.5, y: H * 1.04)
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: 0, y: H * 0.55, width: W, height: H * 0.45))
                    ctx.drawRadialGradient(haunchGrad, startCenter: c, startRadius: 20, endCenter: c, endRadius: H * 0.36, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    ctx.restoreGState()
                }
            }
        }
    }

    /// Tail texture along length (u = 0 base -> u = 1 tip).
    static func tailTexture(for coat: ResolvedCoat) -> CGImage? {
        renderBitmap(width: 256, height: 64) { ctx, W, H in
            ctx.setFillColor(ColorUtils.cgColor(coat.base))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

            if let points = coat.points, let grad = CGGradient(
                colorsSpace: ColorUtils.sRGBSpace,
                colors: [ColorUtils.cgColor(coat.base), ColorUtils.cgColor(points)] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: W * 0.2, y: 0, width: W * 0.8, height: H))
                ctx.drawLinearGradient(grad, start: CGPoint(x: W * 0.2, y: 0), end: CGPoint(x: W * 0.72, y: 0), options: [.drawsAfterEndLocation])
                ctx.restoreGState()
            } else if let patches = coat.patches, coat.id != "tortie" {
                ctx.setFillColor(ColorUtils.cgColor(patches.1))
                ctx.fill(CGRect(x: W * 0.42, y: 0, width: W * 0.58, height: H))
            }

            if let stripes = coat.stripes {
                ctx.setFillColor(ColorUtils.cgColor(stripes, alpha: 0.80))
                for t in [0.22, 0.38, 0.54, 0.70, 0.84] as [CGFloat] {
                    ctx.fill(CGRect(x: W * t, y: 0, width: W * 0.06, height: H))
                }
            }

            if let belly = coat.belly, coat.id == "tuxedo" {
                ctx.setFillColor(ColorUtils.cgColor(belly))
                ctx.fill(CGRect(x: W * 0.80, y: 0, width: W * 0.20, height: H))
            }
        }
    }

    /// Smooth plush arm texture (NO sharp dark V-stripes — soft tabby bands + smooth wrist sock transition!).
    static func armTexture(for coat: ResolvedCoat) -> CGImage? {
        renderBitmap(width: 256, height: 64) { ctx, W, H in
            let armCol = coat.points != nil ? ColorUtils.mix(coat.base, coat.points!, 0.45) : coat.base
            ctx.setFillColor(ColorUtils.cgColor(armCol))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

            if let points = coat.points, let grad = CGGradient(
                colorsSpace: ColorUtils.sRGBSpace,
                colors: [ColorUtils.cgColor(coat.base), ColorUtils.cgColor(coat.base), ColorUtils.cgColor(armCol), ColorUtils.cgColor(points)] as CFArray,
                locations: [0.0, 0.32, 0.68, 1.0]
            ) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: W, y: 0), options: [])
            }

            if let stripes = coat.stripes {
                ctx.setFillColor(ColorUtils.cgColor(stripes, alpha: 0.78))
                for t in [0.36, 0.56, 0.74] as [CGFloat] {
                    ctx.fill(CGRect(x: W * t, y: 0, width: W * 0.065, height: H))
                }
            }
        }
    }

    /// Stitched desk mat texture (1024x256).
    static func matTexture(for theme: DeskTheme) -> CGImage? {
        renderBitmap(width: 1024, height: 256) { ctx, W, H in
            ctx.setFillColor(ColorUtils.cgColor(theme.mat))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

            let inset: CGFloat = 16
            let rect = CGRect(x: inset, y: inset, width: W - inset * 2, height: H - inset * 2)
            let path = CGPath(roundedRect: rect, cornerWidth: 38, cornerHeight: 38, transform: nil)
            ctx.addPath(path)
            ctx.setStrokeColor(ColorUtils.cgColor(theme.matStitch, alpha: 0.72))
            ctx.setLineWidth(3.5)
            ctx.setLineDash(phase: 0, lengths: [12, 10])
            ctx.strokePath()
        }
    }
}
