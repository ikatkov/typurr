import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Typurr

final class RendererSnapshotTests: XCTestCase {
    private func pixelStats(_ cgImage: CGImage) throws -> (nonTransparent: Int, total: Int, hasColorVariation: Bool) {
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: ColorUtils.sRGBSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw NSError(domain: "RendererSnapshotTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let total = width * height
        var nonTransparent = 0
        var firstRGB: (UInt8, UInt8, UInt8)?
        var hasVariation = false
        for i in 0..<total {
            let o = i * 4
            if buffer[o + 3] > 20 {
                nonTransparent += 1
                let rgb = (buffer[o], buffer[o + 1], buffer[o + 2])
                if let f = firstRGB {
                    if abs(Int(f.0) - Int(rgb.0)) + abs(Int(f.1) - Int(rgb.1)) + abs(Int(f.2) - Int(rgb.2)) > 20 {
                        hasVariation = true
                    }
                } else {
                    firstRGB = rgb
                }
            }
        }
        return (nonTransparent, total, hasVariation)
    }

    private func writePNG(_ cgImage: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        CGImageDestinationFinalize(dest)
    }

    func testNative3DSceneRendersAllKeyPoses() throws {
        let scene3D = CatScene3D()
        let dumpDir = ProcessInfo.processInfo.environment["TYPURR_DUMP_SNAPSHOTS"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let dumpDir {
            try? FileManager.default.createDirectory(at: dumpDir, withIntermediateDirectories: true)
        }

        let poses: [(String, String, (CatBrain) -> Void)] = [
            ("01-idle", "tuxedo", { b in
                b.pointerAt(280, 120)
                for _ in 0..<60 { b.tick(1.0 / 60.0) }
            }),
            ("02-lookup", "tuxedo", { b in
                b.pointerAt(80, -320)
                for _ in 0..<70 { b.tick(1.0 / 60.0) }
            }),
            ("03-typing", "tuxedo", { b in
                b.pointerAt(240, 330)
                b.keyDown("w", label: "W")
                b.keyDown("o", label: "O")
                for _ in 0..<18 { b.tick(1.0 / 60.0) }
            }),
            ("04-mouse-lean", "tuxedo", { b in
                b.pointerAt(440, 120)
                b.mouseMoved(dx: 30, dy: 8)
                b.mouseButton(.left, down: true)
                for _ in 0..<50 { b.tick(1.0 / 60.0) }
            }),
            ("05-ginger", "ginger", { b in
                b.pointerAt(250, 140)
                for _ in 0..<60 { b.tick(1.0 / 60.0) }
            }),
            ("06-siamese-pet", "siamese", { b in
                b.petStart(235, 130)
                for _ in 0..<55 { b.tick(1.0 / 60.0) }
            }),
            ("07-calico-sleep", "calico", { b in
                b.forceState(.sleep)
                for _ in 0..<260 { b.tick(1.0 / 60.0) }
            }),
            ("08-left-handed", "brown", { b in
                b.setOptions(mirrored: true)
                b.pointerAt(240, 330)
                b.mouseMoved(dx: -20, dy: 5)
                b.mouseButton(.left, down: true)
                b.keyDown("d", label: "D")
                for _ in 0..<30 { b.tick(1.0 / 60.0) }
            }),
            ("09-extreme-split", "tuxedo", { b in
                b.pointerAt(440, 210)
                b.mouseMoved(dx: 35, dy: 5)
                b.mouseButton(.left, down: true)
                b.keyDown("lshift", label: "⇧")
                for _ in 0..<40 { b.tick(1.0 / 60.0) }
            }),
        ]

        let size = CGSize(width: Geometry.scene.w, height: Geometry.scene.h)
        for (name, coatId, configure) in poses {
            let b = CatBrain(random: { 0.5 })
            b.nextBlink = 1e9
            b.nextEar = 1e9
            configure(b)

            let coat = try XCTUnwrap(Coats.byId[coatId])
            let cg = try XCTUnwrap(
                scene3D.snapshot(
                    size: size,
                    scale: 2.0,
                    pose: b.pose,
                    coat: coat,
                    theme: Themes.defaultTheme,
                    options: RenderOptions()
                ),
                "\(name) failed to render Metal snapshot"
            )

            let stats = try pixelStats(cg)
            let coverage = Double(stats.nonTransparent) / Double(stats.total)
            XCTAssertGreaterThan(coverage, 0.12, "\(name) coverage too low (\(coverage))")
            XCTAssertLessThan(coverage, 0.90, "\(name) background should be transparent (\(coverage))")
            XCTAssertTrue(stats.hasColorVariation, "\(name) rendered flat single color")

            if let dumpDir {
                writePNG(cg, to: dumpDir.appendingPathComponent("\(name).png"))
            }
        }
    }

    func testEveryBuiltInCoatAndThemeRendersCleanlyIn3D() throws {
        let scene3D = CatScene3D()
        let b = CatBrain(random: { 0.5 })
        b.nextBlink = 1e9
        b.nextEar = 1e9
        b.keyDown("f", label: "F")
        for _ in 0..<15 { b.tick(1.0 / 60.0) }

        let size = CGSize(width: 240, height: 210)
        for coat in Coats.builtIn {
            let cg = try XCTUnwrap(
                scene3D.snapshot(
                    size: size,
                    scale: 1.0,
                    pose: b.pose,
                    coat: coat,
                    theme: Themes.defaultTheme,
                    options: RenderOptions(greenScreen: coat.id == "black")
                ),
                "Failed to render coat \(coat.id)"
            )
            let stats = try pixelStats(cg)
            XCTAssertGreaterThan(stats.nonTransparent, 5000, "Coat \(coat.id) rendered empty")
            XCTAssertTrue(stats.hasColorVariation, "Coat \(coat.id) has no color variation")
        }

        for theme in Themes.builtIn {
            let cg = try XCTUnwrap(
                scene3D.snapshot(
                    size: size,
                    scale: 1.0,
                    pose: b.pose,
                    coat: Coats.defaultCoat,
                    theme: theme,
                    options: RenderOptions()
                ),
                "Failed to render theme \(theme.id)"
            )
            let stats = try pixelStats(cg)
            XCTAssertGreaterThan(stats.nonTransparent, 5000, "Theme \(theme.id) rendered empty")
        }
    }
}
