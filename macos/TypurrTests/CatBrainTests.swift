import XCTest
@testable import Typurr

final class CatBrainTests: XCTestCase {
    private func run(_ b: CatBrain, _ seconds: Double) {
        var t = 0.0
        while t < seconds - 1e-9 {
            b.tick(1.0 / 60.0)
            t += 1.0 / 60.0
        }
    }

    private func near(_ paw: PawPose, _ x: Double, _ y: Double, tol: Double = 4) -> Bool {
        hypot(paw.x - x, paw.y - y) <= tol
    }

    private func fresh(
        timing: Timing = .defaults,
        mirrored: Bool = false,
        privacy: Bool = false,
        reduceMotion: Bool = false
    ) -> CatBrain {
        let b = CatBrain(
            timing: timing,
            mirrored: mirrored,
            privacy: privacy,
            reduceMotion: reduceMotion,
            random: { 0.5 }
        )
        b.nextBlink = 1e9
        b.nextEar = 1e9
        return b
    }

    func testLeftHandKeyMovesScreenLeftPawLightsItAndShowsLabel() {
        let b = fresh()
        b.keyDown("q", label: "Q")
        run(b, 0.15)
        let q = Geometry.keyById["q"]!
        XCTAssertTrue(near(b.pose.paws.L, q.cx, q.cy + 1), "pawL=\(b.pose.paws.L)")
        XCTAssertTrue(near(b.pose.paws.R, Geometry.pawRest.R.x, Geometry.pawRest.R.y), "right paw stays home")
        XCTAssertEqual(b.pose.keys["q"], 1)
        XCTAssertEqual(b.pose.labels.map(\.text), ["Q"])
        XCTAssertGreaterThan(b.pose.paws.L.press, 0.8, "paw is pressing")
    }

    func testRightHandKeyUsesScreenRightPawTwoHandsAtOnce() {
        let b = fresh()
        b.keyDown("a", label: "A")
        b.keyDown("l", label: "L")
        run(b, 0.15)
        let a = Geometry.keyById["a"]!
        let l = Geometry.keyById["l"]!
        XCTAssertTrue(near(b.pose.paws.L, a.cx, a.cy + 1))
        XCTAssertTrue(near(b.pose.paws.R, l.cx, l.cy + 1))
    }

    func testReleaseLabelLingersThenFadesKeyGlowFadesPawGoesHome() {
        let b = fresh()
        b.keyDown("f", label: "F")
        run(b, 0.1)
        b.keyUp("f")
        run(b, 0.2)
        XCTAssertEqual(b.pose.labels.count, 1, "label still visible during labelHold")
        run(b, 0.6)
        XCTAssertEqual(b.pose.labels.count, 0)
        XCTAssertEqual(b.pose.keys.count, 0)
        run(b, 1.0)
        XCTAssertTrue(near(b.pose.paws.L, Geometry.pawRest.L.x, Geometry.pawRest.L.y))
    }

    func testKeyAutoRepeatDoesNotStack() {
        let b = fresh()
        b.keyDown("e", label: "E")
        b.keyDown("e", label: "E")
        b.keyDown("e", label: "E")
        XCTAssertEqual(b.held.count, 1)
        XCTAssertEqual(b.labels.count, 1)
    }

    func testMouseActivityPutsRightPawOnMouseButtonLightsLingerThenHome() {
        let b = fresh()
        b.mouseMoved(dx: 10, dy: 0)
        b.mouseButton(.left, down: true)
        run(b, 0.2)
        XCTAssertTrue(near(b.pose.paws.R, Geometry.mouse.x + b.mouseOff.x - 1, Geometry.mouse.y + b.mouseOff.y - 7, tol: 6))
        XCTAssertEqual(b.pose.mouse.left, 1)
        b.mouseButton(.left, down: false)
        run(b, 1.0)
        XCTAssertLessThan(b.pose.mouse.left, 0.05)
        XCTAssertTrue(near(b.pose.paws.R, Geometry.mouse.x + b.mouseOff.x - 1, Geometry.mouse.y + b.mouseOff.y - 7, tol: 6), "still on mouse during linger")
        run(b, 3.0)
        XCTAssertTrue(near(b.pose.paws.R, Geometry.pawRest.R.x, Geometry.pawRest.R.y), "back home after mouseLinger")
    }

    func testHoldingMouseRightHandKeysTypedByLeftPaw() {
        let b = fresh()
        b.mouseButton(.left, down: true)
        b.keyDown("j", label: "J")
        run(b, 0.2)
        let j = Geometry.keyById["j"]!
        XCTAssertTrue(near(b.pose.paws.L, j.cx, j.cy + 1), "left paw reached over")
        XCTAssertGreaterThan(b.pose.paws.R.x, Geometry.mouse.x - 30, "right paw stayed on mouse")
    }

    func testRightHandKeyWithoutHeldButtonPullsPawOffMouse() {
        let b = fresh()
        b.mouseMoved(dx: 5, dy: 5)
        run(b, 0.2)
        b.keyDown("k", label: "K")
        run(b, 0.2)
        let k = Geometry.keyById["k"]!
        XCTAssertTrue(near(b.pose.paws.R, k.cx, k.cy + 1))
    }

    func testSpaceRightPawNormallyLeftPawWhileMouseInUse() {
        let b = fresh()
        b.keyDown("space", label: "space")
        run(b, 0.2)
        XCTAssertTrue(b.pose.paws.R.y > 360 && b.pose.paws.L.y < 330)
        b.keyUp("space")
        run(b, 0.5)
        b.mouseMoved(dx: 4, dy: 0)
        b.keyDown("space", label: "space")
        run(b, 0.2)
        XCTAssertGreaterThan(b.pose.paws.L.y, 360, "left thumb")
    }

    func testScrollSpinsWheel() {
        let b = fresh()
        let w0 = b.pose.mouse.wheel
        b.scroll(120)
        run(b, 0.3)
        XCTAssertNotEqual(b.pose.mouse.wheel, w0)
    }

    func testLeftHandedMirroredUserLeftHandStillDrivesScreenLeftPaw() {
        let b = fresh(mirrored: true)
        b.keyDown("q", label: "Q")
        run(b, 0.15)
        let q = Geometry.keyRect(Geometry.keyById["q"]!, mirrored: true)
        XCTAssertTrue(near(b.pose.paws.R, q.cx, q.cy + 1))
        let screenX = Geometry.scene.w - b.pose.paws.R.x
        XCTAssertLessThan(screenX, Geometry.scene.w / 2.0, "appears on the left of the screen")
    }

    func testPrivacyModeNoKeyIdentityNoLabelsNoLitKeys() {
        let b = fresh(privacy: true)
        b.keyDown("q", label: "Q")
        run(b, 0.15)
        XCTAssertEqual(b.held.count, 0)
        XCTAssertEqual(b.pose.labels.count, 0)
        XCTAssertEqual(b.pose.keys.count, 0)
        XCTAssertGreaterThan(b.pose.paws.L.y, 320, "left paw tapped somewhere on the keyboard")
        b.keyUp("q")
        run(b, 1.0)
        XCTAssertTrue(near(b.pose.paws.L, Geometry.pawRest.L.x, Geometry.pawRest.L.y))
    }

    func testIdleDaydreamThenSleepWithZsThenWakeOnInput() {
        var t = Timing.defaults
        t.daydreamAfter = 2
        t.sleepAfter = 5
        let b = fresh(timing: t)
        run(b, 2.2)
        XCTAssertEqual(b.state, .daydream)
        run(b, 3.0 + 6.0)
        XCTAssertEqual(b.state, .sleep)
        XCTAssertEqual(b.pose.eyeMode, .sleep)
        XCTAssertGreaterThan(b.pose.zs.count, 0, "Zs floating")
        XCTAssertGreaterThan(b.pose.tail.down, 0.9, "tail lies down")
        b.keyDown("a", label: "A")
        run(b, 0.1)
        XCTAssertEqual(b.state, .waking)
        XCTAssertEqual(b.pose.eyeMode, .wide)
        run(b, 1.0)
        XCTAssertEqual(b.state, .awake)
    }

    func testSleepAfterZeroNeverSleeps() {
        var t = Timing.defaults
        t.daydreamAfter = 1
        t.sleepAfter = 0
        let b = fresh(timing: t)
        run(b, 30)
        XCTAssertEqual(b.state, .daydream)
    }

    func testPetHoldingOnHeadMakesHappyEyesAndHeartsReleaseRestores() {
        let b = fresh()
        XCTAssertTrue(hitTestHead(x: Geometry.cx, y: Geometry.cat.head.cy, pose: b.pose))
        XCTAssertFalse(hitTestHead(x: Geometry.cx, y: 380, pose: b.pose))
        b.petStart(Geometry.cx + 20, 130)
        run(b, 1.0)
        XCTAssertEqual(b.pose.eyeMode, .happy)
        XCTAssertGreaterThan(b.pose.hearts.count, 0)
        b.petEnd()
        run(b, 0.5)
        XCTAssertEqual(b.pose.eyeMode, .open)
    }

    func testEyesFollowPointerPupilsRoundWhenCloseSlitWhenFar() {
        let b = fresh()
        b.pointerAt(Geometry.cx + 2000, 160)
        run(b, 1.0)
        XCTAssertTrue(b.pose.pupilX > 0.9 && b.pose.pupilRound < 0.3)
        b.pointerAt(Geometry.cx - 60, 220)
        run(b, 1.0)
        XCTAssertTrue(b.pose.pupilX < 0 && b.pose.pupilRound > 0.9)
    }

    func testClearAllReleasesEveryKeyAndButton() {
        let b = fresh()
        b.keyDown("a", label: "A")
        b.keyDown("k", label: "K")
        b.mouseButton(.right, down: true)
        b.clearAll()
        run(b, 0.5)
        XCTAssertEqual(b.held.count, 0)
        XCTAssertEqual(b.buttons.right, false)
    }

    func testHitTestSceneCoversCatAndDeskNotEmptyCorners() {
        let pose = Pose.defaultPose()
        XCTAssertTrue(hitTestScene(x: Geometry.cx, y: 150, pose: pose))
        XCTAssertTrue(hitTestScene(x: 400, y: 350, pose: pose))
        XCTAssertFalse(hitTestScene(x: 5, y: 5, pose: pose))
        XCTAssertFalse(hitTestScene(x: 470, y: 100, pose: pose))
    }

    func testAdaptiveTargetFPSAndReduceMotion() {
        let b = fresh()
        run(b, 0.5)
        XCTAssertEqual(b.targetFPS, 60)

        b.keyDown("q", label: "Q")
        run(b, 0.05)
        XCTAssertTrue(b.isBusy)
        XCTAssertEqual(b.targetFPS, 60)

        b.setOptions(reduceMotion: true)
        XCTAssertEqual(b.targetFPS, 30)
        b.keyUp("q")
        run(b, 2.0)

        b.forceState(.sleep)
        run(b, 5.0)
        XCTAssertEqual(b.state, .sleep)
        XCTAssertEqual(b.targetFPS, 15)

        b.setOptions(reduceMotion: false)
        XCTAssertEqual(b.targetFPS, 30)
    }

    func testTypingMakesCatLookDownAtKeyboard() {
        let b = fresh()
        b.pointerAt(Geometry.cx, -300)
        run(b, 1.0)
        XCTAssertLessThan(b.pose.pupilY, -0.5)
        XCTAssertLessThan(b.pose.headPitch, -0.2)

        b.keyDown("q", label: "Q")
        run(b, 0.35)
        XCTAssertGreaterThan(b.pose.pupilY, 0.5)
        XCTAssertGreaterThan(b.pose.headPitch, 0.3)
        XCTAssertLessThan(b.pose.pupilX, 0)

        b.keyUp("q")
        run(b, 2.0)
        XCTAssertLessThan(b.pose.pupilY, -0.5)
        XCTAssertLessThan(b.pose.headPitch, -0.2)
    }
}
