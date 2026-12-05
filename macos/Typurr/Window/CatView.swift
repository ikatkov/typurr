import AppKit
import QuartzCore
import SceneKit

/// Transparent, Metal-accelerated 3D SceneKit host view + crisp Retina 2D overlay layer.
/// Handles drag vs pat vs right-click context menu seamlessly without letting SCNView steal events.
final class CatView: NSView {
    private struct PendingPet {
        let startTime: CFTimeInterval
        let startWindowPoint: NSPoint
    }

    private let brain: CatBrain
    private let settings: Settings
    let scene3D = CatScene3D()
    private let scnView: SCNView
    private let overlayView: CatOverlayView

    private var pendingPet: PendingPet?
    private(set) var isInteracting: Bool = false

    var contextMenuProvider: (() -> NSMenu)?
    var onDidMoveWindow: (() -> Void)?

    init(frame frameRect: NSRect, brain: CatBrain, settings: Settings) {
        self.brain = brain
        self.settings = settings

        let options: [String: Any] = [
            SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue
        ]
        self.scnView = SCNView(frame: NSRect(origin: .zero, size: frameRect.size), options: options)
        self.overlayView = CatOverlayView(frame: NSRect(origin: .zero, size: frameRect.size))

        super.init(frame: frameRect)

        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor

        scnView.autoresizingMask = [.width, .height]
        scnView.scene = scene3D.scene
        scnView.pointOfView = scene3D.cameraNode
        scnView.backgroundColor = .clear
        scnView.wantsLayer = true
        scnView.layer?.isOpaque = false
        scnView.layer?.backgroundColor = NSColor.clear.cgColor
        scnView.antialiasingMode = .multisampling4X
        scnView.technique = CatScene3D.makeHandDrawnTechnique()
        scnView.allowsCameraControl = false
        scnView.autoenablesDefaultLighting = false
        scnView.rendersContinuously = false
        scnView.isPlaying = false
        addSubview(scnView)

        overlayView.autoresizingMask = [.width, .height]
        addSubview(overlayView)

        renderFrame()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    /// Always handle mouse events directly so SCNView never intercepts drags, pats, or right-clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.contentsScale = scale
        scnView.layer?.contentsScale = scale
        overlayView.layer?.contentsScale = scale
    }

    /// Updates the 3D SceneKit rig from the current pose and triggers a synchronized Metal + overlay redraw.
    func renderFrame() {
        let pose = brain.pose
        let coat = settings.activeCoat
        let theme = settings.activeTheme
        let options = settings.renderOptions

        scene3D.apply(pose: pose, coat: coat, theme: theme, options: options)
        scnView.needsDisplay = true

        let hasOverlays = !pose.labels.isEmpty
            || !pose.hearts.isEmpty
            || !pose.zs.isEmpty
            || pose.thought > 0.01
            || pose.noseBubble > 0.02

        if hasOverlays || overlayView.hadOverlays {
            overlayView.pose = pose
            overlayView.coat = Coats.resolve(coat)
            overlayView.theme = theme
            overlayView.noseScenePoint = pose.noseBubble > 0.02
                ? scene3D.projectedNoseScenePoint(in: scnView)
                : nil
            overlayView.hadOverlays = hasOverlays
            overlayView.needsDisplay = true
        }
    }

    // MARK: - Coordinate helper

    private func scenePoint(for event: NSEvent) -> Point2D {
        let local = convert(event.locationInWindow, from: nil)
        let scale = Double(bounds.width) / Geometry.scene.w
        guard scale > 0 else { return Point2D(x: 0, y: 0) }
        return Point2D(x: Double(local.x) / scale, y: Double(local.y) / scale)
    }

    // MARK: - Drag vs pat vs context menu (MACOS_IMPLEMENTATION §3.3)

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showContextMenu(with: event)
            return
        }

        let sp = scenePoint(for: event)
        let testX = brain.pose.mirrored ? (Geometry.scene.w - sp.x) : sp.x
        if hitTestHead(x: testX, y: sp.y, pose: brain.pose) {
            brain.petStart(sp.x, sp.y)
            pendingPet = PendingPet(startTime: CACurrentMediaTime(), startWindowPoint: event.locationInWindow)
            isInteracting = true
        } else {
            performWindowDrag(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pending = pendingPet else { return }
        let dist = hypot(
            event.locationInWindow.x - pending.startWindowPoint.x,
            event.locationInWindow.y - pending.startWindowPoint.y
        )
        let elapsed = CACurrentMediaTime() - pending.startTime
        if dist > 6.0 && elapsed < brain.timing.petDelay {
            brain.petEnd()
            pendingPet = nil
            performWindowDrag(with: event)
        } else {
            let sp = scenePoint(for: event)
            brain.petMove(sp.x, sp.y)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if pendingPet != nil {
            brain.petEnd()
            pendingPet = nil
        }
        isInteracting = false
    }

    override func rightMouseDown(with event: NSEvent) {
        showContextMenu(with: event)
    }

    private func performWindowDrag(with event: NSEvent) {
        guard let window else { return }
        isInteracting = true
        let before = window.frame.origin
        window.performDrag(with: event)
        isInteracting = false
        if window.frame.origin != before {
            onDidMoveWindow?()
        }
    }

    private func showContextMenu(with event: NSEvent) {
        guard let menu = contextMenuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

// MARK: - Crisp Retina 2D Overlay View (labels, hearts, sleep Zs, nose bubble, thought bubble)

private final class CatOverlayView: NSView {
    var pose: Pose = Pose.defaultPose()
    var coat: ResolvedCoat = Coats.resolve(Coats.defaultCoat)
    var theme: DeskTheme = Themes.defaultTheme
    var noseScenePoint: CGPoint?
    var hadOverlays: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let scale = bounds.width / CGFloat(Geometry.scene.w)
        guard scale > 0 else { return }

        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        let p = Painter(context: ctx)

        func mx(_ x: Double) -> Double {
            pose.mirrored ? Geometry.scene.w - x : x
        }

        let ink = coat.ink

        for h in pose.hearts where h.a > 0.01 {
            drawHeart(p, mx(h.x), h.y, h.s, h.a, ink)
        }
        for z in pose.zs where z.a > 0.01 {
            drawZ(p, mx(z.x), z.y, z.s, z.a, z.r, ink)
        }
        if pose.noseBubble > 0.02 {
            let r = 2.0 + 8.5 * pose.noseBubble
            let base = noseScenePoint ?? CGPoint(x: mx(Geometry.cx + pose.bodyX + pose.headX), y: Geometry.cat.head.cy + pose.bodyY + pose.headY + 18)
            let dir = pose.mirrored ? -1.0 : 1.0
            let bx = Double(base.x) + dir * (6.0 + r * 0.55)
            let by = Double(base.y) + 2.0 + r * 0.2
            p.beginPath().circle(bx, by, r).fill("#d6ecff", alpha: 0.58)
            p.beginPath().circle(bx, by, r).stroke("#7fb3e0", 1.2, alpha: 0.9)
            p.beginPath().circle(bx - r * 0.32, by - r * 0.32, r * 0.22).fill("#ffffff", alpha: 0.9)
        }
        if pose.thought > 0.01 {
            drawThought(p, mx(Geometry.cx + 132), 46.0 + pose.thoughtBob, pose.thought, ink, theme)
        }
        for l in pose.labels where l.a > 0.01 {
            drawLabel(p, mx(l.x), l.y, l.text, l.s, l.a, theme)
        }

        ctx.restoreGState()
    }

    private func drawLabel(_ p: Painter, _ x: Double, _ y: Double, _ text: String, _ s: Double, _ a: Double, _ t: DeskTheme) {
        p.save()
        p.multiplyAlpha(a)
        p.scaleAbout(s, s, x, y + 12)
        let w = max(20.0, Double(text.count) * 7.2 + 10.0)
        let h = 19.0
        p.beginPath().roundRect(x - w / 2.0, y - h / 2.0, w, h, 6.0).stroke(t.bubbleInk, 3.2)
        p.beginPath().roundRect(x - w / 2.0, y - h / 2.0, w, h, 6.0).fill(t.bubble)
        p.text(text, x, y + 0.5, size: text.count > 2 ? 10 : 12, weight: 800, color: t.bubbleInk)
        p.restore()
    }

    private func drawZ(_ p: Painter, _ x: Double, _ y: Double, _ s: Double, _ a: Double, _ r: Double, _ ink: String) {
        p.save()
        p.multiplyAlpha(a)
        p.rotateAbout(r, x, y)
        let h = s / 2.0
        func zPath() -> Painter {
            p.beginPath().moveTo(x - h, y - h).lineTo(x + h, y - h).lineTo(x - h, y + h).lineTo(x + h, y + h)
        }
        zPath().stroke("#fffdf8", s * 0.22 + 3.5)
        zPath().stroke(ink, s * 0.22)
        p.restore()
    }

    private func drawHeart(_ p: Painter, _ x: Double, _ y: Double, _ s: Double, _ a: Double, _ ink: String) {
        p.save()
        p.multiplyAlpha(a)
        func heart() -> Painter {
            p.beginPath()
                .moveTo(x, y + s * 0.42)
                .bezierTo(x - s * 1.05, y - s * 0.2, x - s * 0.5, y - s * 1.0, x, y - s * 0.42)
                .bezierTo(x + s * 0.5, y - s * 1.0, x + s * 1.05, y - s * 0.2, x, y + s * 0.42)
                .closePath()
        }
        heart().stroke(ink, 2.8)
        heart().fill("#ff7d97")
        p.beginPath().circle(x - s * 0.38, y - s * 0.45, s * 0.12).fill("#ffffff", alpha: 0.8)
        p.restore()
    }

    private func drawThought(_ p: Painter, _ x: Double, _ y: Double, _ a: Double, _ ink: String, _ t: DeskTheme) {
        p.save()
        p.multiplyAlpha(a)
        let puffs: [(Double, Double, Double)] = [
            (0, 0, 21), (-19, 5, 15), (19, 5, 15), (-9, -11, 14), (10, -11, 14),
        ]
        for (dx, dy, r) in puffs {
            p.beginPath().circle(x + dx, y + dy, r).stroke(ink, 4.2)
        }
        p.beginPath().circle(x - 24, y + 34, 5.0).stroke(ink, 4.0)
        p.beginPath().circle(x - 29, y + 48, 3.0).stroke(ink, 3.6)
        for (dx, dy, r) in puffs {
            p.beginPath().circle(x + dx, y + dy, r).fill(t.bubble)
        }
        p.beginPath().circle(x - 24, y + 34, 5.0).fill(t.bubble)
        p.beginPath().circle(x - 29, y + 48, 3.0).fill(t.bubble)

        let fx = x - 2.0, fy = y + 1.0
        p.beginPath().moveTo(fx + 8, fy).lineTo(fx + 16, fy - 6).lineTo(fx + 16, fy + 6).closePath().fill("#6fa8dc")
        p.beginPath().ellipse(fx, fy, 10.5, 6.5).fill("#6fa8dc")
        p.beginPath().circle(fx - 4.5, fy - 1.5, 1.5).fill("#17110f")
        p.restore()
    }
}
