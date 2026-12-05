import AppKit
import CoreGraphics
import Foundation
import Metal
import QuartzCore
import SceneKit
import simd

/// Native macOS flat-illustrated 3D SceneKit/Metal renderer for Typurr combining
/// the pure unlit editorial look of design_preview.md (flat colors, hairline whiskers,
/// crisp leg-crease lines, whole cat + all 4 paws visible behind keyboard) with a
/// Blender-style unified 5-bone skinned skeleton, torso compression/extension, and
/// floating-clavicle 2-bone analytic IK forelegs.
final class CatScene3D {
    private static let deskCenterX: Double = Geometry.scene.w / 2.0 // 240
    private static let catX: Double = (Geometry.cx - deskCenterX) / 100.0 // -0.18
    private static let catZ: Double = -0.56
    private static let deskZRef: Double = 324.0
    private static let deskZScale: Double = 54.0
    private static let catTotalH: Float = 2.34

    // Fixed anatomical feline foreleg bone lengths (~56% of seated height — NO rubber-band stretching, cat leans to reach!)
    private static let armL1: Float = 0.66
    private static let armL2: Float = 0.68
    private static let armMaxReach: Float = (armL1 + armL2) * 0.99

    /// Clean tapered feline smash-leg radius: flares smoothly into shoulder, slim graceful taper straight down to wrist.
    private static func armRadius(_ t: Float) -> Float {
        let om = max(0.0, 1.0 - t)
        return 0.078 + 0.088 * pow(om, 1.35)
    }

    /// Tucked seated resting wrist bridge (stays smoothly inside torso up top, emerges cleanly into the solid paw!).
    private static func restArmRadius(_ t: Float) -> Float {
        Float(lerp(0.046, 0.072, Double(t)))
    }

    /// True 2-bone foreleg centerline with a smooth C1 rounded bend right at the elbow joint.
    private static func eval2BoneArm(
        sh: SIMD3<Float>,
        elbow: SIMD3<Float>,
        wrist: SIMD3<Float>,
        t: Float
    ) -> SIMD3<Float> {
        let f0: Float = 0.34
        let f1: Float = 0.66
        if t <= f0 {
            let u = t / 0.5
            return sh + (elbow - sh) * u
        } else if t >= f1 {
            let u = (t - 0.5) / 0.5
            return elbow + (wrist - elbow) * u
        } else {
            let u = (t - f0) / (f1 - f0)
            let om = 1.0 - u
            let a = sh + (elbow - sh) * (f0 / 0.5)
            let b = elbow + (wrist - elbow) * ((f1 - 0.5) / 0.5)
            return om * om * a + 2.0 * om * u * elbow + u * u * b
        }
    }

    // 5-bone bind heights: pelvis, spine, chest, neck, head
    private static let boneY: [Float] = [0.0, 0.48, 1.04, 1.50, 1.86]

    // Shared continuous cat silhouette profile matched to example ratios (worldY, rx, rz, zOffset)
    private static let catProfile: [(Float, Float, Float, Float)] = [
        (0.00, 0.00, 0.00, 0.00),
        (0.02, 0.40, 0.32, 0.00),
        (0.18, 0.53, 0.42, 0.00),
        (0.48, 0.62, 0.48, 0.00),
        (0.82, 0.66, 0.51, 0.00),
        (1.16, 0.60, 0.48, 0.01),
        (1.44, 0.51, 0.43, 0.02),
        (1.64, 0.50, 0.42, 0.03),
        (1.84, 0.57, 0.47, 0.04),
        (2.00, 0.56, 0.46, 0.04),
        (2.16, 0.49, 0.41, 0.02),
        (2.26, 0.35, 0.30, 0.00),
        (2.31, 0.20, 0.17, -0.01),
        (2.34, 0.00, 0.00, -0.01),
    ]

    private static func sampleProfileT(_ t: Float) -> (Float, Float, Float, Float) {
        let f = clampF(t, 0, 1) * Float(catProfile.count - 1)
        let i1 = min(catProfile.count - 1, Int(floor(f)))
        let i0 = max(0, i1 - 1)
        let i2 = min(catProfile.count - 1, i1 + 1)
        let i3 = min(catProfile.count - 1, i1 + 2)
        let u = f - Float(i1)
        let u2 = u * u
        let u3 = u2 * u
        func cm(_ p0: Float, _ p1: Float, _ p2: Float, _ p3: Float) -> Float {
            0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u2 + (-p0 + 3 * p1 - 3 * p2 + p3) * u3)
        }
        let y = catProfile[i1].0 + (catProfile[i2].0 - catProfile[i1].0) * u
        let rx = max(0.0, cm(catProfile[i0].1, catProfile[i1].1, catProfile[i2].1, catProfile[i3].1))
        let rz = max(0.0, cm(catProfile[i0].2, catProfile[i1].2, catProfile[i2].2, catProfile[i3].2))
        let zo = cm(catProfile[i0].3, catProfile[i1].3, catProfile[i2].3, catProfile[i3].3)
        return (y, rx, rz, zo)
    }

    private static func sampleProfileAtY(_ targetY: Float) -> (Float, Float, Float, Float) {
        let y = clampF(targetY, 0, catTotalH)
        var i1 = 0
        for i in 0..<(catProfile.count - 1) {
            if y >= catProfile[i].0 && y <= catProfile[i + 1].0 {
                i1 = i
                break
            }
        }
        let y0 = catProfile[i1].0, y1 = catProfile[i1 + 1].0
        let u = y1 > y0 ? (y - y0) / (y1 - y0) : 0
        let t = (Float(i1) + u) / Float(catProfile.count - 1)
        return sampleProfileT(t)
    }

    private static func headSurfacePoint(ang: Float, worldY: Float, outOffset: Float = 0.006) -> SIMD3<Float> {
        let (_, rx, rz, zo) = sampleProfileAtY(worldY)
        let sA = sin(ang), cA = cos(ang)
        let nx = rx > 1e-4 ? sA / rx : sA
        let nz = rz > 1e-4 ? cA / rz : cA
        let nLen = max(1e-6, hypot(nx, nz))
        return SIMD3<Float>(
            rx * sA + (nx / nLen) * outOffset,
            worldY - boneY[4],
            zo + rz * cA + (nz / nLen) * outOffset
        )
    }

    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let rootNode = SCNNode()

    // Desk nodes & materials
    private let deskGroup = SCNNode()
    private let matNode = SCNNode()
    private let matShadowNode = SCNNode()
    private let matMaterial = SCNMaterial()

    private let kbGroup = SCNNode()
    private let kbCaseNode = SCNNode()
    private let kbRimNode = SCNNode()
    private let kbCaseMat = SCNMaterial()
    private let kbCaseSideMat = SCNMaterial()
    private let kbRimMat = SCNMaterial()

    private struct KeyEntry {
        let key: DrawnKey
        let node: SCNNode
        let topMat: SCNMaterial
        let sideMat: SCNMaterial
        let role: Int // 0 = regular, 1 = mod, 2 = accent
        var baseHex: String
        let baseY: CGFloat
    }
    private var keyEntries: [String: KeyEntry] = [:]

    private let mouseGroup = SCNNode()
    private let mouseTopMat = SCNMaterial()
    private let mouseSideMat = SCNMaterial()
    private let mouseBtnLMat = SCNMaterial()
    private let mouseBtnRMat = SCNMaterial()
    private let mouseDivMat = SCNMaterial()
    private let wheelGroup = SCNNode()
    private let wheelMat = SCNMaterial()

    // Unified skinned cat rig (5-bone skeleton + rest mesh for fast LBS)
    private struct UnifiedRestMesh {
        let restPositions: [SIMD3<Float>]
        let restNormals: [SIMD3<Float>]
        let uvs: [SIMD2<Float>]
        let indices: [UInt32]
        let skinIndices: [SIMD4<Int32>]
        let skinWeights: [SIMD4<Float>]
        let invBindMatrices: [simd_float4x4]
    }
    private let unifiedRestMesh: UnifiedRestMesh

    private let catRoot = SCNNode()
    private let catSkinnedNode = SCNNode()
    private let catMat = SCNMaterial()

    // 5-bone hierarchy nodes (child attachments like face/ears/hind paws ride these directly!)
    private let pelvisBone = SCNNode()
    private let spineBone = SCNNode()
    private let chestBone = SCNNode()
    private let neckBone = SCNNode()
    private let headBone = SCNNode()

    private let pawMat = SCNMaterial()
    private let pawRimMat = SCNMaterial()
    private let creaseMat = SCNMaterial()
    private let earPivotL = SCNNode()
    private let earPivotR = SCNNode()
    private let earMatL = SCNMaterial()
    private let earMatR = SCNMaterial()
    private let innerEarMat = SCNMaterial()

    private let eyeMatL = SCNMaterial()
    private let eyeMatR = SCNMaterial()
    private let noseNode = SCNNode()
    private let noseMat = SCNMaterial()
    private let mouthNode = SCNNode()
    private let mouthMat = SCNMaterial()
    private let blushMat = SCNMaterial()
    private let whiskerMat = SCNMaterial()

    private let armMat = SCNMaterial()
    private let armNodeL = SCNNode()
    private let armNodeR = SCNNode()
    private let creaseOuterL = SCNNode()
    private let creaseInnerL = SCNNode()
    private let creaseOuterR = SCNNode()
    private let creaseInnerR = SCNNode()
    private let pawNodeL = SCNNode()
    private let pawNodeR = SCNNode()

    private let tailMat = SCNMaterial()
    private let tailTipMat = SCNMaterial()
    private let tailNode = SCNNode()
    private let tailTipNode = SCNNode()

    private var currentCoat: ResolvedCoat?
    private var currentTheme: DeskTheme?

    private lazy var offscreenRenderer: SCNRenderer? = {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let r = SCNRenderer(device: device, options: nil)
        r.scene = scene
        r.pointOfView = cameraNode
        r.autoenablesDefaultLighting = false
        r.technique = Self.makeHandDrawnTechnique()
        return r
    }()

    /// Native Metal GPU post-process filter applied AFTER the 3D skeleton shapes the cat:
    /// adds subtle static hand-drawn ink-edge wobble and warm matte gouache/paper grain.
    static func makeHandDrawnTechnique() -> SCNTechnique? {
        let dict: [String: Any] = [
            "passes": [
                "scene_pass": [
                    "draw": "DRAW_SCENE",
                    "colorStates": ["clear": true, "clearColor": "0.0 0.0 0.0 0.0"],
                    "outputs": ["color": "scene_color"],
                    "sampleCount": 4,
                ],
                "hand_drawn_pass": [
                    "draw": "DRAW_QUAD",
                    "metalVertexShader": "handDrawnPostVertex",
                    "metalFragmentShader": "handDrawnPostFragment",
                    "inputs": ["colorSampler": "scene_color"],
                    "outputs": ["color": "COLOR"],
                    "colorStates": ["clear": true, "clearColor": "0.0 0.0 0.0 0.0"],
                ],
            ],
            "sequence": ["scene_pass", "hand_drawn_pass"],
            "targets": [
                "scene_color": [
                    "type": "color",
                ],
            ],
        ]
        return SCNTechnique(dictionary: dict)
    }

    init() {
        self.unifiedRestMesh = Self.buildUnifiedRestMesh()
        setupCameraAndLights()
        scene.rootNode.addChildNode(rootNode)
        buildDesk()
        buildSkinnedCat()
        apply(
            pose: Pose.defaultPose(),
            coat: Coats.defaultCoat,
            theme: Themes.defaultTheme,
            options: RenderOptions()
        )
    }

    // MARK: - Math & material helpers

    private static func deskX(_ sx: Double, mirrored: Bool = false) -> CGFloat {
        let x = mirrored ? (Geometry.scene.w - sx) : sx
        return CGFloat(((x - deskCenterX) / 100.0) * 0.84)
    }

    private static func deskZ(_ sy: Double) -> CGFloat {
        CGFloat((sy - deskZRef) / deskZScale)
    }

    private static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
        max(a, min(b, v))
    }

    private static func clampF(_ v: Float, _ a: Float, _ b: Float) -> Float {
        max(a, min(b, v))
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = clampF((x - e0) / (e1 - e0), 0, 1)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func makeConstantMaterial(_ hex: String? = nil, alpha: CGFloat = 1.0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        if let hex {
            m.diffuse.contents = CatTextureGenerator.nsColor(hex, alpha: alpha)
        }
        return m
    }

    private static func vec3(_ hex: String) -> SCNVector3 {
        let (r, g, b) = ColorUtils.hexToRgb(hex)
        return SCNVector3(CGFloat(r / 255.0), CGFloat(g / 255.0), CGFloat(b / 255.0))
    }

    /// 2-Bone Analytic IK solver for a feline foreleg (shoulder -> elbow -> paw).
    private static func solve2BoneIK(
        shoulder: SIMD3<Float>,
        target: SIMD3<Float>,
        len1: Float,
        len2: Float,
        poleDir: SIMD3<Float>
    ) -> SIMD3<Float> {
        var dir = target - shoulder
        let rawDist = simd_length(dir)
        let minDist = abs(len1 - len2) + 0.04
        let maxDist = (len1 + len2) * 0.992
        let d = clampF(rawDist, minDist, maxDist)
        dir = rawDist < 1e-5 ? SIMD3<Float>(0, -1, 0) : (dir / rawDist)

        let cosA = clampF((len1 * len1 + d * d - len2 * len2) / (2.0 * len1 * d), -1.0, 1.0)
        let sinA = sqrt(max(0.0, 1.0 - cosA * cosA))

        var up = poleDir - dir * simd_dot(poleDir, dir)
        if simd_length_squared(up) < 1e-6 {
            up = simd_cross(dir, SIMD3<Float>(0, 0, -1))
        }
        up = simd_normalize(up)
        return shoulder + dir * (len1 * cosA) + up * (len1 * sinA)
    }

    // MARK: - Telephoto 2.5D editorial camera (flattens 3D perspective into crisp hand-drawn 2D projection!)

    private func setupCameraAndLights() {
        let cam = SCNCamera()
        cam.fieldOfView = 13.3
        cam.zNear = 0.5
        cam.zFar = 60.0
        cameraNode.camera = cam
        cameraNode.position = SCNVector3(0, 5.22, 16.33)
        cameraNode.look(at: SCNVector3(0, 1.06, 0.12))
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: - Desk construction

    private func buildDesk() {
        rootNode.addChildNode(deskGroup)

        let matW = CGFloat((Geometry.mat.w / 100.0) * 0.86)
        let matD = CGFloat((Geometry.mat.h / Self.deskZScale) * 1.15)
        let matGeo = Self.buildExtrudedRoundedMat(width: Float(matW), depth: Float(matD), height: 0.025, radius: 0.22)
        matMaterial.lightingModel = .constant
        matMaterial.diffuse.contents = CatTextureGenerator.nsColor("#8fa5c6")
        matGeo.materials = [matMaterial]
        matNode.geometry = matGeo
        matNode.position = SCNVector3(0, -0.015, Self.deskZ(Geometry.mat.y + Geometry.mat.h / 2.0))
        matNode.isHidden = true
        deskGroup.addChildNode(matNode)

        let shPlane = SCNPlane(width: matW * 1.02, height: matD * 1.04)
        let shMat = SCNMaterial()
        shMat.lightingModel = .constant
        shMat.diffuse.contents = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.08)
        shMat.writesToDepthBuffer = false
        shPlane.materials = [shMat]
        matShadowNode.geometry = shPlane
        matShadowNode.eulerAngles = SCNVector3(-CGFloat.pi / 2.0, 0, 0)
        matShadowNode.position = SCNVector3(0, -0.032, Self.deskZ(Geometry.mat.y + Geometry.mat.h / 2.0) + 0.04)
        matShadowNode.isHidden = true
        deskGroup.addChildNode(matShadowNode)

        // Keyboard
        deskGroup.addChildNode(kbGroup)
        let kbW = CGFloat(((Geometry.kb.topHalfW + Geometry.kb.bottomHalfW) / 100.0) * 0.84)
        let kbD = CGFloat((Geometry.kb.bottomY - Geometry.kb.topY) / Self.deskZScale)
        let kbCenterZ = Self.deskZ((Geometry.kb.topY + Geometry.kb.bottomY) / 2.0)

        let casePath = NSBezierPath(
            roundedRect: NSRect(x: -kbW / 2.0, y: -kbD / 2.0, width: kbW, height: kbD),
            xRadius: 0.11,
            yRadius: 0.11
        )
        casePath.flatness = 0.002
        let caseShape = SCNShape(path: casePath, extrusionDepth: 0.08)
        caseShape.chamferRadius = 0.015
        kbCaseMat.lightingModel = .constant
        kbCaseSideMat.lightingModel = .constant
        kbCaseMat.diffuse.contents = CatTextureGenerator.nsColor("#efe6d8")
        kbCaseSideMat.diffuse.contents = CatTextureGenerator.nsColor("#d3c6b3")
        caseShape.materials = [kbCaseMat, kbCaseSideMat, kbCaseSideMat, kbCaseMat, kbCaseSideMat]
        kbCaseNode.geometry = caseShape
        kbCaseNode.eulerAngles = SCNVector3(-CGFloat.pi / 2.0, 0, 0)
        kbCaseNode.position = SCNVector3(CGFloat(Self.catX * 0.84), 0.04, kbCenterZ)
        kbGroup.addChildNode(kbCaseNode)

        let rimPath = NSBezierPath(
            roundedRect: NSRect(x: -(kbW + 0.03) / 2.0, y: -(kbD + 0.03) / 2.0, width: kbW + 0.03, height: kbD + 0.03),
            xRadius: 0.12,
            yRadius: 0.12
        )
        rimPath.flatness = 0.002
        let rimShape = SCNShape(path: rimPath, extrusionDepth: 0.025)
        kbRimMat.lightingModel = .constant
        kbRimMat.diffuse.contents = CatTextureGenerator.nsColor("#2b211d", alpha: 0.45)
        rimShape.materials = [kbRimMat]
        kbRimNode.geometry = rimShape
        kbRimNode.eulerAngles = SCNVector3(-CGFloat.pi / 2.0, 0, 0)
        kbRimNode.position = SCNVector3(CGFloat(Self.catX * 0.84), -0.002, kbCenterZ + 0.015)
        kbGroup.addChildNode(kbRimNode)

        let km = Keymap.shared
        for k in Geometry.keys {
            let kw = CGFloat((k.w / 100.0) * 0.80)
            let kd = CGFloat((k.h / Self.deskZScale) * 0.88)
            let box = SCNBox(width: kw, height: 0.055, length: kd, chamferRadius: 0.006)
            let topMat = Self.makeConstantMaterial("#fffaf1")
            let sideMat = Self.makeConstantMaterial("#ddd2c1")
            box.materials = [sideMat, sideMat, sideMat, sideMat, topMat, sideMat]
            let node = SCNNode(geometry: box)
            let baseY: CGFloat = 0.105
            node.position = SCNVector3(Self.deskX(k.cx), baseY, Self.deskZ(k.cy))
            kbGroup.addChildNode(node)
            let role = km.isAccent(k.id) ? 2 : (km.isMod(k.id) ? 1 : 0)
            keyEntries[k.id] = KeyEntry(key: k, node: node, topMat: topMat, sideMat: sideMat, role: role, baseHex: "#fffaf1", baseY: baseY)
        }

        // 3D Oval Mouse
        deskGroup.addChildNode(mouseGroup)
        let mRx = CGFloat((Geometry.mouse.rx / 100.0) * 0.95)
        let mRz = CGFloat(Geometry.mouse.ry / Self.deskZScale)

        let baseCyl = SCNCylinder(radius: 1.0, height: 0.07)
        baseCyl.radialSegmentCount = 28
        mouseSideMat.lightingModel = .constant
        mouseSideMat.diffuse.contents = CatTextureGenerator.nsColor("#ddd2c1")
        baseCyl.materials = [mouseSideMat]
        let mBaseNode = SCNNode(geometry: baseCyl)
        mBaseNode.scale = SCNVector3(mRx * 1.02, 1.0, mRz * 1.02)
        mBaseNode.position = SCNVector3(0, 0.035, 0)
        mouseGroup.addChildNode(mBaseNode)

        let topGeo = Self.buildHemisphereGeometry(rx: mRx, ry: 0.11, rz: mRz, radialSegs: 28, ringSegs: 12)
        mouseTopMat.lightingModel = .constant
        mouseTopMat.diffuse.contents = CatTextureGenerator.nsColor("#fffaf1")
        topGeo.materials = [mouseTopMat]
        let mTopNode = SCNNode(geometry: topGeo)
        mTopNode.position = SCNVector3(0, 0.065, 0)
        mouseGroup.addChildNode(mTopNode)

        mouseBtnLMat.lightingModel = .constant
        mouseBtnLMat.diffuse.contents = CatTextureGenerator.nsColor("#ffcf47", alpha: 0.0)
        mouseBtnLMat.writesToDepthBuffer = false
        mouseBtnRMat.lightingModel = .constant
        mouseBtnRMat.diffuse.contents = CatTextureGenerator.nsColor("#ffcf47", alpha: 0.0)
        mouseBtnRMat.writesToDepthBuffer = false

        let btnLNode = SCNNode(geometry: Self.buildMouseButtonPatch(rx: mRx * 0.90, rz: mRz * 0.86, left: true, material: mouseBtnLMat))
        btnLNode.position = SCNVector3(0, 0.145, 0)
        btnLNode.renderingOrder = 2
        mouseGroup.addChildNode(btnLNode)

        let btnRNode = SCNNode(geometry: Self.buildMouseButtonPatch(rx: mRx * 0.90, rz: mRz * 0.86, left: false, material: mouseBtnRMat))
        btnRNode.position = SCNVector3(0, 0.145, 0)
        btnRNode.renderingOrder = 2
        mouseGroup.addChildNode(btnRNode)

        let divBox = SCNBox(width: 0.012, height: 0.008, length: mRz * 0.56, chamferRadius: 0)
        mouseDivMat.lightingModel = .constant
        mouseDivMat.diffuse.contents = CatTextureGenerator.nsColor("#2b211d", alpha: 0.35)
        divBox.materials = [mouseDivMat]
        let divNode = SCNNode(geometry: divBox)
        divNode.position = SCNVector3(0, 0.146, -mRz * 0.28)
        divNode.eulerAngles = SCNVector3(0.12, 0, 0)
        mouseGroup.addChildNode(divNode)

        wheelGroup.position = SCNVector3(0, 0.142, -mRz * 0.30)
        let wCyl = SCNCylinder(radius: 0.032, height: 0.038)
        wCyl.radialSegmentCount = 14
        wheelMat.lightingModel = .constant
        wheelMat.diffuse.contents = CatTextureGenerator.nsColor("#5b5350")
        wCyl.materials = [wheelMat]
        let wMesh = SCNNode(geometry: wCyl)
        wMesh.eulerAngles = SCNVector3(0, 0, CGFloat.pi / 2.0)
        wheelGroup.addChildNode(wMesh)

        let notchMat = Self.makeConstantMaterial("#2b2523")
        let notchBox = SCNBox(width: 0.042, height: 0.009, length: 0.009, chamferRadius: 0)
        notchBox.materials = [notchMat]
        for i in 0..<6 {
            let a = (CGFloat(i) / 6.0) * CGFloat.pi * 2.0
            let n = SCNNode(geometry: notchBox)
            n.position = SCNVector3(0, sin(a) * 0.031, cos(a) * 0.031)
            n.eulerAngles = SCNVector3(a, 0, 0)
            wheelGroup.addChildNode(n)
        }
        mouseGroup.addChildNode(wheelGroup)
        mouseGroup.position = SCNVector3(Self.deskX(Geometry.mouse.x), 0, Self.deskZ(Geometry.mouse.y))
    }

    // MARK: - Unified Skinned Cat Skeleton Construction

    private func buildSkinnedCat() {
        catRoot.position = SCNVector3(CGFloat(Self.catX * 0.94), 0, CGFloat(Self.catZ))
        rootNode.addChildNode(catRoot)

        // 100% pure flat unlit constant shading (reads like crisp 2D editorial illustration, never 3D clay!)
        catMat.lightingModel = .constant
        catRoot.addChildNode(catSkinnedNode)

        // 5-Bone Blender-style Spine-Neck-Head hierarchy
        pelvisBone.position = SCNVector3(0, CGFloat(Self.boneY[0]), 0)
        spineBone.position = SCNVector3(0, CGFloat(Self.boneY[1] - Self.boneY[0]), 0)
        chestBone.position = SCNVector3(0, CGFloat(Self.boneY[2] - Self.boneY[1]), 0)
        neckBone.position = SCNVector3(0, CGFloat(Self.boneY[3] - Self.boneY[2]), 0)
        headBone.position = SCNVector3(0, CGFloat(Self.boneY[4] - Self.boneY[3]), 0)

        catRoot.addChildNode(pelvisBone)
        pelvisBone.addChildNode(spineBone)
        spineBone.addChildNode(chestBone)
        chestBone.addChildNode(neckBone)
        neckBone.addChildNode(headBone)

        // Tucked hind paws with crisp OPAQUE hand-inked outline (paws are NEVER transparent!)
        pawMat.lightingModel = .constant
        pawMat.diffuse.contents = CatTextureGenerator.nsColor("#f8f4ec")
        pawRimMat.lightingModel = .constant
        pawRimMat.cullMode = .front
        pawRimMat.diffuse.contents = CatTextureGenerator.nsColor("#5c4d43")

        for s in [-1.0, 1.0] as [CGFloat] {
            let hg = SCNNode()
            hg.position = SCNVector3(s * 0.37, 0.084, 0.27)
            hg.eulerAngles = SCNVector3(0, -s * 0.28, 0)

            let sph = SCNSphere(radius: 0.132)
            sph.segmentCount = 20
            sph.materials = [pawMat]
            let m = SCNNode(geometry: sph)
            m.scale = SCNVector3(1.14, 0.58, 1.05)
            hg.addChildNode(m)

            let sphR = SCNSphere(radius: 0.132)
            sphR.segmentCount = 20
            sphR.materials = [pawRimMat]
            let r = SCNNode(geometry: sphR)
            r.scale = SCNVector3(1.14 * 1.08, 0.58 * 1.08, 1.05 * 1.08)
            hg.addChildNode(r)

            pelvisBone.addChildNode(hg)
        }

        // Ultra-thin flat hand-drawn organic kitten ears attached directly to headBone (short wide-based!)
        earMatL.lightingModel = .constant
        earMatR.lightingModel = .constant
        innerEarMat.lightingModel = .constant
        innerEarMat.isDoubleSided = true

        for (pivot, s, mat) in [(earPivotL, CGFloat(-1.0), earMatL), (earPivotR, CGFloat(1.0), earMatR)] {
            pivot.position = SCNVector3(s * 0.31, 0.28, -0.02)

            let earShape = SCNShape(path: Self.buildEarBezierPath(scale: 1.0, flipX: s < 0), extrusionDepth: 0.016)
            earShape.chamferRadius = 0.0
            earShape.materials = [mat]
            pivot.addChildNode(SCNNode(geometry: earShape))

            let innerShape = SCNShape(path: Self.buildEarBezierPath(scale: 0.62, flipX: s < 0), extrusionDepth: 0.004)
            innerShape.materials = [innerEarMat]
            let inner = SCNNode(geometry: innerShape)
            inner.position = SCNVector3(s * 0.008, 0.035, 0.010)
            pivot.addChildNode(inner)

            headBone.addChildNode(pivot)
        }

        // SDF Almond Feline Eyes attached to headBone (world y = 1.86 + 0.08 = 1.94)
        for (mat, s) in [(eyeMatL, Float(-1.0)), (eyeMatR, Float(1.0))] {
            mat.lightingModel = .constant
            mat.diffuse.contents = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.999)
            mat.transparency = 0.999
            mat.transparencyMode = .aOne
            mat.blendMode = .alpha
            mat.writesToDepthBuffer = false
            mat.readsFromDepthBuffer = true
            mat.shaderModifiers = [.fragment: Self.eyeFragmentShaderModifier]
            mat.setValue(NSNumber(value: s), forKey: "uSide")
            mat.setValue(NSNumber(value: Float(0.0)), forKey: "uPupilX")
            mat.setValue(NSNumber(value: Float(0.0)), forKey: "uPupilY")
            mat.setValue(NSNumber(value: Float(0.2)), forKey: "uPupilRound")
            mat.setValue(NSNumber(value: Float(1.0)), forKey: "uOpen")
            mat.setValue(NSNumber(value: Float(0.0)), forKey: "uSquint")
            mat.setValue(NSNumber(value: Float(0.0)), forKey: "uSleep")
            mat.setValue(NSNumber(value: Float(0.0)), forKey: "uWide")

            let eyeGeo = Self.buildConformedEyePatchGeometry(side: s)
            eyeGeo.materials = [mat]
            let node = SCNNode(geometry: eyeGeo)
            node.renderingOrder = 3
            headBone.addChildNode(node)
        }

        // Surface-conformed understated tiny nose attached to headBone
        noseMat.lightingModel = .constant
        noseMat.diffuse.contents = CatTextureGenerator.nsColor("#e58d9b")
        noseMat.isDoubleSided = true
        let noseGeo = Self.buildConformedNoseGeometry()
        noseGeo.materials = [noseMat]
        noseNode.geometry = noseGeo
        noseNode.renderingOrder = 4
        headBone.addChildNode(noseNode)

        // Surface-conformed startled 'o' mouth
        mouthMat.lightingModel = .constant
        mouthMat.diffuse.contents = CatTextureGenerator.nsColor("#8c3f4a")
        let mouthGeo = Self.buildConformedOvalPatch(centerAng: 0, centerWorldY: 1.72, angRx: 0.072, yRy: 0.048, outOffset: 0.006, segs: 16)
        mouthGeo.materials = [mouthMat]
        mouthNode.geometry = mouthGeo
        mouthNode.isHidden = true
        mouthNode.renderingOrder = 4
        headBone.addChildNode(mouthNode)

        // Surface-conformed subtle cheek blush
        blushMat.lightingModel = .constant
        blushMat.diffuse.contents = CatTextureGenerator.nsColor("#ff8fa3", alpha: 0.0)
        blushMat.writesToDepthBuffer = false
        for s in [-1.0, 1.0] as [Float] {
            let blushGeo = Self.buildConformedOvalPatch(centerAng: s * 0.70, centerWorldY: 1.80, angRx: 0.22, yRy: 0.064, outOffset: 0.005, segs: 18)
            blushGeo.materials = [blushMat]
            let b = SCNNode(geometry: blushGeo)
            b.renderingOrder = 2
            headBone.addChildNode(b)
        }

        // 3 ultra-fine hairline editorial whiskers per side rooted directly on the cheek surface
        whiskerMat.lightingModel = .constant
        whiskerMat.diffuse.contents = CatTextureGenerator.nsColor("#f3eee6")
        let whiskerSpecs: [(Float, Float, Float, Float)] = [
            (0.012, 0.036, 0.02, 0.34),
            (-0.032, -0.005, 0.01, 0.37),
            (-0.076, -0.055, -0.02, 0.31),
        ]
        for s in [-1.0, 1.0] as [Float] {
            for (yOff, dy, dz, len) in whiskerSpecs {
                let p0 = Self.headSurfacePoint(ang: s * 0.48, worldY: 1.805 + yOff, outOffset: 0.004)
                let p1 = SIMD3<Float>(p0.x + s * len * 0.55, p0.y + dy * 0.4, p0.z + dz)
                let p2 = SIMD3<Float>(p0.x + s * len, p0.y + dy, p0.z - 0.05 + dz)
                let pts = (0...10).map { i -> SIMD3<Float> in
                    let t = Float(i) / 10.0
                    let u = 1.0 - t
                    return u * u * p0 + 2 * u * t * p1 + t * t * p2
                }
                let wGeo = Self.buildTubeGeometry(points: pts, radialSegs: 4) { _ in 0.0034 }
                wGeo.materials = [whiskerMat]
                headBone.addChildNode(SCNNode(geometry: wGeo))
            }
        }

        // Always-solid 2-Bone Anatomical Forelegs + Bold Tapered Hand-Inked Fur Outlines + Opaque-Rimmed Paws
        armMat.lightingModel = .constant
        creaseMat.lightingModel = .constant
        creaseMat.diffuse.contents = CatTextureGenerator.nsColor("#5c4d43")
        rootNode.addChildNode(armNodeL)
        rootNode.addChildNode(armNodeR)
        for cn in [creaseOuterL, creaseInnerL, creaseOuterR, creaseInnerR] {
            cn.renderingOrder = 2
            rootNode.addChildNode(cn)
        }

        for pn in [pawNodeL, pawNodeR] {
            let sph = SCNSphere(radius: 0.120)
            sph.segmentCount = 22
            sph.materials = [pawMat]
            let pMesh = SCNNode(geometry: sph)
            pMesh.scale = SCNVector3(1.12, 0.60, 1.05)
            pn.addChildNode(pMesh)

            let sphR = SCNSphere(radius: 0.120)
            sphR.segmentCount = 22
            sphR.materials = [pawRimMat]
            let pRim = SCNNode(geometry: sphR)
            pRim.scale = SCNVector3(1.12 * 1.08, 0.60 * 1.08, 1.05 * 1.08)
            pn.addChildNode(pRim)

            rootNode.addChildNode(pn)
        }

        // Pure flat unlit Continuous 3D Tail + Tip
        tailMat.lightingModel = .constant
        tailTipMat.lightingModel = .constant
        rootNode.addChildNode(tailNode)
        let tipSph = SCNSphere(radius: 0.072)
        tipSph.segmentCount = 12
        tipSph.materials = [tailTipMat]
        tailTipNode.geometry = tipSph
        rootNode.addChildNode(tailTipNode)
    }

    // MARK: - Coat & Theme updates

    private func updateCoatIfNeeded(_ coatIn: Coat) {
        let coat = Coats.resolve(coatIn)
        if coat == currentCoat { return }
        currentCoat = coat

        catMat.diffuse.contents = CatTextureGenerator.unifiedCatTexture(for: coat)
        armMat.diffuse.contents = CatTextureGenerator.armTexture(for: coat)
        tailMat.diffuse.contents = CatTextureGenerator.tailTexture(for: coat)

        let tailTipHex: String
        if let belly = coat.belly, coat.id == "tuxedo" {
            tailTipHex = belly
        } else if let points = coat.points {
            tailTipHex = points
        } else if let patches = coat.patches, coat.id != "tortie" {
            tailTipHex = patches.1
        } else {
            tailTipHex = coat.base
        }
        tailTipMat.diffuse.contents = CatTextureGenerator.nsColor(tailTipHex)
        pawMat.diffuse.contents = CatTextureGenerator.nsColor(coat.socks)
        pawRimMat.diffuse.contents = CatTextureGenerator.nsColor(CatTextureGenerator.pawOutlineColor(coat))
        creaseMat.diffuse.contents = CatTextureGenerator.nsColor(CatTextureGenerator.furCrease(coat))

        var earLCol = coat.points ?? coat.base
        var earRCol = coat.points ?? coat.base
        if let patches = coat.patches, coat.id == "calico" {
            earLCol = patches.0
            earRCol = patches.1
        } else if let patches = coat.patches, coat.id == "tortie" {
            earLCol = patches.0
            earRCol = coat.base
        }
        earMatL.diffuse.contents = CatTextureGenerator.nsColor(earLCol)
        earMatR.diffuse.contents = CatTextureGenerator.nsColor(earRCol)

        let innerHex = coat.points != nil ? ColorUtils.mix(coat.innerEar, coat.points!, 0.3) : coat.innerEar
        innerEarMat.diffuse.contents = CatTextureGenerator.nsColor(innerHex)
        noseMat.diffuse.contents = CatTextureGenerator.nsColor(coat.nose)
        whiskerMat.diffuse.contents = CatTextureGenerator.nsColor(coat.whisker)

        let dark = ColorUtils.luminance(coat.base) < 0.05
        let lidHex = coat.points != nil ? ColorUtils.mix(coat.base, coat.points!, 0.55) : coat.base
        let faceInkHex = dark ? "#e9e2d8" : ((coat.points != nil && ColorUtils.luminance(coat.points!) < 0.08) ? "#efe6d8" : coat.ink)

        for (mat, eyeHex) in [(eyeMatL, coat.eyesLR.0), (eyeMatR, coat.eyesLR.1)] {
            mat.setValue(NSValue(scnVector3: Self.vec3(eyeHex)), forKey: "uIris")
            mat.setValue(NSValue(scnVector3: Self.vec3(lidHex)), forKey: "uLid")
            mat.setValue(NSValue(scnVector3: Self.vec3(faceInkHex)), forKey: "uInk")
        }
    }

    private func updateThemeIfNeeded(_ theme: DeskTheme) {
        if theme == currentTheme { return }
        currentTheme = theme

        matMaterial.diffuse.contents = CatTextureGenerator.matTexture(for: theme)
        kbCaseMat.diffuse.contents = CatTextureGenerator.nsColor(theme.caseColor)
        kbCaseSideMat.diffuse.contents = CatTextureGenerator.nsColor(theme.caseSide)
        mouseTopMat.diffuse.contents = CatTextureGenerator.nsColor(theme.mouse)
        mouseSideMat.diffuse.contents = CatTextureGenerator.nsColor(theme.mouseSide)

        for (id, var entry) in keyEntries {
            let baseHex = entry.role == 2 ? theme.keyAccent : (entry.role == 1 ? theme.keyMod : theme.key)
            entry.baseHex = baseHex
            entry.topMat.diffuse.contents = CatTextureGenerator.nsColor(baseHex)
            entry.sideMat.diffuse.contents = CatTextureGenerator.nsColor(theme.keyLip)
            keyEntries[id] = entry
        }
    }

    // MARK: - Per-frame pose update (Skeleton -> LBS Skinning -> 2-Bone IK -> Tail -> Desk)

    func apply(pose: Pose, coat coatIn: Coat, theme: DeskTheme, options: RenderOptions) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer { SCNTransaction.commit() }

        updateCoatIfNeeded(coatIn)
        updateThemeIfNeeded(theme)

        matNode.isHidden = !options.showMat
        matShadowNode.isHidden = !options.showMat
        kbGroup.isHidden = !options.showKeyboard
        mouseGroup.isHidden = !options.showMouse
        tailNode.isHidden = !options.showTail
        tailTipNode.isHidden = !options.showTail
        scene.background.contents = options.greenScreen
            ? CatTextureGenerator.nsColor("#00b140")
            : NSColor.clear

        let mir = pose.mirrored
        let ms: Double = mir ? -1.0 : 1.0
        let catBaseX = (mir ? -Self.catX : Self.catX) * 0.84

        // 1. Dynamic torso compression (sitting/sleep) vs anatomical torso lean & extension to reach with FIXED-LENGTH arms!
        // Note: tucking paws inward/back (pawTuck in daydream/sleep: y < pawRest.y) is NEVER an active reach!
        let restShiftX = pose.bodyX * 0.25
        func activePawDist(_ paw: PawPose, _ rest: Point2D) -> Double {
            let dx = max(0.0, abs(paw.x - (rest.x + restShiftX)) - 10.0)
            let dy = max(0.0, paw.y - (rest.y + 2.0))
            return hypot(dx, dy)
        }
        let lDist = activePawDist(pose.paws.L, Geometry.pawRest.L)
        let rDist = activePawDist(pose.paws.R, Geometry.pawRest.R)
        let reachL = Self.clamp(lDist / 30.0, 0, 1)
        let reachR = Self.clamp(rDist / 30.0, 0, 1)
        let reachExtend = Self.clamp(max(lDist, rDist) / 72.0, 0, 1)

        // Balanced ~30° natural torso lean toward the mouse / far targets (tall & graceful, NOT hunched over!)
        func mouseTuck(_ x: Double) -> Double {
            Double(Self.smoothstep(340.0, 366.0, Float(x))) * (-ms * 0.04)
        }
        let pxL = Double(Self.deskX(pose.paws.L.x, mirrored: mir)) + mouseTuck(pose.paws.L.x)
        let pxR = Double(Self.deskX(pose.paws.R.x, mirrored: mir)) + mouseTuck(pose.paws.R.x)
        let pullL = (pxL - (catBaseX - 0.22 * ms)) * reachL
        let pullR = (pxR - (catBaseX + 0.22 * ms)) * reachR
        let mousePullR = Double(Self.smoothstep(340.0, 366.0, Float(pose.paws.R.x))) * reachR * (1.0 - reachL * 0.65) * (ms * 0.18)
        let mousePullL = Double(Self.smoothstep(340.0, 366.0, Float(pose.paws.L.x))) * reachL * (1.0 - reachR * 0.65) * (ms * 0.18)
        let reachLeanX = Self.clamp((pullL + pullR) * 0.60 + mousePullR + mousePullL, -0.74, 0.74)
        let reachLeanFwd = Self.clamp(max(reachL, reachR) * 0.16 + abs(reachLeanX) * 0.24 + (reachL * reachR) * 0.14, 0, 0.34)

        let lReach = pose.paws.L.x - Geometry.pawRest.L.x
        let rReach = pose.paws.R.x - Geometry.pawRest.R.x
        let reachTwist = Self.clamp((rReach + lReach) / 280.0, -0.22, 0.22)

        let b = pose.breath * pose.breathAmp
        let sitCompress = Self.lerp(-0.035, 0.045, reachExtend)
        let st = pose.bodyStretch + sitCompress
        let jolt = pose.bodyJolt * 0.038
        let sx = 1.0 - b * 0.28 - st * 0.22 + jolt * 0.36
        let sy = 1.0 + b + st - jolt

        // Cat SITS FIRMLY PLANTED in place on the desk (pelvis & hind paws NEVER float left/right!)
        catRoot.position = SCNVector3(CGFloat(catBaseX), 0, CGFloat(Self.catZ))

        let leanSide = Self.clamp(reachLeanX + ms * (pose.bodyX / 165.0) + ms * pose.bodyTilt * 0.30, -0.76, 0.76)
        let absLean = abs(leanSide)
        pelvisBone.position = SCNVector3(0, CGFloat(Double(Self.boneY[0]) - max(0.0, pose.bodyY / 280.0)), 0)
        pelvisBone.scale = SCNVector3(CGFloat(sx), CGFloat(sy), CGFloat(1.0 - b * 0.16))
        pelvisBone.eulerAngles = SCNVector3(0, CGFloat(ms * reachTwist * 0.08), 0)

        spineBone.position = SCNVector3(CGFloat(leanSide * 0.14), CGFloat(Double(Self.boneY[1] - Self.boneY[0]) - absLean * 0.02), CGFloat(reachLeanFwd * 0.06))
        spineBone.eulerAngles = SCNVector3(
            CGFloat(pose.headPitch * 0.05 + jolt * 0.16 + reachLeanFwd * 0.45 + max(0.0, pose.bodyY / 160.0)),
            CGFloat(ms * (reachTwist * 0.26 + pose.headYaw * 0.05)),
            CGFloat(-leanSide * 0.36)
        )

        chestBone.position = SCNVector3(
            CGFloat(leanSide * 0.15),
            CGFloat(Double(Self.boneY[2] - Self.boneY[1]) - max(0.0, pose.bodyY / 170.0) - absLean * 0.02 + reachExtend * 0.02),
            CGFloat(reachLeanFwd * 0.16)
        )
        chestBone.eulerAngles = SCNVector3(
            CGFloat(pose.headPitch * 0.08 + jolt * 0.20 + reachLeanFwd * 0.40),
            CGFloat(ms * (reachTwist * 0.24 + pose.headYaw * 0.08)),
            CGFloat(-leanSide * 0.34)
        )

        let clampedYaw = Self.clamp(pose.headYaw, -0.80, 0.80)
        neckBone.position = SCNVector3(
            CGFloat(ms * (pose.headX / 320.0)),
            CGFloat(Double(Self.boneY[3] - Self.boneY[2]) - (pose.headY / 190.0) - jolt * 0.16),
            CGFloat(max(0.0, pose.headPitch) * 0.025)
        )
        neckBone.eulerAngles = SCNVector3(
            CGFloat(pose.headPitch * 0.18 + jolt * 0.28 - reachLeanFwd * 0.34),
            CGFloat(ms * clampedYaw * 0.14),
            CGFloat(-ms * pose.headTilt * 0.34 + leanSide * 0.28)
        )

        headBone.position = SCNVector3(0, CGFloat(Self.boneY[4] - Self.boneY[3]), 0)
        headBone.eulerAngles = SCNVector3(
            CGFloat(pose.headPitch * 0.25 + jolt * 0.42 - reachLeanFwd * 0.30),
            CGFloat(ms * clampedYaw * 0.20),
            CGFloat(-ms * pose.headTilt * 0.46 + leanSide * 0.24)
        )

        // 2. Deform the unified continuous cat mesh with exact 5-bone Linear Blend Skinning!
        updateUnifiedSkinnedGeometry()

        // 3. Ears (subtle elastic bounce with head shake on key taps)
        let earLVal = mir ? pose.earR : pose.earL
        let earRVal = mir ? pose.earL : pose.earR
        earPivotL.eulerAngles = SCNVector3(CGFloat(earLVal * 0.35 + jolt * 0.18), 0, CGFloat(0.12 + earLVal * 0.85 + jolt * 0.22))
        earPivotR.eulerAngles = SCNVector3(CGFloat(earRVal * 0.35 + jolt * 0.18), 0, CGFloat(-0.12 - earRVal * 0.85 - jolt * 0.22))

        // 4. Eyes, blush, mouth
        let eyeSleep: Float = pose.eyeMode == .sleep ? 1.0 : 0.0
        let eyeWide: Float = pose.eyeMode == .wide ? 1.0 : 0.0
        let eyeSquint = Float(pose.eyeSquint)
        for mat in [eyeMatL, eyeMatR] {
            mat.setValue(NSNumber(value: Float(ms * pose.pupilX)), forKey: "uPupilX")
            mat.setValue(NSNumber(value: Float(pose.pupilY)), forKey: "uPupilY")
            mat.setValue(NSNumber(value: Float(pose.pupilRound)), forKey: "uPupilRound")
            mat.setValue(NSNumber(value: Float(pose.eyeOpen)), forKey: "uOpen")
            mat.setValue(NSNumber(value: eyeSquint), forKey: "uSquint")
            mat.setValue(NSNumber(value: eyeSleep), forKey: "uSleep")
            mat.setValue(NSNumber(value: eyeWide), forKey: "uWide")
        }

        let dark = (currentCoat.map { ColorUtils.luminance($0.base) < 0.05 }) ?? false
        let blushHex = dark ? "#ff9db5" : "#ff8fa3"
        let blushAlpha = CGFloat(pose.blush * (dark ? 0.45 : 0.85))
        blushMat.diffuse.contents = CatTextureGenerator.nsColor(blushHex, alpha: blushAlpha)
        mouthNode.isHidden = (pose.mouth != .o)

        // 5. Fixed-Length 2-Bone Anatomical Forelegs (widening into torso + real elbow bend + soft grayish fur outline!)
        let camPos = SIMD3<Float>(Float(cameraNode.position.x), Float(cameraNode.position.y), Float(cameraNode.position.z))
        let armConfigs: [(PawSide, SCNNode, SCNNode, SCNNode, SCNNode)] = [
            (.L, armNodeL, creaseOuterL, creaseInnerL, pawNodeL),
            (.R, armNodeR, creaseOuterR, creaseInnerR, pawNodeR),
        ]
        let maxLegLen: Float = 1.08
        for (side, armNode, cOuter, cInner, pawNode) in armConfigs {
            let s: Double = (side == .L ? -1.0 : 1.0) * ms
            let paw = side == .L ? pose.paws.L : pose.paws.R

            let reachAmt = side == .L ? reachL : reachR
            // Direct chest-ready retraction & smash-from-chest: retracts IMMEDIATELY to chest on keyUp and smashes straight down from chest on keyDown!
            let readyAmt = Float(Self.clamp(paw.ready, 0, 1))
            let restBlend = Float(1.0 - Double(Self.smoothstep(0.02, 0.22, Float(reachAmt)))) * (1.0 - readyAmt)

            let restPx = catBaseX + s * 0.165
            let xBlend = Double(Self.smoothstep(0.0, 0.55, Float(reachAmt)))
            var px = Float(Self.lerp(restPx, Double(Self.deskX(paw.x, mirrored: mir)) + mouseTuck(paw.x), xBlend))
            let zBlend = Double(Self.smoothstep(0.0, 0.65, Float(reachAmt)))
            var pz = Float(Self.lerp(Self.catZ + 0.52, Double(Self.deskZ(paw.y)), zBlend))
            var py = Float(Self.lerp(0.094, 0.165, reachAmt) + paw.lift * 0.16 - paw.press * 0.036)

            if readyAmt > 0.005 {
                let readyW = chestBone.convertPosition(SCNVector3(CGFloat(s * 0.22), -0.34, 0.48), to: rootNode)
                px = Float(Self.lerp(Double(px), Double(readyW.x), Double(readyAmt)))
                py = Float(Self.lerp(Double(py), Double(readyW.y), Double(readyAmt)))
                pz = Float(Self.lerp(Double(pz), Double(readyW.z), Double(readyAmt)))
            }

            let clavProtract = Self.clamp((Double(px) - (catBaseX + s * 0.25)) * 0.08, -0.05, 0.07) * reachAmt * (1.0 - Double(readyAmt))
            let shLocal = SCNVector3(
                CGFloat(s * 0.25 + clavProtract * ms),
                -0.02,
                CGFloat(0.17 + reachAmt * (1.0 - Double(readyAmt)) * 0.05)
            )
            let shW = chestBone.convertPosition(shLocal, to: rootNode)
            let sh = SIMD3<Float>(Float(shW.x), Float(shW.y), Float(shW.z))

            // STRICT FIXED MAXIMUM LEG LENGTH: cat LEANS torso ~45° to reach mouse/keys — paws NEVER grow longer than maxLegLen!
            var pawPos = SIMD3<Float>(px, py, pz)
            if reachAmt > 0.04 && readyAmt < 0.85 {
                let rawVec = pawPos - sh
                let rawDist = simd_length(rawVec)
                if rawDist > maxLegLen {
                    pawPos = sh + rawVec * (maxLegLen / rawDist)
                    if pawPos.y < 0.085 {
                        pawPos.y = 0.085
                        let v2 = pawPos - sh
                        let d2 = simd_length(v2)
                        if d2 > maxLegLen {
                            let dy = pawPos.y - sh.y
                            let maxHoriz = sqrt(max(0.01, maxLegLen * maxLegLen - dy * dy))
                            let horiz = max(1e-5, hypot(v2.x, v2.z))
                            pawPos.x = sh.x + (v2.x / horiz) * maxHoriz
                            pawPos.z = sh.z + (v2.z / horiz) * maxHoriz
                        }
                    }
                }
            }

            // Wrist locks DEEP INSIDE solid paw sphere (ZERO detached fists!)
            let wrist = SIMD3<Float>(pawPos.x, pawPos.y + 0.008, pawPos.z - 0.010)

            // Clean, straight downward feline smash leg (NO bowed-out crab/human elbows!)
            let smashMid = SIMD3<Float>(
                sh.x + (wrist.x - sh.x) * 0.48 + Float(s * 0.022 * reachAmt),
                sh.y + (wrist.y - sh.y) * 0.46 + 0.03 + Float(paw.lift * 0.11),
                sh.z + (wrist.z - sh.z) * 0.50 + 0.06 + Float(reachAmt * 0.03)
            )

            // Chest-ready tucked curve (upper arm cleanly inside chest with only the cute hovering paw emerging!)
            let readyShScn = chestBone.convertPosition(SCNVector3(CGFloat(s * 0.18), -0.06, 0.10), to: rootNode)
            let readySh = SIMD3<Float>(Float(readyShScn.x), Float(readyShScn.y), Float(readyShScn.z))
            let readyMid = SIMD3<Float>(
                readySh.x + (wrist.x - readySh.x) * 0.52,
                readySh.y + (wrist.y - readySh.y) * 0.52 - 0.04,
                readySh.z + (wrist.z - readySh.z) * 0.52 + 0.04
            )

            // Resting arm stays smoothly tucked INSIDE the torso up top (ZERO horizontal cut-off step on Tuxedo or any coat!)
            let restShScn = chestBone.convertPosition(SCNVector3(CGFloat(s * 0.16), -0.10, 0.04), to: rootNode)
            let restSh = SIMD3<Float>(Float(restShScn.x), Float(restShScn.y), Float(restShScn.z))
            let restMid = SIMD3<Float>(
                restSh.x + (wrist.x - restSh.x) * 0.55,
                restSh.y + (wrist.y - restSh.y) * 0.52 - 0.05,
                restSh.z + (wrist.z - restSh.z) * 0.55 + 0.04
            )

            func evalArm(_ t: Float) -> SIMD3<Float> {
                let u = 1.0 - t
                var pt = u * u * sh + 2.0 * u * t * smashMid + t * t * wrist
                if readyAmt > 0.001 {
                    let readyPt = u * u * readySh + 2.0 * u * t * readyMid + t * t * wrist
                    pt = pt + (readyPt - pt) * readyAmt
                }
                if restBlend > 0.001 {
                    let restPt = u * u * restSh + 2.0 * u * t * restMid + t * t * wrist
                    pt = pt + (restPt - pt) * restBlend
                }
                return pt
            }

            let tuckBlend = Self.clampF(restBlend + readyAmt, 0, 1)
            let activeRad: (Float) -> Float = { t in
                let a = Self.armRadius(t)
                let r = Self.restArmRadius(t)
                return a + (r - a) * tuckBlend
            }
            armNode.isHidden = false
            let segs = 20
            let pts = (0...segs).map { evalArm(Float($0) / Float(segs)) }
            let armGeo = Self.buildTubeGeometry(points: pts, radialSegs: 14, radiusFn: activeRad)
            armGeo.materials = [armMat]
            armNode.geometry = armGeo

            // Tapered hand-inked fur outlines: hug torso-surface legs at rest, delicate hover crease at chest-ready, smash-leg edges when active!
            cOuter.isHidden = false
            cInner.isHidden = false
            let tStartCrease = 0.18 + (0.56 - 0.18) * readyAmt
            for (cNode, edgeSign) in [(cOuter, Float(1.0)), (cInner, Float(-1.0))] {
                let isOuter = (Double(edgeSign) * s) < 0.0
                let cSegs = 18
                var cPts: [SIMD3<Float>] = []
                cPts.reserveCapacity(cSegs + 1)
                for i in 0...cSegs {
                    let tNorm = Float(i) / Float(cSegs)
                    let t = tStartCrease + (0.97 - tStartCrease) * tNorm
                    let p = evalArm(t)
                    var tang = evalArm(min(1.0, t + 0.02)) - evalArm(max(0.0, t - 0.02))
                    tang = simd_length_squared(tang) < 1e-8 ? SIMD3<Float>(0, -1, 0) : simd_normalize(tang)
                    let camDir = simd_normalize(camPos - p)
                    var sideV = simd_cross(tang, camDir)
                    sideV = simd_length_squared(sideV) < 1e-6 ? SIMD3<Float>(1, 0, 0) : simd_normalize(sideV)
                    let rEdge = activeRad(t) + 0.002
                    var pt = p + sideV * (edgeSign * rEdge) + camDir * 0.022

                    if restBlend > 0.001 {
                        let yWorld: Float = 1.00 + (0.11 - 1.00) * tNorm
                        let om = max(0.0, 1.0 - tNorm)
                        let xLocal: Float = isOuter
                            ? Float(s) * (0.245 + 0.115 * pow(om, 1.35))
                            : Float(s) * (0.078 - 0.036 * pow(om, 1.25))
                        let (_, rx, rz, zo) = Self.sampleProfileAtY(yWorld)
                        let ratio = Self.clampF(xLocal / max(0.05, rx), -0.94, 0.94)
                        let zLocal = zo + rz * sqrt(max(0.05, 1.0 - ratio * ratio)) + 0.016

                        let pelvW = pelvisBone.convertPosition(SCNVector3(CGFloat(xLocal), CGFloat(yWorld - Self.boneY[0]), CGFloat(zLocal)), to: rootNode)
                        let chestW = chestBone.convertPosition(SCNVector3(CGFloat(xLocal), CGFloat(yWorld - Self.boneY[2]), CGFloat(zLocal)), to: rootNode)
                        let uBone = Self.smoothstep(0.14, 0.96, yWorld)
                        let pV = SIMD3<Float>(Float(pelvW.x), Float(pelvW.y), Float(pelvW.z))
                        let cV = SIMD3<Float>(Float(chestW.x), Float(chestW.y), Float(chestW.z))
                        let restPt = pV + (cV - pV) * uBone
                        pt = pt + (restPt - pt) * restBlend
                    }
                    cPts.append(pt)
                }
                let cGeo = Self.buildTubeGeometry(points: cPts, radialSegs: 5) { tNorm in
                    0.0102 * pow(tNorm, 0.90) * (1.0 - 0.04 * tNorm)
                }
                cGeo.materials = [creaseMat]
                cNode.geometry = cGeo
            }

            // Tactile paw smash squash on impact + cute slight upward tilt when hovering at chest!
            let sxPaw = CGFloat(1.0 + paw.press * 0.08 + paw.lift * 0.03)
            let syPaw = CGFloat(1.0 - paw.press * 0.22 + paw.lift * 0.06)
            pawNode.position = SCNVector3(CGFloat(pawPos.x), CGFloat(pawPos.y), CGFloat(pawPos.z))
            pawNode.scale = SCNVector3(sxPaw, syPaw, sxPaw)
            pawNode.eulerAngles = SCNVector3(CGFloat(paw.lift * 0.26 - paw.press * 0.10 + Double(readyAmt) * 0.30), 0, CGFloat(-s * Double(readyAmt) * 0.10))
        }

        // 6. Continuous 3D Tail rooted cleanly inside the rounded pelvisBone haunch
        if options.showTail {
            let tbW = pelvisBone.convertPosition(SCNVector3(CGFloat(-0.50 * ms), 0.24, -0.24), to: rootNode)
            let d = Self.clamp(pose.tail.down, 0, 1)
            let e = pose.tail.energy
            let alertLift = max(0.0, -pose.headPitch) * 0.14

            let nPts = 14
            var pts: [SIMD3<Float>] = [SIMD3<Float>(Float(tbW.x), Float(tbW.y), Float(tbW.z))]
            var x = Double(tbW.x), y = Double(tbW.y), z = Double(tbW.z)
            var ang = Self.lerp(Double.pi * 0.94 + alertLift, Double.pi * 0.72, d)
            let segLen = 0.092
            for i in 0..<nPts {
                let curve = i < 6 ? Self.lerp(0.095, 0.06, d) : Self.lerp(0.14, 0.155, d)
                let sway = sin(pose.tail.phase - Double(i) * 0.45) * Self.lerp(0.088, 0.028, d) * e * (0.35 + Double(i) / Double(nPts))
                ang += curve + sway
                x += ms * cos(ang) * segLen
                y = max(0.075, y - sin(ang) * segLen * Self.lerp(1.0, 0.35, d))
                z += Self.lerp(0.014, 0.055, d) * (Double(i) / Double(nPts))
                pts.append(SIMD3<Float>(Float(x), Float(y), Float(z)))
            }
            let tailGeo = Self.buildTubeGeometry(points: pts, radialSegs: 12) { t in
                Float(Self.lerp(0.095, 0.072, Double(t)))
            }
            tailGeo.materials = [tailMat]
            tailNode.geometry = tailGeo
            if let last = pts.last {
                tailTipNode.position = SCNVector3(CGFloat(last.x), CGFloat(last.y), CGFloat(last.z))
            }
        }

        // 7. Keyboard case (tactile keystroke shake/rock!) + 67 sinking/lit 3D keycaps
        kbGroup.position = SCNVector3(0, CGFloat(-pose.kbShakeY * 0.042), 0)
        kbGroup.eulerAngles = SCNVector3(CGFloat(pose.kbShakeY * 0.036), 0, CGFloat(-ms * pose.kbTiltZ * 0.042))
        let kbX = CGFloat(catBaseX)
        kbCaseNode.position.x = kbX
        kbRimNode.position.x = kbX
        for (id, entry) in keyEntries {
            let k = Geometry.keyRect(entry.key, mirrored: mir)
            let lit = pose.keys[id] ?? 0.0
            entry.node.position = SCNVector3(
                Self.deskX(k.cx, mirrored: mir),
                entry.baseY - CGFloat(min(1.0, lit * 1.3) * 0.026),
                Self.deskZ(k.cy)
            )
            let hex = lit > 0.005 ? ColorUtils.mix(entry.baseHex, theme.keyLit, min(1.0, lit)) : entry.baseHex
            entry.topMat.diffuse.contents = CatTextureGenerator.nsColor(hex)
        }

        // 8. 3D Mouse (clean crisp gap next to keyboard edge!) + rotating scroll wheel
        let m = pose.mouse
        mouseGroup.position = SCNVector3(
            Self.deskX(Geometry.mouse.x + m.dx, mirrored: mir) - CGFloat(ms * 0.04),
            0,
            Self.deskZ(Geometry.mouse.y + m.dy)
        )
        let leftLit = mir ? m.right : m.left
        let rightLit = mir ? m.left : m.right
        mouseBtnLMat.diffuse.contents = CatTextureGenerator.nsColor(theme.mouseLit, alpha: CGFloat(leftLit * 0.9))
        mouseBtnRMat.diffuse.contents = CatTextureGenerator.nsColor(theme.mouseLit, alpha: CGFloat(rightLit * 0.9))
        wheelGroup.eulerAngles = SCNVector3(CGFloat(m.wheel * 2.2), 0, 0)
        let wheelHex = m.middle > 0.01 ? ColorUtils.mix("#5b5350", theme.mouseLit, m.middle) : "#5b5350"
        wheelMat.diffuse.contents = CatTextureGenerator.nsColor(wheelHex)
    }

    // MARK: - Fast 5-Bone Linear Blend Skinning (LBS)

    private func updateUnifiedSkinnedGeometry() {
        let m0 = pelvisBone.simdTransform
        let m1 = m0 * spineBone.simdTransform
        let m2 = m1 * chestBone.simdTransform
        let m3 = m2 * neckBone.simdTransform
        let m4 = m3 * headBone.simdTransform

        let inv = unifiedRestMesh.invBindMatrices
        let skinMats: [simd_float4x4] = [
            m0 * inv[0],
            m1 * inv[1],
            m2 * inv[2],
            m3 * inv[3],
            m4 * inv[4],
        ]

        let restPos = unifiedRestMesh.restPositions
        let restNorm = unifiedRestMesh.restNormals
        let sIdx = unifiedRestMesh.skinIndices
        let sW = unifiedRestMesh.skinWeights
        let count = restPos.count

        var outPos = [SIMD3<Float>](repeating: .zero, count: count)
        var outNorm = [SIMD3<Float>](repeating: .zero, count: count)

        for i in 0..<count {
            let idx = sIdx[i]
            let w = sW[i]
            let p = SIMD4<Float>(restPos[i], 1.0)
            let n = SIMD4<Float>(restNorm[i], 0.0)

            var sp = SIMD4<Float>.zero
            var sn = SIMD4<Float>.zero
            if w.x > 0 {
                let M = skinMats[Int(idx.x)]
                sp += (M * p) * w.x
                sn += (M * n) * w.x
            }
            if w.y > 0 {
                let M = skinMats[Int(idx.y)]
                sp += (M * p) * w.y
                sn += (M * n) * w.y
            }
            if w.z > 0 {
                let M = skinMats[Int(idx.z)]
                sp += (M * p) * w.z
                sn += (M * n) * w.z
            }
            if w.w > 0 {
                let M = skinMats[Int(idx.w)]
                sp += (M * p) * w.w
                sn += (M * n) * w.w
            }
            outPos[i] = SIMD3<Float>(sp.x, sp.y, sp.z)
            let n3 = SIMD3<Float>(sn.x, sn.y, sn.z)
            outNorm[i] = simd_length_squared(n3) > 1e-8 ? simd_normalize(n3) : SIMD3<Float>(0, 0, 1)
        }

        let geo = Self.makeGeometry(
            vertices: outPos,
            normals: outNorm,
            uvs: unifiedRestMesh.uvs,
            indices: unifiedRestMesh.indices
        )
        geo.materials = [catMat]
        catSkinnedNode.geometry = geo
    }

    func projectedNoseScenePoint(in scnView: SCNView) -> CGPoint {
        let np = Self.headSurfacePoint(ang: 0, worldY: 1.805, outOffset: 0.01)
        let w = headBone.convertPosition(SCNVector3(CGFloat(np.x), CGFloat(np.y), CGFloat(np.z)), to: nil)
        let p = scnView.projectPoint(w)
        let bounds = scnView.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            return CGPoint(x: Geometry.cx, y: Geometry.cat.nose.y)
        }
        let sx = Double(p.x / bounds.width) * Geometry.scene.w
        let sy = Double(1.0 - p.y / bounds.height) * Geometry.scene.h
        return CGPoint(x: sx, y: sy)
    }

    func snapshot(
        size: CGSize,
        scale: CGFloat = 2.0,
        pose: Pose,
        coat: Coat,
        theme: DeskTheme,
        options: RenderOptions = RenderOptions()
    ) -> CGImage? {
        apply(pose: pose, coat: coat, theme: theme, options: options)
        guard let renderer = offscreenRenderer else { return nil }
        let pixelSize = CGSize(width: round(size.width * scale), height: round(size.height * scale))
        let img = renderer.snapshot(atTime: 0, with: pixelSize, antialiasingMode: .multisampling4X)
        var rect = CGRect(origin: .zero, size: pixelSize)
        return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    // MARK: - Unified Continuous Cat Mesh Builder

    private static func buildUnifiedRestMesh() -> UnifiedRestMesh {
        let ringCount = 44
        let radialSegs = 44
        var verts: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var skinIdx: [SIMD4<Int32>] = []
        var skinW: [SIMD4<Float>] = []
        var indices: [UInt32] = []

        verts.reserveCapacity((ringCount + 1) * (radialSegs + 1))
        uvs.reserveCapacity((ringCount + 1) * (radialSegs + 1))
        skinIdx.reserveCapacity((ringCount + 1) * (radialSegs + 1))
        skinW.reserveCapacity((ringCount + 1) * (radialSegs + 1))

        let sigmas: [Float] = [0.36, 0.42, 0.40, 0.28, 0.30]

        for r in 0...ringCount {
            let t = Float(r) / Float(ringCount)
            let (y, rx, rz, zo) = (r == 0) ? catProfile[0] : (r == ringCount ? catProfile[catProfile.count - 1] : sampleProfileT(t))

            var w: [Float] = [0, 0, 0, 0, 0]
            if y <= 0.10 {
                w[0] = 1
            } else if y >= 1.76 {
                w[4] = 1
            } else {
                for b in 0..<5 {
                    let dy = (y - boneY[b]) / sigmas[b]
                    w[b] = exp(-0.5 * dy * dy)
                }
                let baseLock = 1.0 - smoothstep(0.08, 0.26, y)
                let headLock = smoothstep(1.58, 1.76, y)
                for b in 0..<5 { w[b] *= (1.0 - baseLock) * (1.0 - headLock) }
                w[0] += baseLock
                w[4] += headLock
            }
            let sorted = w.enumerated().sorted { $0.element > $1.element }.prefix(4)
            let sum = sorted.reduce(Float(0)) { $0 + $1.element }
            let normSum = sum > 0 ? sum : 1.0
            let arr = Array(sorted)
            let si = SIMD4<Int32>(Int32(arr[0].offset), Int32(arr[1].offset), Int32(arr[2].offset), Int32(arr[3].offset))
            let sw = SIMD4<Float>(arr[0].element / normSum, arr[1].element / normSum, arr[2].element / normSum, arr[3].element / normSum)

            // SceneKit CGImage texcoord: v = 0 at crown top (y = 2.34), v = 1 at desk bottom (y = 0)
            let vUv = 1.0 - (y / catTotalH)
            for s in 0...radialSegs {
                let u = Float(s) / Float(radialSegs)
                let ang = (u - 0.5) * Float.pi * 2.0 // u = 0.5 -> +Z front center
                verts.append(SIMD3<Float>(rx * sin(ang), y, rz * cos(ang) + zo))
                uvs.append(SIMD2<Float>(u, vUv))
                skinIdx.append(si)
                skinW.append(sw)
            }
        }

        let stride = radialSegs + 1
        for r in 0..<ringCount {
            for s in 0..<radialSegs {
                let a = UInt32(r * stride + s)
                let b = UInt32((r + 1) * stride + s)
                let c = UInt32((r + 1) * stride + s + 1)
                let d = UInt32(r * stride + s + 1)
                indices.append(contentsOf: [a, d, b, b, d, c])
            }
        }

        // Compute smooth vertex normals in bind pose
        var normals = [SIMD3<Float>](repeating: .zero, count: verts.count)
        for i in Swift.stride(from: 0, to: indices.count, by: 3) {
            let i0 = Int(indices[i]), i1 = Int(indices[i + 1]), i2 = Int(indices[i + 2])
            let fn = simd_cross(verts[i1] - verts[i0], verts[i2] - verts[i0])
            normals[i0] += fn
            normals[i1] += fn
            normals[i2] += fn
        }
        for i in 0..<normals.count {
            normals[i] = simd_length_squared(normals[i]) > 1e-8 ? simd_normalize(normals[i]) : SIMD3<Float>(0, 1, 0)
        }

        let invBind = boneY.map { y -> simd_float4x4 in
            var m = matrix_identity_float4x4
            m.columns.3 = SIMD4<Float>(0, -y, 0, 1)
            return m
        }

        return UnifiedRestMesh(
            restPositions: verts,
            restNormals: normals,
            uvs: uvs,
            indices: indices,
            skinIndices: skinIdx,
            skinWeights: skinW,
            invBindMatrices: invBind
        )
    }

    // MARK: - Supporting 3D Geometry Builders

    private static func buildEarBezierPath(scale s: CGFloat, flipX: Bool) -> NSBezierPath {
        let f: CGFloat = flipX ? -1.0 : 1.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * s * f, y: y * s) }
        let p = NSBezierPath()
        p.flatness = 0.001
        p.move(to: pt(-0.20, -0.08))
        p.curve(to: pt(0.02, 0.37), controlPoint1: pt(-0.19, 0.14), controlPoint2: pt(-0.08, 0.36))
        p.curve(to: pt(0.20, -0.08), controlPoint1: pt(0.11, 0.36), controlPoint2: pt(0.19, 0.14))
        p.close()
        return p
    }

    private static func buildConformedEyePatchGeometry(side: Float) -> SCNGeometry {
        let segX = 12, segY = 10
        let centerAng = side * 0.425
        let centerWorldY: Float = 1.98
        let halfAng: Float = 0.340
        let halfY: Float = 0.175
        var verts: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        for j in 0...segY {
            let v = Float(j) / Float(segY) // SceneKit texcoord: v = 0 top, v = 1 bottom
            let worldY = centerWorldY + (0.5 - v) * 2.0 * halfY
            for i in 0...segX {
                let u = Float(i) / Float(segX)
                let ang = centerAng + (u - 0.5) * 2.0 * halfAng
                verts.append(headSurfacePoint(ang: ang, worldY: worldY, outOffset: 0.004))
                uvs.append(SIMD2<Float>(u, v))
            }
        }
        let stride = segX + 1
        for j in 0..<segY {
            for i in 0..<segX {
                let a = UInt32(j * stride + i)
                let b = UInt32((j + 1) * stride + i)
                let c = UInt32((j + 1) * stride + i + 1)
                let d = UInt32(j * stride + i + 1)
                indices.append(contentsOf: [a, b, d, b, c, d])
            }
        }
        return makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
    }

    private static func buildConformedOvalPatch(
        centerAng: Float,
        centerWorldY: Float,
        angRx: Float,
        yRy: Float,
        outOffset: Float,
        segs: Int
    ) -> SCNGeometry {
        var verts: [SIMD3<Float>] = [headSurfacePoint(ang: centerAng, worldY: centerWorldY, outOffset: outOffset)]
        var uvs: [SIMD2<Float>] = [SIMD2<Float>(0.5, 0.5)]
        var indices: [UInt32] = []
        for i in 0...segs {
            let a = (Float(i) / Float(segs)) * Float.pi * 2.0
            verts.append(headSurfacePoint(ang: centerAng + cos(a) * angRx, worldY: centerWorldY + sin(a) * yRy, outOffset: outOffset))
            uvs.append(SIMD2<Float>(0.5 + 0.5 * cos(a), 0.5 - 0.5 * sin(a)))
        }
        for i in 0..<segs {
            indices.append(contentsOf: [0, UInt32(i + 1), UInt32(i + 2)])
        }
        return makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
    }

    private static func buildConformedNoseGeometry() -> SCNGeometry {
        // Understated tiny rounded-triangle nose conformed directly onto muzzle surface
        let segs = 18
        let centerY: Float = 1.805
        var ring: [(Float, Float)] = []
        for i in 0..<segs {
            let t = Float(i) / Float(segs)
            let p: (Float, Float)
            if t < 1.0 / 3.0 {
                let u = t * 3.0
                let om = 1.0 - u
                let x = om * om * (-0.042) + 2 * om * u * 0.0 + u * u * 0.042
                let y = om * om * 0.019 + 2 * om * u * 0.032 + u * u * 0.019
                p = (x, y)
            } else if t < 2.0 / 3.0 {
                let u = (t - 1.0 / 3.0) * 3.0
                let om = 1.0 - u
                let x = om * om * 0.042 + 2 * om * u * 0.016 + u * u * 0.0
                let y = om * om * 0.019 + 2 * om * u * (-0.026) + u * u * (-0.026)
                p = (x, y)
            } else {
                let u = (t - 2.0 / 3.0) * 3.0
                let om = 1.0 - u
                let x = om * om * 0.0 + 2 * om * u * (-0.016) + u * u * (-0.042)
                let y = om * om * (-0.026) + 2 * om * u * (-0.026) + u * u * 0.019
                p = (x, y)
            }
            ring.append(p)
        }
        var verts: [SIMD3<Float>] = [headSurfacePoint(ang: 0, worldY: centerY + 0.002, outOffset: 0.007)]
        var uvs: [SIMD2<Float>] = [SIMD2<Float>(0.5, 0.5)]
        var indices: [UInt32] = []
        for (lx, ly) in ring {
            let wy = centerY + ly
            let (_, rx, _, _) = sampleProfileAtY(wy)
            let ang = asin(clampF(lx / max(0.1, rx), -0.95, 0.95))
            verts.append(headSurfacePoint(ang: ang, worldY: wy, outOffset: 0.007))
            uvs.append(SIMD2<Float>(0.5 + lx * 8.0, 0.5 - ly * 8.0))
        }
        for i in 0..<segs {
            let next = (i + 1) % segs
            indices.append(contentsOf: [0, UInt32(1 + next), UInt32(1 + i)])
        }
        return makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
    }

    private static func buildExtrudedRoundedMat(width w: Float, depth d: Float, height h: Float, radius r: Float) -> SCNGeometry {
        let hw = w / 2.0, hd = d / 2.0
        let rr = min(r, min(hw, hd))
        let cornerSegs = 8
        var ring: [SIMD2<Float>] = []
        let corners: [(Float, Float, Float)] = [
            (hw - rr, hd - rr, 0),
            (-hw + rr, hd - rr, Float.pi * 0.5),
            (-hw + rr, -hd + rr, Float.pi),
            (hw - rr, -hd + rr, Float.pi * 1.5),
        ]
        for (cx, cz, startA) in corners {
            for k in 0...cornerSegs {
                let a = startA + (Float(k) / Float(cornerSegs)) * (Float.pi * 0.5)
                ring.append(SIMD2<Float>(cx + cos(a) * rr, cz + sin(a) * rr))
            }
        }
        let n = ring.count
        var verts: [SIMD3<Float>] = [SIMD3<Float>(0, h * 0.5, 0)]
        var uvs: [SIMD2<Float>] = [SIMD2<Float>(0.5, 0.5)]
        var indices: [UInt32] = []
        for p in ring {
            verts.append(SIMD3<Float>(p.x, h * 0.5, p.y))
            uvs.append(SIMD2<Float>((p.x + hw) / w, (p.y + hd) / d))
        }
        for i in 0..<n {
            indices.append(contentsOf: [0, UInt32(1 + ((i + 1) % n)), UInt32(1 + i)])
        }
        let topBase = verts.count
        for p in ring { verts.append(SIMD3<Float>(p.x, h * 0.5, p.y)); uvs.append(SIMD2<Float>(0.02, 0.02)) }
        let botBase = verts.count
        for p in ring { verts.append(SIMD3<Float>(p.x, -h * 0.5, p.y)); uvs.append(SIMD2<Float>(0.02, 0.02)) }
        for i in 0..<n {
            let nxt = (i + 1) % n
            let a = UInt32(topBase + i), b = UInt32(topBase + nxt), c = UInt32(botBase + nxt), dd = UInt32(botBase + i)
            indices.append(contentsOf: [a, b, dd, b, c, dd])
        }
        return makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
    }

    private static func buildHemisphereGeometry(rx: CGFloat, ry: CGFloat, rz: CGFloat, radialSegs: Int, ringSegs: Int) -> SCNGeometry {
        var verts: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        let fx = Float(rx), fy = Float(ry), fz = Float(rz)
        for j in 0...ringSegs {
            let v = Float(j) / Float(ringSegs)
            let phi = v * (Float.pi * 0.5)
            for i in 0...radialSegs {
                let u = Float(i) / Float(radialSegs)
                let ang = u * Float.pi * 2.0
                verts.append(SIMD3<Float>(fx * sin(phi) * sin(ang), fy * cos(phi), fz * sin(phi) * cos(ang)))
                uvs.append(SIMD2<Float>(u, v))
            }
        }
        let stride = radialSegs + 1
        for j in 0..<ringSegs {
            for i in 0..<radialSegs {
                let a = UInt32(j * stride + i), b = UInt32((j + 1) * stride + i)
                let c = UInt32((j + 1) * stride + i + 1), d = UInt32(j * stride + i + 1)
                indices.append(contentsOf: [a, b, d, b, c, d])
            }
        }
        return makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
    }

    private static func buildMouseButtonPatch(rx: CGFloat, rz: CGFloat, left: Bool, material: SCNMaterial) -> SCNGeometry {
        let segs = 14
        let startA: Float = left ? Float.pi : Float.pi * 1.5
        let endA: Float = left ? Float.pi * 1.5 : Float.pi * 2.0
        var verts: [SIMD3<Float>] = [SIMD3<Float>(0, 0.015, 0)]
        var uvs: [SIMD2<Float>] = [SIMD2<Float>(0.5, 0.5)]
        var indices: [UInt32] = []
        for i in 0...segs {
            let t = Float(i) / Float(segs)
            let a = startA + (endA - startA) * t
            verts.append(SIMD3<Float>(Float(rx) * cos(a), -0.025, Float(rz) * sin(a)))
            uvs.append(SIMD2<Float>(t, 1.0))
        }
        for i in 0..<segs { indices.append(contentsOf: [0, UInt32(i + 2), UInt32(i + 1)]) }
        let geo = makeGeometry(vertices: verts, normals: nil, uvs: uvs, indices: indices)
        geo.materials = [material]
        return geo
    }

    private static func buildTubeGeometry(points: [SIMD3<Float>], radialSegs: Int, radiusFn: (Float) -> Float) -> SCNGeometry {
        let count = points.count
        guard count >= 2 else { return SCNGeometry() }
        var verts: [SIMD3<Float>] = []
        var norms: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        verts.reserveCapacity(count * (radialSegs + 1))
        norms.reserveCapacity(count * (radialSegs + 1))
        uvs.reserveCapacity(count * (radialSegs + 1))

        for i in 0..<count {
            let t = Float(i) / Float(count - 1)
            let p = points[i]
            let prevP = points[max(0, i - 1)]
            let nextP = points[min(count - 1, i + 1)]
            var tang = nextP - prevP
            tang = simd_length_squared(tang) < 1e-8 ? SIMD3<Float>(0, -1, 0) : simd_normalize(tang)

            let refUp = abs(tang.z) > 0.92 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 0, 1)
            let norm = simd_normalize(simd_cross(tang, refUp))
            let binorm = simd_normalize(simd_cross(tang, norm))
            let r = radiusFn(t)

            for j in 0...radialSegs {
                let v = Float(j) / Float(radialSegs)
                let ang = v * Float.pi * 2.0
                let n = norm * cos(ang) + binorm * sin(ang)
                verts.append(p + n * r)
                norms.append(n)
                uvs.append(SIMD2<Float>(t, v))
            }
        }
        let stride = radialSegs + 1
        for i in 0..<(count - 1) {
            for j in 0..<radialSegs {
                let a = UInt32(i * stride + j), b = UInt32((i + 1) * stride + j)
                let c = UInt32((i + 1) * stride + j + 1), d = UInt32(i * stride + j + 1)
                indices.append(contentsOf: [a, d, b, b, d, c])
            }
        }
        return makeGeometry(vertices: verts, normals: norms, uvs: uvs, indices: indices)
    }

    private static func makeGeometry(
        vertices: [SIMD3<Float>],
        normals: [SIMD3<Float>]?,
        uvs: [SIMD2<Float>],
        indices: [UInt32]
    ) -> SCNGeometry {
        let vData = vertices.withUnsafeBufferPointer { Data(buffer: $0) }
        let uvData = uvs.withUnsafeBufferPointer { Data(buffer: $0) }
        let iData = indices.withUnsafeBufferPointer { Data(buffer: $0) }

        var sources: [SCNGeometrySource] = [
            SCNGeometrySource(
                data: vData,
                semantic: .vertex,
                vectorCount: vertices.count,
                usesFloatComponents: true,
                componentsPerVector: 3,
                bytesPerComponent: MemoryLayout<Float>.size,
                dataOffset: 0,
                dataStride: MemoryLayout<SIMD3<Float>>.stride
            ),
            SCNGeometrySource(
                data: uvData,
                semantic: .texcoord,
                vectorCount: uvs.count,
                usesFloatComponents: true,
                componentsPerVector: 2,
                bytesPerComponent: MemoryLayout<Float>.size,
                dataOffset: 0,
                dataStride: MemoryLayout<SIMD2<Float>>.stride
            ),
        ]
        if let normals {
            let nData = normals.withUnsafeBufferPointer { Data(buffer: $0) }
            sources.append(
                SCNGeometrySource(
                    data: nData,
                    semantic: .normal,
                    vectorCount: normals.count,
                    usesFloatComponents: true,
                    componentsPerVector: 3,
                    bytesPerComponent: MemoryLayout<Float>.size,
                    dataOffset: 0,
                    dataStride: MemoryLayout<SIMD3<Float>>.stride
                )
            )
        }
        let elem = SCNGeometryElement(
            data: iData,
            primitiveType: .triangles,
            primitiveCount: indices.count / 3,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        return SCNGeometry(sources: sources, elements: [elem])
    }

    // MARK: - Pure Flat Hand-Drawn Almond Eye Shader Modifier (SceneKit -> Metal auto-compiled)

    private static let eyeFragmentShaderModifier = """
    uniform vec3 uIris;
    uniform vec3 uLid;
    uniform vec3 uInk;
    uniform float uPupilX;
    uniform float uPupilY;
    uniform float uPupilRound;
    uniform float uOpen;
    uniform float uSquint;
    uniform float uSleep;
    uniform float uWide;
    uniform float uSide;

    #pragma body
    vec2 uv = _surface.diffuseTexcoord;
    vec2 p = vec2((uv.x - 0.5) * 2.0, (0.5 - uv.y) * 2.0);
    float tilt = -uSide * 0.05;
    float cs = cos(tilt);
    float sn = sin(tilt);
    vec2 q = vec2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);

    float closedArc = max(uSquint, uSleep);
    if (closedArc > 0.5 || uOpen < 0.05) {
        float curveSign = uSquint > 0.5 ? -1.0 : 1.0;
        float archY = curveSign * (0.28 * (q.x * q.x) - 0.14);
        float nx = q.x / 0.82;
        float taper = pow(max(0.0, 1.0 - nx * nx), 0.68);
        float halfW = 0.095 * taper;
        float dLine = abs(q.y - archY);
        float stroke = (1.0 - smoothstep(halfW, halfW + 0.036, dLine)) * smoothstep(0.84, 0.72, abs(q.x));
        if (stroke < 0.01) { discard_fragment(); }
        vec3 linIris = pow(max(uIris, vec3(0.0)), vec3(2.2));
        _output.color = vec4(linIris * stroke, stroke);
    } else {
        float scale = mix(1.0, 1.06, uWide);
        vec2 ap = q / (vec2(0.84, 0.72) * scale);
        ap.y /= max(0.45, 1.0 - 0.05 * ap.x * ap.x);
        float eyeDist = length(ap) - 1.0;
        float eyeMask = 1.0 - smoothstep(-0.042, 0.042, eyeDist);
        if (eyeMask < 0.01) { discard_fragment(); }

        // 100% pure flat solid iris color (reads hand-drawn, never like a 3D glass sphere)
        vec3 col = uIris;

        float pr = mix(uPupilRound, 0.0, uWide);
        float rx = mix(0.18, 0.52, pr);
        float ry = mix(0.66, 0.70, pr);
        if (uWide > 0.5) { rx = 0.28; ry = 0.34; }
        vec2 pp = (q - vec2(uPupilX * 0.26, -uPupilY * 0.20)) / vec2(rx, ry);
        float pupilMask = 1.0 - smoothstep(0.90, 1.04, length(pp));
        col = mix(col, vec3(0.06, 0.05, 0.045), pupilMask);

        // Clean flat fur-colored upper eyelid during blinks & squint onset (zero bright visor bar!)
        float shut = max(1.0 - clamp(uOpen, 0.0, 1.0), clamp(uSquint * 1.9, 0.0, 1.0));
        if (shut > 0.01) {
            float lidY = mix(0.84, -0.78, shut) - 0.10 * q.x * q.x * shut;
            float lidMask = smoothstep(lidY - 0.05, lidY + 0.05, q.y);
            col = mix(col, uLid, lidMask);
        }

        vec3 linCol = pow(max(col, vec3(0.0)), vec3(2.2));
        _output.color = vec4(linCol * eyeMask, eyeMask);
    }
    """
}
