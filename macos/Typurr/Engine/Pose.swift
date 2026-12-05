import Foundation

enum CatState: String, Codable, Equatable {
    case awake
    case daydream
    case sleep
    case waking

    var menuLabel: String {
        switch self {
        case .awake, .waking: return "awake"
        case .daydream: return "daydreaming"
        case .sleep: return "asleep"
        }
    }
}

enum EyeMode: String, Codable, Equatable {
    case open
    case happy
    case sleep
    case wide
}

enum MouthMode: String, Codable, Equatable {
    case w
    case o
}

struct PawPose: Codable, Equatable {
    var x: Double
    var y: Double
    var lift: Double
    var press: Double
    var ready: Double = 0

    init(x: Double, y: Double, lift: Double, press: Double, ready: Double = 0) {
        self.x = x
        self.y = y
        self.lift = lift
        self.press = press
        self.ready = ready
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        lift = try c.decode(Double.self, forKey: .lift)
        press = try c.decode(Double.self, forKey: .press)
        ready = try c.decodeIfPresent(Double.self, forKey: .ready) ?? 0
    }
}

struct PawsPose: Codable, Equatable {
    var L: PawPose
    var R: PawPose
}

struct TailPose: Codable, Equatable {
    var down: Double
    var phase: Double
    var energy: Double
}

struct MousePose: Codable, Equatable {
    var dx: Double
    var dy: Double
    var left: Double
    var right: Double
    var middle: Double
    var wheel: Double
}

struct LabelPose: Codable, Equatable {
    var text: String
    var x: Double
    var y: Double
    var s: Double
    var a: Double
}

struct ZPose: Codable, Equatable {
    var x: Double
    var y: Double
    var s: Double
    var a: Double
    var r: Double
}

struct HeartPose: Codable, Equatable {
    var x: Double
    var y: Double
    var s: Double
    var a: Double
}

struct Pose: Codable, Equatable {
    var breath: Double
    var breathAmp: Double
    var bodyX: Double
    var bodyY: Double
    var bodyTilt: Double
    var bodyStretch: Double
    var bodyJolt: Double
    var kbShakeY: Double
    var kbTiltZ: Double
    var headX: Double
    var headY: Double
    var headTilt: Double
    var headYaw: Double
    var headPitch: Double
    var eyeOpen: Double
    var eyeMode: EyeMode
    var eyeSquint: Double
    var pupilX: Double
    var pupilY: Double
    var pupilRound: Double
    var earL: Double
    var earR: Double
    var blush: Double
    var mouth: MouthMode
    var paws: PawsPose
    var tail: TailPose
    var mouse: MousePose
    var keys: [String: Double]
    var labels: [LabelPose]
    var zs: [ZPose]
    var hearts: [HeartPose]
    var thought: Double
    var thoughtBob: Double
    var noseBubble: Double
    var mirrored: Bool
    var state: CatState

    static func defaultPose() -> Pose {
        return Pose(
            breath: 0,
            breathAmp: 0.010,
            bodyX: 0, bodyY: 0, bodyTilt: 0, bodyStretch: 0, bodyJolt: 0,
            kbShakeY: 0, kbTiltZ: 0,
            headX: 0, headY: 0, headTilt: 0, headYaw: 0, headPitch: 0,
            eyeOpen: 1,
            eyeMode: .open,
            eyeSquint: 0,
            pupilX: 0, pupilY: 0,
            pupilRound: 0.2,
            earL: 0, earR: 0,
            blush: 0.0,
            mouth: .w,
            paws: PawsPose(
                L: PawPose(x: Geometry.pawRest.L.x, y: Geometry.pawRest.L.y, lift: 0, press: 0),
                R: PawPose(x: Geometry.pawRest.R.x, y: Geometry.pawRest.R.y, lift: 0, press: 0)
            ),
            tail: TailPose(down: 0, phase: 0, energy: 1),
            mouse: MousePose(dx: 0, dy: 0, left: 0, right: 0, middle: 0, wheel: 0),
            keys: [:],
            labels: [],
            zs: [],
            hearts: [],
            thought: 0,
            thoughtBob: 0,
            noseBubble: 0,
            mirrored: false,
            state: .awake
        )
    }

    init(
        breath: Double,
        breathAmp: Double,
        bodyX: Double,
        bodyY: Double,
        bodyTilt: Double,
        bodyStretch: Double = 0,
        bodyJolt: Double = 0,
        kbShakeY: Double = 0,
        kbTiltZ: Double = 0,
        headX: Double,
        headY: Double,
        headTilt: Double,
        headYaw: Double = 0,
        headPitch: Double = 0,
        eyeOpen: Double,
        eyeMode: EyeMode,
        eyeSquint: Double = 0,
        pupilX: Double,
        pupilY: Double,
        pupilRound: Double,
        earL: Double,
        earR: Double,
        blush: Double,
        mouth: MouthMode,
        paws: PawsPose,
        tail: TailPose,
        mouse: MousePose,
        keys: [String: Double],
        labels: [LabelPose],
        zs: [ZPose],
        hearts: [HeartPose],
        thought: Double,
        thoughtBob: Double,
        noseBubble: Double,
        mirrored: Bool,
        state: CatState = .awake
    ) {
        self.breath = breath
        self.breathAmp = breathAmp
        self.bodyX = bodyX
        self.bodyY = bodyY
        self.bodyTilt = bodyTilt
        self.bodyStretch = bodyStretch
        self.bodyJolt = bodyJolt
        self.kbShakeY = kbShakeY
        self.kbTiltZ = kbTiltZ
        self.headX = headX
        self.headY = headY
        self.headTilt = headTilt
        self.headYaw = headYaw
        self.headPitch = headPitch
        self.eyeOpen = eyeOpen
        self.eyeMode = eyeMode
        self.eyeSquint = eyeSquint
        self.pupilX = pupilX
        self.pupilY = pupilY
        self.pupilRound = pupilRound
        self.earL = earL
        self.earR = earR
        self.blush = blush
        self.mouth = mouth
        self.paws = paws
        self.tail = tail
        self.mouse = mouse
        self.keys = keys
        self.labels = labels
        self.zs = zs
        self.hearts = hearts
        self.thought = thought
        self.thoughtBob = thoughtBob
        self.noseBubble = noseBubble
        self.mirrored = mirrored
        self.state = state
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        breath = try c.decode(Double.self, forKey: .breath)
        breathAmp = try c.decode(Double.self, forKey: .breathAmp)
        bodyX = try c.decode(Double.self, forKey: .bodyX)
        bodyY = try c.decode(Double.self, forKey: .bodyY)
        bodyTilt = try c.decode(Double.self, forKey: .bodyTilt)
        bodyStretch = try c.decodeIfPresent(Double.self, forKey: .bodyStretch) ?? 0
        bodyJolt = try c.decodeIfPresent(Double.self, forKey: .bodyJolt) ?? 0
        kbShakeY = try c.decodeIfPresent(Double.self, forKey: .kbShakeY) ?? 0
        kbTiltZ = try c.decodeIfPresent(Double.self, forKey: .kbTiltZ) ?? 0
        headX = try c.decode(Double.self, forKey: .headX)
        headY = try c.decode(Double.self, forKey: .headY)
        headTilt = try c.decode(Double.self, forKey: .headTilt)
        headYaw = try c.decodeIfPresent(Double.self, forKey: .headYaw) ?? 0
        headPitch = try c.decodeIfPresent(Double.self, forKey: .headPitch) ?? 0
        eyeOpen = try c.decode(Double.self, forKey: .eyeOpen)
        eyeMode = try c.decode(EyeMode.self, forKey: .eyeMode)
        eyeSquint = try c.decodeIfPresent(Double.self, forKey: .eyeSquint) ?? (eyeMode == .happy ? 1 : 0)
        pupilX = try c.decode(Double.self, forKey: .pupilX)
        pupilY = try c.decode(Double.self, forKey: .pupilY)
        pupilRound = try c.decode(Double.self, forKey: .pupilRound)
        earL = try c.decode(Double.self, forKey: .earL)
        earR = try c.decode(Double.self, forKey: .earR)
        blush = try c.decode(Double.self, forKey: .blush)
        mouth = try c.decode(MouthMode.self, forKey: .mouth)
        paws = try c.decode(PawsPose.self, forKey: .paws)
        tail = try c.decode(TailPose.self, forKey: .tail)
        mouse = try c.decode(MousePose.self, forKey: .mouse)
        keys = try c.decode([String: Double].self, forKey: .keys)
        labels = try c.decode([LabelPose].self, forKey: .labels)
        zs = try c.decode([ZPose].self, forKey: .zs)
        hearts = try c.decode([HeartPose].self, forKey: .hearts)
        thought = try c.decode(Double.self, forKey: .thought)
        thoughtBob = try c.decode(Double.self, forKey: .thoughtBob)
        noseBubble = try c.decode(Double.self, forKey: .noseBubble)
        mirrored = try c.decode(Bool.self, forKey: .mirrored)
        state = try c.decodeIfPresent(CatState.self, forKey: .state) ?? .awake
    }
}
