import Foundation

struct Timing: Codable, Equatable {
    var daydreamAfter: Double
    var sleepAfter: Double
    var mouseLinger: Double
    var keyLinger: Double
    var labelHold: Double
    var labelFade: Double
    var blinkMin: Double
    var blinkMax: Double
    var earTwitchMin: Double
    var earTwitchMax: Double
    var petDelay: Double
    var wakeStartle: Double
    var wakeShake: Double
    var nearPointer: Double

    static let defaults: Timing = EngineResources.loadJSON(Timing.self, named: "timing")
}

enum MouseButtonKind: String, Codable, Equatable {
    case left
    case right
    case middle
}

enum PawSide: String, Equatable, Hashable {
    case L
    case R

    var opposite: PawSide { self == .L ? .R : .L }
}

private func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
    max(a, min(b, v))
}

private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}

private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3.0 - 2.0 * t)
}

private func approach(_ cur: Double, _ target: Double, _ rate: Double, _ dt: Double) -> Double {
    cur + (target - cur) * (1.0 - exp(-rate * dt))
}

private func easeOutBack(_ t: Double) -> Double {
    let c = 1.9
    return 1.0 + (c + 1.0) * pow(t - 1.0, 3.0) + c * pow(t - 1.0, 2.0)
}

private struct Spring1 {
    var x: Double = 0
    var v: Double = 0

    mutating func step(tx: Double, omega: Double, zeta: Double, dt: Double) -> Double {
        let n = max(1, Int(ceil(dt / (1.0 / 240.0))))
        let h = dt / Double(n)
        for _ in 0..<n {
            let a = omega * omega * (tx - x) - 2.0 * zeta * omega * v
            v += a * h
            x += v * h
        }
        return x
    }
}

private struct Spring2 {
    var x: Double
    var y: Double
    var vx: Double = 0
    var vy: Double = 0

    mutating func step(tx: Double, ty: Double, omega: Double, zeta: Double, dt: Double) {
        let n = max(1, Int(ceil(dt / (1.0 / 240.0))))
        let h = dt / Double(n)
        for _ in 0..<n {
            let ax = omega * omega * (tx - x) - 2.0 * zeta * omega * vx
            let ay = omega * omega * (ty - y) - 2.0 * zeta * omega * vy
            vx += ax * h
            vy += ay * h
            x += vx * h
            y += vy * h
        }
    }
}

final class CatBrain {
    struct HeldKey {
        var label: String
        var paw: PawSide
        var t: Double
    }

    struct ActiveLabel {
        var keyId: String
        var text: String
        var x: Double
        var y: Double
        var born: Double
        var released: Double?
    }

    struct MouseButtons {
        var left: Bool = false
        var right: Bool = false
        var middle: Bool = false

        var anyDown: Bool { left || right || middle }

        subscript(kind: MouseButtonKind) -> Bool {
            get {
                switch kind {
                case .left: return left
                case .right: return right
                case .middle: return middle
                }
            }
            set {
                switch kind {
                case .left: left = newValue
                case .right: right = newValue
                case .middle: middle = newValue
                }
            }
        }
    }

    struct MouseOffset {
        var x: Double = 0
        var y: Double = 0
        var tx: Double = 0
        var ty: Double = 0
    }

    private struct PawState {
        var s: Spring2
        var lift: Double = 0
        var press: Double = 0
        var ready: Double = 0
        var lastKeyT: Double = -9
        var keyTarget: String? = nil
        var lastHitT: Double = -9
        var privTarget: Point2D = Point2D(x: 0, y: 0)
        var omega: Double = 16
        var zeta: Double = 0.86
        var travelDist: Double = 0
        var lastTx: Double
        var lastTy: Double

        init(x: Double, y: Double) {
            self.s = Spring2(x: x, y: y)
            self.lastTx = x
            self.lastTy = y
        }
    }

    private struct PetState {
        var x: Double
        var y: Double
        var t0: Double
        var active: Bool
    }

    private struct HeartParticle {
        var t0: Double
        var x0: Double
        var y0: Double
        var dir: Double
    }

    private struct ZParticle {
        var t0: Double
        var x0: Double
        var y0: Double
        var wob: Double
    }

    private struct BodySprings {
        var headYaw = Spring1()
        var headPitch = Spring1()
        var headTilt = Spring1()
        var bodyX = Spring1()
        var bodyY = Spring1()
        var bodyTilt = Spring1()
        var bodyStretch = Spring1()
        var bodyJolt = Spring1()
        var kbShakeY = Spring1()
        var kbTiltZ = Spring1()
    }

    private struct SmoothedScalars {
        var headX: Double = 0
        var headY: Double = 0
        var headTilt: Double = 0
        var headYaw: Double = 0
        var headPitch: Double = 0
        var bodyX: Double = 0
        var bodyY: Double = 0
        var bodyTilt: Double = 0
        var bodyStretch: Double = 0
        var bodyJolt: Double = 0
        var kbShakeY: Double = 0
        var kbTiltZ: Double = 0
        var pupilX: Double = 0
        var pupilY: Double = 0
        var pupilRound: Double = 0.2
        var earL: Double = 0
        var earR: Double = 0
        var blush: Double = 0.0
        var tailDown: Double = 0
        var thought: Double = 0
        var drowsy: Double = 0
        var noseBubble: Double = 0
        var eyeSquint: Double = 0
    }

    private enum PawTargetMode {
        case key, linger, mouse, rest
    }

    private struct PawTarget {
        let x: Double
        let y: Double
        let mode: PawTargetMode
    }

    // Injectable RNG for deterministic tests
    var random: () -> Double = { Double.random(in: 0..<1) }

    var timing: Timing
    var mirrored: Bool
    var privacy: Bool
    var reduceMotion: Bool
    var now: Double = 0
    var pose: Pose = Pose.defaultPose()

    private(set) var held: [String: HeldKey] = [:]
    private var privHeld: [PawSide: Int] = [.L: 0, .R: 0]
    private var keyFade: [String: Double] = [:]
    private(set) var labels: [ActiveLabel] = []

    private var pawL: PawState
    private var pawR: PawState

    private(set) var buttons = MouseButtons()
    private var btnLitLeft: Double = 0
    private var btnLitRight: Double = 0
    private var btnLitMiddle: Double = 0
    private var lastMouseT: Double = -99
    private(set) var mouseOff = MouseOffset()
    private var wheel: Double = 0
    private var wheelV: Double = 0

    private var pointer: Point2D? = nil
    private var lastKeySpot = Point2D(x: Geometry.cx, y: 348.0)
    private var lastInputT: Double = 0
    private(set) var state: CatState = .awake
    private var stateT: Double = 0

    var nextBlink: Double = 0
    private var blinkT: Double = -9
    private var blinkDouble: Bool = false
    private var blinkSlow: Bool = false

    var nextEar: Double = 0
    private var earT: Double = -9
    private var earSide: PawSide = .L

    private var breathPhase: Double = 0
    private var tailPhase: Double = 0
    private var typingTimes: [Double] = []

    private var pet: PetState? = nil
    private var hearts: [HeartParticle] = []
    private var nextHeart: Double = 0
    private var zs: [ZParticle] = []
    private var nextZ: Double = 0

    private var sp = BodySprings()
    private var sm = SmoothedScalars()

    init(
        timing: Timing = .defaults,
        mirrored: Bool = false,
        privacy: Bool = false,
        reduceMotion: Bool = false,
        random: @escaping () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.timing = timing
        self.mirrored = mirrored
        self.privacy = privacy
        self.reduceMotion = reduceMotion
        self.random = random
        self.pawL = PawState(x: Geometry.pawRest.L.x, y: Geometry.pawRest.L.y)
        self.pawR = PawState(x: Geometry.pawRest.R.x, y: Geometry.pawRest.R.y)
        self.nextBlink = rand(1, 3)
        self.nextEar = rand(4, 9)
    }

    func setOptions(mirrored: Bool? = nil, privacy: Bool? = nil, timing: Timing? = nil, reduceMotion: Bool? = nil) {
        if let m = mirrored, m != self.mirrored {
            self.mirrored = m
            clearAll()
        }
        if let p = privacy, p != self.privacy {
            self.privacy = p
            clearAll()
        }
        if let t = timing {
            self.timing = t
        }
        if let rm = reduceMotion {
            self.reduceMotion = rm
        }
    }

    /// True when fast animation requires 60–120 fps (30 fps if Reduce Motion is enabled).
    var isBusy: Bool {
        if pawL.lift > 0.03 || pawR.lift > 0.03 { return true }
        if !pose.labels.isEmpty || !pose.hearts.isEmpty { return true }
        if state == .waking { return true }
        if pet?.active == true { return true }
        if abs(wheelV) > 0.02 { return true }
        if !keyFade.isEmpty || !held.isEmpty || (privHeld[.L] ?? 0) > 0 || (privHeld[.R] ?? 0) > 0 { return true }
        if abs(mouseOff.x - mouseOff.tx) > 0.08 || abs(mouseOff.y - mouseOff.ty) > 0.08 { return true }
        if btnLitLeft > 0.02 || btnLitRight > 0.02 || btnLitMiddle > 0.02 { return true }
        if abs(sp.headYaw.v) > 0.02 || abs(sp.headPitch.v) > 0.02 || abs(sp.bodyX.v) > 0.05 || abs(sp.bodyJolt.v) > 0.05 { return true }
        return false
    }

    /// Smooth GPU-backed frame rate: 60–120 fps while awake/tracking, 30 fps while asleep/reduced motion.
    var targetFPS: Int {
        if reduceMotion {
            return (state == .sleep || state == .daydream) ? 15 : 30
        }
        if state == .sleep {
            return (pawL.lift > 0.04 || pawR.lift > 0.04 || pet?.active == true) ? 60 : 30
        }
        return 60
    }

    // MARK: - Input API

    func scenePaw(_ hand: PawSide) -> PawSide {
        mirrored ? hand.opposite : hand
    }

    var mousePaw: PawSide { .R }

    func keyDown(_ keyId: String, label: String = "") {
        keyDown(keyId, label: label, showLabel: true)
    }

    /// Overload allowing the caller to suppress key labels completely when Settings.showLabels == false.
    func keyDown(_ keyId: String, label: String, showLabel: Bool) {
        if privacy {
            let h = Keymap.shared.hand(of: keyId)
            handDown(h == .left ? .left : .right)
            return
        }
        activity()
        guard let k = Geometry.keyById[keyId] else { return }
        if held[keyId] != nil { return }
        let paw = choosePaw(Keymap.shared.hand(of: keyId))
        held[keyId] = HeldKey(label: label, paw: paw, t: now)
        let tapSide = clamp((k.cx - Geometry.cx) / 110.0, -1.0, 1.0)
        typed(tapSide: tapSide)
        mutatePaw(paw) { P in
            P.keyTarget = keyId
            P.lastKeyT = now
            P.lastHitT = now
            P.ready = max(P.ready, 0.85) // cock back to chest -> smash straight down onto key!
        }
        guard showLabel else { return }
        let kr = Geometry.keyRect(k, mirrored: mirrored)
        if let idx = labels.firstIndex(where: { $0.keyId == keyId }) {
            labels[idx].released = nil
            labels[idx].born = now
        } else {
            let displayText = label.isEmpty ? keyId : label
            labels.append(ActiveLabel(keyId: keyId, text: displayText, x: kr.cx, y: kr.cy - 28, born: now, released: nil))
            if labels.count > 6 { labels.removeFirst() }
        }
    }

    func keyUp(_ keyId: String) {
        if privacy {
            let h = Keymap.shared.hand(of: keyId)
            handUp(h == .left ? .left : .right)
            return
        }
        guard let h = held.removeValue(forKey: keyId) else { return }
        keyFade[keyId] = 1
        if let idx = labels.firstIndex(where: { $0.keyId == keyId }) {
            labels[idx].released = now
        }
        let paw = h.paw
        if getPaw(paw).keyTarget == keyId {
            let other = held
                .filter { $0.value.paw == paw }
                .sorted { $0.value.t > $1.value.t }
                .first
            mutatePaw(paw) { P in
                P.keyTarget = other?.key
                P.lastKeyT = now
            }
        }
    }

    /// Privacy mode: only the hand is known.
    func handDown(_ hand: KeyHand) {
        activity()
        let paw = choosePaw(hand)
        privHeld[paw, default: 0] += 1
        typed(tapSide: paw == .L ? -0.55 : 0.55)
        let spot = privacySpot(paw)
        mutatePaw(paw) { P in
            P.keyTarget = "__priv"
            P.lastKeyT = now
            P.lastHitT = now
            P.ready = max(P.ready, 0.85)
            P.privTarget = spot
        }
    }

    func handUp(_ hand: KeyHand) {
        let primarySide: PawSide = (hand == .left) ? .L : .R
        for paw in [scenePaw(primarySide), PawSide.L, PawSide.R] {
            if let count = privHeld[paw], count > 0 {
                privHeld[paw] = count - 1
                if count - 1 == 0 {
                    mutatePaw(paw) { P in
                        P.keyTarget = nil
                        P.lastKeyT = now
                    }
                }
                return
            }
        }
    }

    func mouseButton(_ button: MouseButtonKind, down: Bool) {
        activity()
        buttons[button] = down
        lastMouseT = now
        if down {
            let mp = mousePaw
            mutatePaw(mp) { $0.lastHitT = now }
            if !reduceMotion {
                sp.bodyJolt.v = min(sp.bodyJolt.v + 6.5, 14.0)
            }
            if let target = getPaw(mp).keyTarget {
                for (id, var v) in held where v.paw == mp {
                    v.paw = .L
                    held[id] = v
                }
                mutatePaw(.L) { other in
                    other.keyTarget = target
                    other.lastKeyT = now
                }
                mutatePaw(mp) { $0.keyTarget = nil }
            }
        }
    }

    func mouseMoved(dx: Double, dy: Double) {
        activity()
        lastMouseT = now
        let sx = mirrored ? -dx : dx
        let m = Geometry.mouse.maxTravel
        mouseOff.tx = clamp(mouseOff.tx + sx * 0.06, -m, m)
        mouseOff.ty = clamp(mouseOff.ty + dy * 0.05, -m * 0.7, m * 0.7)
    }

    func scroll(_ dy: Double) {
        activity()
        lastMouseT = now
        wheelV += clamp(dy, -60, 60) * 0.05
        mutatePaw(mousePaw) { $0.lastHitT = now }
    }

    func pointerAt(_ x: Double?, _ y: Double?) {
        guard let x, let y else {
            pointer = nil
            return
        }
        pointer = Point2D(x: mirrored ? Geometry.scene.w - x : x, y: y)
    }

    func petStart(_ x: Double, _ y: Double) {
        lastInputT = now
        if state == .sleep || state == .daydream || state == .waking {
            state = .awake
            stateT = now
            sm.drowsy = 0
        }
        pet = PetState(x: mirrored ? Geometry.scene.w - x : x, y: y, t0: now, active: false)
    }

    func petMove(_ x: Double, _ y: Double) {
        guard pet != nil else { return }
        pet?.x = mirrored ? Geometry.scene.w - x : x
        pet?.y = y
        lastInputT = now
    }

    func petEnd() {
        guard pet != nil else { return }
        pet = nil
        blink()
    }

    func clearAll() {
        let wasPrivacy = privacy
        for id in Array(held.keys) {
            if wasPrivacy {
                held.removeValue(forKey: id)
            } else {
                keyUp(id)
            }
        }
        privHeld = [.L: 0, .R: 0]
        pawL.keyTarget = nil
        pawR.keyTarget = nil
        buttons = MouseButtons()
        labels.removeAll()
        pet = nil
    }

    func forceState(_ s: CatState) {
        if s == .awake {
            activity()
            return
        }
        lastInputT = now - (s == .sleep ? timing.sleepAfter + 0.01 : timing.daydreamAfter + 0.01)
    }

    // MARK: - Internals

    private func rand(_ a: Double, _ b: Double) -> Double {
        a + random() * (b - a)
    }

    private func getPaw(_ side: PawSide) -> PawState {
        side == .L ? pawL : pawR
    }

    private func mutatePaw(_ side: PawSide, _ body: (inout PawState) -> Void) {
        if side == .L {
            body(&pawL)
        } else {
            body(&pawR)
        }
    }

    private func activity() {
        lastInputT = now
        if state == .sleep {
            state = .waking
            stateT = now
            sm.drowsy = 0
        } else if state == .daydream {
            state = .awake
            stateT = now
            blink()
        }
    }

    private func typed(tapSide: Double = 0.0) {
        typingTimes.append(now)
        if !reduceMotion {
            // Tactile keystroke impact: shakes/rocks the keyboard and gives the cat's head a lively nod & micro-shake!
            sp.kbShakeY.v = min(sp.kbShakeY.v + 12.5, 22.0)
            sp.kbTiltZ.v = clamp(sp.kbTiltZ.v + tapSide * 9.5, -18.0, 18.0)
            sp.bodyJolt.v = min(sp.bodyJolt.v + 13.5, 22.0)
            sp.headPitch.v = clamp(sp.headPitch.v + 2.8, -5.0, 5.0)
            sp.headTilt.v = clamp(sp.headTilt.v + tapSide * 1.6, -4.0, 4.0)
        }
    }

    private func mouseEngaged() -> Bool {
        buttons.anyDown || (now - lastMouseT < timing.mouseLinger)
    }

    private func choosePaw(_ hand: KeyHand) -> PawSide {
        let mp = mousePaw
        let mouseHeld = buttons.anyDown
        if hand == .thumb {
            if mouseEngaged() { return mp == .R ? .L : .R }
            let busy: (PawSide) -> Bool = { p in self.held.values.contains { $0.paw == p } }
            return busy(.R) && !busy(.L) ? .L : .R
        }
        let side: PawSide = (hand == .left) ? .L : .R
        let paw = scenePaw(side)
        if paw == mp && mouseHeld { return mp == .R ? .L : .R }
        return paw
    }

    private func privacySpot(_ paw: PawSide) -> Point2D {
        let base = paw == .L ? Geometry.cx - 50 : Geometry.cx + 50
        return Point2D(x: base + rand(-18, 18), y: rand(348, 376))
    }

    private func blink(slow: Bool = false) {
        blinkT = now
        blinkSlow = slow
        blinkDouble = !slow && random() < 0.15
    }

    private func pawTarget(_ side: PawSide) -> PawTarget {
        let P = getPaw(side)
        let asleep = state == .sleep || state == .daydream
        if P.keyTarget == "__priv" {
            return PawTarget(x: P.privTarget.x, y: P.privTarget.y, mode: .key)
        }
        if let targetId = P.keyTarget, let baseKey = Geometry.keyById[targetId] {
            let k = Geometry.keyRect(baseKey, mirrored: mirrored)
            var x = k.cx
            if k.w > 60 {
                x += side == .L ? -k.w * 0.22 : k.w * 0.22
            }
            return PawTarget(x: x, y: k.cy + 1, mode: .key)
        }
        if side == mousePaw && mouseEngaged() && !asleep && pet == nil {
            return PawTarget(x: Geometry.mouse.x + mouseOff.x - 1, y: Geometry.mouse.y + mouseOff.y - 6, mode: .mouse)
        }
        let anchor = asleep
            ? (side == .L ? Geometry.pawTuck.L : Geometry.pawTuck.R)
            : (side == .L ? Geometry.pawRest.L : Geometry.pawRest.R)
        return PawTarget(x: anchor.x, y: anchor.y, mode: .rest)
    }

    // MARK: - Tick

    @discardableResult
    func tick(_ dtIn: Double) -> Pose {
        let dt = clamp(dtIn, 0, 0.05)
        now += dt
        let T = timing
        let idle = now - lastInputT

        // ---- state machine
        if state == .waking {
            if now - stateT > T.wakeStartle + T.wakeShake {
                state = .awake
                stateT = now
                blink()
            }
        } else if T.sleepAfter > 0 && idle > T.sleepAfter {
            if state != .sleep {
                state = .sleep
                stateT = now
            }
        } else if T.daydreamAfter > 0 && idle > T.daydreamAfter {
            if state != .daydream && state != .sleep {
                state = .daydream
                stateT = now
            }
        }

        let st = state
        let stT = now - stateT
        let sleeping = st == .sleep
        let dreaming = st == .daydream
        let waking = st == .waking
        let petting = pet != nil && (now - pet!.t0 > T.petDelay) && !sleeping
        if petting { pet?.active = true }

        // ---- typing energy (keys per second over the last 2 s)
        while let first = typingTimes.first, now - first > 2 {
            typingTimes.removeFirst()
        }
        let excite = clamp(Double(typingTimes.count) / 2.0 / 7.0, 0, 1)

        // ---- breathing & tail
        let breathPeriod = sleeping ? 4.6 : dreaming ? 3.9 : 3.3
        breathPhase += (dt / breathPeriod) * Double.pi * 2.0
        pose.breath = sin(breathPhase)
        pose.breathAmp = sleeping ? 0.022 : 0.010

        let tailPeriod = sleeping ? 6.0 : lerp(3.4, 1.3, excite)
        tailPhase += (dt / tailPeriod) * Double.pi * 2.0
        sm.tailDown = approach(sm.tailDown, sleeping ? 1 : 0, sleeping ? 0.8 : 4, dt)
        let tailEnergy = (sleeping ? 0.35 : 1.0 + excite * 0.8) * (reduceMotion ? 0.5 : 1.0)
        pose.tail = TailPose(down: sm.tailDown, phase: tailPhase, energy: tailEnergy)

        // ---- paw targets (computed first so gaze & torso react directly to typing/mouse!)
        let tgtL = pawTarget(.L)
        let tgtR = pawTarget(.R)
        let mouseOn = tgtR.mode == .mouse
        let leftTyping = tgtL.mode == .key
        let rightTyping = tgtR.mode == .key
        let lastAnyKeyT = max(pawL.lastKeyT, pawR.lastKeyT)
        let typingActive = !sleeping && !dreaming && !petting && (
            !held.isEmpty || (privHeld[.L] ?? 0) > 0 || (privHeld[.R] ?? 0) > 0
            || (lastAnyKeyT > 0 && now - lastAnyKeyT < 1.15)
        )
        if leftTyping && rightTyping {
            lastKeySpot = Point2D(x: (tgtL.x + tgtR.x) * 0.5, y: (tgtL.y + tgtR.y) * 0.5)
        } else if leftTyping {
            lastKeySpot = Point2D(x: tgtL.x, y: tgtL.y)
        } else if rightTyping {
            lastKeySpot = Point2D(x: tgtR.x, y: tgtR.y)
        } else if typingActive {
            lastKeySpot = Point2D(
                x: approach(lastKeySpot.x, Geometry.cx, 2.5, dt),
                y: approach(lastKeySpot.y, 348.0, 2.5, dt)
            )
        }
        let lookAtKeyboard = typingActive && !waking && (
            leftTyping || rightTyping || (!mouseOn && lastAnyKeyT >= lastMouseT)
        )

        // ---- gaze: 3D head yaw/pitch + eye look
        var lookX = 0.0
        var lookY = 0.0
        var round = 0.2
        var targetYaw = 0.0
        var targetPitch = 0.0
        var nearFactor = 0.0

        if dreaming {
            lookX = 0.16 * sin(now * 0.35)
            lookY = -0.4
            targetYaw = 0.24 * sin(now * 0.35)
            targetPitch = -0.48
            round = 0.5
        } else if lookAtKeyboard {
            // Focused downward glance onto the keyboard (and gently tracking the active key) while typing!
            let ex = Geometry.cx + sm.bodyX + sm.headX
            let ey = Geometry.cat.head.cy + sm.bodyY + sm.headY
            let kx = lerp(Geometry.cx, lastKeySpot.x, 0.78)
            let ky = max(336.0, lastKeySpot.y + 8.0)
            let dx = kx - ex
            let dy = ky - ey
            let d = hypot(dx, dy)
            let safeD = d == 0 ? 1.0 : d
            let reach = min(1.0, safeD / 125.0)
            lookX = (dx / safeD) * reach
            lookY = clamp((dy / safeD) * reach * 1.05, 0.45, 1.0)
            targetYaw = clamp(dx / (abs(dx) + 170.0), -0.65, 0.65)
            targetPitch = clamp(dy / (abs(dy) + 115.0), 0.35, 0.85)
            nearFactor = 0.35
            round = 0.68
        } else if let ptr = pointer, !sleeping {
            let ex = Geometry.cx + sm.bodyX + sm.headX
            let ey = Geometry.cat.head.cy + sm.bodyY + sm.headY
            let dx = ptr.x - ex
            let dy = ptr.y - ey
            let d = hypot(dx, dy)
            let safeD = d == 0 ? 1.0 : d
            let reach = min(1.0, safeD / 125.0)
            lookX = (dx / safeD) * reach
            lookY = (dy / safeD) * reach
            targetYaw = clamp(dx / (abs(dx) + 185.0), -1, 1)
            targetPitch = clamp(dy / (abs(dy) + 155.0), -1, 1)
            nearFactor = clamp(1.0 - safeD / 260.0, 0, 1)
            round = safeD < T.nearPointer ? 1.0 : 0.18
        }
        if petting {
            lookX = 0
            lookY = 0
            targetPitch = -0.22
        }
        sm.pupilX = approach(sm.pupilX, lookX, 16, dt)
        sm.pupilY = approach(sm.pupilY, lookY, 16, dt)
        sm.pupilRound = approach(sm.pupilRound, round, 6, dt)

        // ---- blink (smooth ease-in-out curve)
        if !sleeping && now > nextBlink {
            blink(slow: dreaming)
            nextBlink = now + (dreaming ? rand(3.5, 7.0) : rand(T.blinkMin, T.blinkMax))
        }
        let bt = now - blinkT
        let closeDur = blinkSlow ? 0.16 : 0.065
        let holdDur = blinkSlow ? 0.22 : 0.035
        let openDur = blinkSlow ? 0.26 : 0.10
        func blinkCurve(_ t: Double) -> Double {
            if t < 0 { return 1.0 }
            if t < closeDur { return 1.0 - smoothstep(0, closeDur, t) }
            if t < closeDur + holdDur { return 0.0 }
            if t < closeDur + holdDur + openDur { return smoothstep(closeDur + holdDur, closeDur + holdDur + openDur, t) }
            return 1.0
        }
        var eyeOpen = blinkCurve(bt)
        if blinkDouble && bt > 0.25 {
            eyeOpen = min(eyeOpen, blinkCurve(bt - 0.25))
        }
        let drowsyTarget: Double
        if sleeping {
            drowsyTarget = 1.0
        } else if dreaming && T.sleepAfter > 0 {
            drowsyTarget = clamp((idle - (T.sleepAfter - 8.0)) / 8.0, 0, 0.6)
        } else {
            drowsyTarget = 0.0
        }
        sm.drowsy = approach(sm.drowsy, drowsyTarget, sleeping ? 1.6 : 3.0, dt)
        eyeOpen = min(eyeOpen, 1.0 - sm.drowsy)

        // ---- ear twitch
        if !sleeping && now > nextEar {
            earT = now
            earSide = random() < 0.5 ? .L : .R
            nextEar = now + rand(T.earTwitchMin, T.earTwitchMax)
        }
        let et = now - earT
        let twitch = et < 0.32 ? sin((et / 0.32) * Double.pi * 2.0) * 0.28 * (1.0 - et / 0.32) : 0.0

        // ---- whole-posture head / body targets
        var headX = 0.0, headY = 0.0, headTilt = 0.0
        var headYaw = targetYaw, headPitch = targetPitch
        var bodyX = 0.0, bodyY = 0.0, bodyTilt = 0.0, bodyStretch = 0.0
        var earBase = 0.0, blush = 0.0
        var eyeMode: EyeMode = .open
        var mouth: MouthMode = .w

        if (pointer != nil || lookAtKeyboard) && !dreaming && !sleeping {
            let lookUp = max(0.0, -targetPitch)
            let lookDown = max(0.0, targetPitch)
            bodyStretch += lookUp * 0.085 - lookDown * 0.045
            bodyY += -lookUp * 5.0 + lookDown * 3.5
            bodyX += targetYaw * 10.0
            bodyTilt += targetYaw * 0.055

            headX += targetYaw * 8.0
            headY += -lookUp * 10.0 + lookDown * 6.0
            headTilt += targetYaw * (0.09 + nearFactor * 0.07)
            earBase += -lookUp * 0.10 + lookDown * 0.04
        }

        if mouseOn {
            if leftTyping {
                bodyX += 16.0
                bodyTilt += 0.10
                bodyY += 12.0
                bodyStretch -= 0.05
            } else {
                bodyX += 38.0
                bodyTilt += 0.21
                bodyY += 11.0
                bodyStretch -= 0.04
            }
            headTilt -= 0.07
            if pointer == nil {
                headYaw = 0.48
                headPitch = 0.28
            }
        } else if !sleeping && !dreaming && (leftTyping || rightTyping) {
            var reachBias = 0.0
            var activeCount = 0.0
            if leftTyping { reachBias += (tgtL.x - (Geometry.cx - 28.0)); activeCount += 1.0 }
            if rightTyping { reachBias += (tgtR.x - (Geometry.cx + 28.0)); activeCount += 1.0 }
            let norm = clamp((reachBias / max(1.0, activeCount)) / 100.0, -1, 1)
            bodyX += norm * 16.0
            bodyTilt += norm * 0.09
            bodyY += 4.0
        }

        if excite > 0.25 {
            headY -= 2.5 * excite
            earBase -= 0.08 * excite
            bodyStretch += 0.02 * excite
        }
        if dreaming {
            bodyStretch = 0.035
            bodyY = -2.0
            headY = -6.0
            headTilt = 0.07 * sin(now * 0.4)
        }
        if sleeping {
            let s = clamp(stT / 2.5, 0, 1)
            bodyStretch = -0.15 * s
            bodyY = 14.0 * s
            headY = 26.0 * s
            headTilt = 0.16 * s
            headYaw = 0.15 * s
            headPitch = 0.55 * s
            earBase = 0.16 * s
            eyeMode = s > 0.4 ? .sleep : .open
        }
        if waking {
            if stT < T.wakeStartle {
                eyeMode = .wide
                mouth = .o
                earBase = -0.2
                if !reduceMotion {
                    headY = -10.0
                    bodyY = -6.0
                    bodyStretch = 0.08
                }
                headYaw = 0
                headPitch = -0.15
            } else {
                let u = (stT - T.wakeStartle) / T.wakeShake
                if !reduceMotion {
                    headTilt = sin(u * Double.pi * 2.0 * 3.0) * 0.19 * (1.0 - u)
                    headYaw = sin(u * Double.pi * 2.0 * 3.0) * 0.35 * (1.0 - u)
                }
                eyeOpen = 0
                eyeMode = .sleep
            }
        }
        if petting, let p = pet {
            eyeMode = .happy
            blush = 0.62
            earBase = 0.42
            let rel = clamp((p.x - Geometry.cx) / 72.0, -1, 1)
            headTilt = rel * 0.28     // lean head warmly INTO your hand
            headYaw = rel * 0.44
            headPitch = -0.34         // press forehead gently up into your palm
            headY = -7.0
            headX = rel * 6.0
            bodyTilt = rel * 0.12
            bodyStretch = 0.045
            if !reduceMotion {
                bodyX += sin(now * 190.0) * 0.45 // purr
            }
        }

        // Second-order damped springs for silky inertial follow-through
        let wHead = waking ? 26.0 : petting ? 14.0 : 13.0
        let zHead = waking ? 0.72 : 0.84
        let wBody = waking ? 22.0 : mouseOn ? 11.5 : 9.0
        let zBody = waking ? 0.75 : 0.85
        let kHead = waking ? 28.0 : petting ? 10.0 : 9.5

        sm.headX = approach(sm.headX, headX, kHead, dt)
        sm.headY = approach(sm.headY, headY, kHead, dt)
        if waking && stT >= T.wakeStartle {
            sm.headTilt = headTilt; sp.headTilt.x = headTilt; sp.headTilt.v = 0
            sm.headYaw = headYaw; sp.headYaw.x = headYaw; sp.headYaw.v = 0
        } else {
            sm.headTilt = sp.headTilt.step(tx: headTilt, omega: wHead, zeta: zHead, dt: dt)
            sm.headYaw = sp.headYaw.step(tx: headYaw, omega: wHead, zeta: zHead, dt: dt)
        }
        sm.headPitch = sp.headPitch.step(tx: headPitch, omega: wHead, zeta: zHead, dt: dt)

        if petting {
            sm.bodyX = bodyX; sp.bodyX.x = bodyX; sp.bodyX.v = 0
        } else {
            sm.bodyX = sp.bodyX.step(tx: bodyX, omega: wBody, zeta: zBody, dt: dt)
        }
        sm.bodyY = sp.bodyY.step(tx: bodyY, omega: wBody, zeta: zBody, dt: dt)
        sm.bodyTilt = sp.bodyTilt.step(tx: bodyTilt, omega: wBody, zeta: zBody, dt: dt)
        sm.bodyStretch = sp.bodyStretch.step(tx: bodyStretch, omega: wBody, zeta: zBody, dt: dt)
        sm.bodyJolt = clamp(sp.bodyJolt.step(tx: 0, omega: 24.0, zeta: 0.46, dt: dt), -0.45, 1.2)
        sm.kbShakeY = clamp(sp.kbShakeY.step(tx: 0, omega: 36.0, zeta: 0.36, dt: dt), -0.45, 1.0)
        sm.kbTiltZ = clamp(sp.kbTiltZ.step(tx: 0, omega: 32.0, zeta: 0.38, dt: dt), -1.0, 1.0)
        sm.earL = approach(sm.earL, earBase + (earSide == .L ? twitch : 0), 18, dt)
        sm.earR = approach(sm.earR, earBase + (earSide == .R ? twitch : 0), 18, dt)
        sm.blush = approach(sm.blush, blush, 6, dt)
        sm.eyeSquint = approach(sm.eyeSquint, eyeMode == .happy ? 1.0 : 0.0, 14, dt)

        pose.headX = sm.headX
        pose.headY = sm.headY
        pose.headTilt = sm.headTilt
        pose.headYaw = sm.headYaw
        pose.headPitch = sm.headPitch
        pose.bodyX = sm.bodyX
        pose.bodyY = sm.bodyY
        pose.bodyTilt = sm.bodyTilt
        pose.bodyStretch = sm.bodyStretch
        pose.bodyJolt = sm.bodyJolt
        pose.kbShakeY = sm.kbShakeY
        pose.kbTiltZ = sm.kbTiltZ
        pose.pupilX = sm.pupilX
        pose.pupilY = sm.pupilY
        pose.pupilRound = sm.pupilRound
        pose.earL = sm.earL
        pose.earR = sm.earR
        pose.blush = sm.blush
        pose.eyeOpen = eyeOpen
        pose.eyeMode = eyeMode
        pose.eyeSquint = sm.eyeSquint
        pose.mouth = mouth
        pose.mirrored = mirrored

        // ---- paws (immediate release back to chest-ready hover; lower to desk after idle pause!)
        for (side, tgt) in [(PawSide.L, tgtL), (PawSide.R, tgtR)] {
            let targetReady = (tgt.mode == .rest && typingActive) ? 1.0 : 0.0
            let fast = tgt.mode == .key || tgt.mode == .mouse
            let tx = tgt.mode == .rest ? tgt.x + sm.bodyX * 0.25 : tgt.x
            let ty = tgt.y
            mutatePaw(side) { P in
                if hypot(tx - P.lastTx, ty - P.lastTy) > 2.5 {
                    P.travelDist = max(12.0, hypot(tx - P.s.x, ty - P.s.y))
                    P.lastTx = tx
                    P.lastTy = ty
                }
                let targetOmega = fast ? 46.0 : (targetReady > 0.5 ? 34.0 : 18.0)
                let targetZeta = fast ? 0.72 : (targetReady > 0.5 ? 0.82 : 0.88)
                P.omega = approach(P.omega, targetOmega, fast ? 72.0 : 36.0, dt)
                P.zeta = approach(P.zeta, targetZeta, fast ? 72.0 : 36.0, dt)
                P.s.step(tx: tx, ty: ty, omega: P.omega, zeta: P.zeta, dt: dt)
                let dist = hypot(tx - P.s.x, ty - P.s.y)
                let speed = hypot(P.s.vx, P.s.vy)
                var arcLift = 0.0
                if P.travelDist > 6.0 && dist > 1.0 {
                    let progress = clamp(1.0 - dist / P.travelDist, 0, 1)
                    arcLift = sin(pow(progress, 0.72) * Double.pi) * clamp(P.travelDist / 34.0, 0.35, 1.15)
                }
                let speedLift = clamp(speed / 420.0, 0, 1)
                let targetLift = max(arcLift, speedLift * 0.85)
                P.lift = approach(P.lift, targetLift, 32, dt)
                let hitAge = now - P.lastHitT
                var targetPress = 0.0
                if tgt.mode == .key {
                    targetPress = smoothstep(13.0, 2.5, dist) * (1.0 - smoothstep(0.05, 0.35, P.ready))
                } else if side == mousePaw && tgt.mode == .mouse && hitAge < 0.14 {
                    targetPress = sin(clamp(1.0 - hitAge / 0.14, 0, 1) * Double.pi)
                }
                P.press = approach(P.press, targetPress, 58, dt)
                let readyRate = targetReady > 0.5 ? 34.0 : (tgt.mode == .key ? 46.0 : 8.5)
                P.ready = approach(P.ready, targetReady, readyRate, dt)
            }
            let P = getPaw(side)
            let pawPose = PawPose(x: P.s.x, y: P.s.y, lift: P.lift, press: P.press, ready: P.ready)
            if side == .L {
                pose.paws.L = pawPose
            } else {
                pose.paws.R = pawPose
            }
        }

        // ---- mouse
        mouseOff.tx = approach(mouseOff.tx, 0, 1.6, dt)
        mouseOff.ty = approach(mouseOff.ty, 0, 1.6, dt)
        mouseOff.x = approach(mouseOff.x, mouseOff.tx, 18, dt)
        mouseOff.y = approach(mouseOff.y, mouseOff.ty, 18, dt)
        btnLitLeft = buttons.left ? 1 : approach(btnLitLeft, 0, 14, dt)
        btnLitRight = buttons.right ? 1 : approach(btnLitRight, 0, 14, dt)
        btnLitMiddle = buttons.middle ? 1 : approach(btnLitMiddle, 0, 14, dt)
        wheel += wheelV * dt * 10.0
        wheelV = approach(wheelV, 0, 8, dt)
        pose.mouse = MousePose(
            dx: mouseOff.x,
            dy: mouseOff.y,
            left: btnLitLeft,
            right: btnLitRight,
            middle: btnLitMiddle,
            wheel: wheel
        )

        // ---- lit keys
        var litKeys: [String: Double] = [:]
        for (id, lvl) in keyFade {
            let v = approach(lvl, 0, 12, dt)
            if v < 0.02 {
                keyFade.removeValue(forKey: id)
            } else {
                keyFade[id] = v
                litKeys[id] = v
            }
        }
        for id in held.keys {
            litKeys[id] = 1.0
        }
        pose.keys = litKeys

        // ---- labels
        labels.removeAll { l in
            if let rel = l.released {
                return now - rel >= T.labelHold + T.labelFade
            }
            return false
        }
        pose.labels = labels.map { l in
            let age = now - l.born
            let s = easeOutBack(clamp(age / 0.14, 0, 1)) * 0.9 + 0.1
            var a = clamp(age / 0.05, 0, 1)
            var rise = 0.0
            if let rel = l.released {
                let r = now - rel
                let f = clamp((r - T.labelHold) / T.labelFade, 0, 1)
                a *= 1.0 - f
                rise = reduceMotion ? 0 : f * 6.0
            }
            return LabelPose(text: l.text, x: l.x, y: l.y - rise, s: s, a: a)
        }

        // ---- Zs while sleeping
        if sleeping && stT > 2 && now > nextZ {
            zs.append(ZParticle(t0: now, x0: Geometry.cx + 76, y0: 98 + sm.headY, wob: rand(0, 6)))
            nextZ = now + 1.35
        }
        zs.removeAll { z in
            !(now - z.t0 < 3.2 && (sleeping || now - z.t0 < 0.4))
        }
        pose.zs = zs.map { z in
            let u = (now - z.t0) / 3.2
            let dx = reduceMotion ? 16.0 : u * 46.0 + sin(u * 6.0 + z.wob) * 4.0
            let dy = reduceMotion ? -20.0 : -u * 64.0
            let r = reduceMotion ? 0.0 : sin(u * 5.0 + z.wob) * 0.18
            return ZPose(
                x: z.x0 + dx,
                y: z.y0 + dy,
                s: 8.0 + u * 12.0,
                a: clamp(u * 6.0, 0, 1) * clamp((1.0 - u) * 2.5, 0, 1),
                r: r
            )
        }
        let noseTarget = (sleeping && stT > 3) ? (sin(now * 2.0 * Double.pi / 3.4) + 1.0) / 2.0 : 0.0
        sm.noseBubble = approach(sm.noseBubble, noseTarget, 6, dt)
        pose.noseBubble = sm.noseBubble

        // ---- hearts while petting
        if petting, let p = pet, now > nextHeart {
            hearts.append(HeartParticle(
                t0: now,
                x0: clamp(p.x, Geometry.cx - 56, Geometry.cx + 56) + rand(-14, 14),
                y0: 56,
                dir: rand(-1, 1)
            ))
            nextHeart = now + 0.55
        }
        hearts.removeAll { now - $0.t0 >= 1.6 }
        pose.hearts = hearts.map { h in
            let u = (now - h.t0) / 1.6
            let dx = reduceMotion ? 0.0 : h.dir * u * 18.0
            let dy = reduceMotion ? -14.0 : -u * 44.0
            return HeartPose(
                x: h.x0 + dx,
                y: h.y0 + dy,
                s: 8.0 + 5.0 * min(1.0, u * 4.0),
                a: clamp(u * 8.0, 0, 1) * (1.0 - u)
            )
        }

        // ---- daydream thought bubble (fish!) cycles 9 s on / 12 s off
        let cyc = dreaming ? (stT - 3.0).truncatingRemainder(dividingBy: 21.0) : -1.0
        let thoughtTarget = (dreaming && stT > 3.0 && cyc < 9.0) ? 1.0 : 0.0
        sm.thought = approach(sm.thought, thoughtTarget, 4, dt)
        pose.thought = sm.thought
        pose.thoughtBob = reduceMotion ? 0.0 : sin(now * 1.4) * 2.5

        pose.state = st
        return pose
    }
}

// MARK: - Hit tests (synced with demo/src/brain.js)

func hitTestHead(x: Double, y: Double, pose: Pose?) -> Bool {
    let hx = Geometry.cx + (pose?.bodyX ?? 0) * 0.65 + (pose?.headX ?? 0)
    let hy = 114.0 + (pose?.bodyY ?? 0) + (pose?.headY ?? 0)
    let dx = (x - hx) / 78.0
    let dy = (y - hy) / 72.0
    return dx * dx + dy * dy <= 1.0
}

func hitTestScene(x xIn: Double, y: Double, pose: Pose?, showMat: Bool = true) -> Bool {
    let x = (pose?.mirrored == true) ? (Geometry.scene.w - xIn) : xIn
    if hitTestHead(x: x, y: y, pose: pose) { return true }
    let bx = Geometry.cx + (pose?.bodyX ?? 0) * 0.6
    if y > Geometry.cat.head.cy - 68 && y < Geometry.cat.body.bottom + 8 && abs(x - bx) < 92 {
        return true // ears + body
    }
    if showMat && x > 32 && x < 448 && y > 324 && y < 408 {
        return true // mat / keyboard / mouse
    }
    if !showMat && x > 84 && x < 404 && y > 332 && y < 404 {
        return true // keyboard / mouse without mat
    }
    if x > 26 && x < 160 && y > 210 && y < 332 {
        return true // tail zone
    }
    return false
}
