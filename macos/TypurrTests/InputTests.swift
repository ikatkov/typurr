import CoreGraphics
import XCTest
@testable import Typurr

final class InputTests: XCTestCase {
    func testModifierIsDownDistinguishesLeftAndRight() {
        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3B, CGEventFlags(rawValue: 0x0000_0001))) // left ctrl
        XCTAssertFalse(KeyboardMonitor.modifierIsDown(0x3E, CGEventFlags(rawValue: 0x0000_0001))) // right ctrl
        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3E, CGEventFlags(rawValue: 0x0000_2000))) // right ctrl

        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x38, CGEventFlags(rawValue: 0x0000_0002))) // left shift
        XCTAssertFalse(KeyboardMonitor.modifierIsDown(0x3C, CGEventFlags(rawValue: 0x0000_0002)))
        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3C, CGEventFlags(rawValue: 0x0000_0004))) // right shift

        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x37, CGEventFlags(rawValue: 0x0000_0008))) // left cmd
        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x36, CGEventFlags(rawValue: 0x0000_0010))) // right cmd

        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3A, CGEventFlags(rawValue: 0x0000_0020))) // left opt
        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3D, CGEventFlags(rawValue: 0x0000_0040))) // right opt

        XCTAssertTrue(KeyboardMonitor.modifierIsDown(0x3F, .maskSecondaryFn)) // Fn
        XCTAssertFalse(KeyboardMonitor.modifierIsDown(0x3F, []))
    }

    func testInputRouterEnforcesPrivacyBeforeBrain() {
        let suiteName = "app.typurr.tests.input.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = Settings(defaults: defaults)
        settings.privacyMode = true
        // Brain privacy flag deliberately false to prove router enforces privacy BEFORE brain!
        let brain = CatBrain(privacy: false, random: { 0.5 })
        brain.nextBlink = 1e9
        brain.nextEar = 1e9

        let router = InputRouter(labels: LayoutLabels(), brain: brain, settings: settings)
        router.handleKey(code: 0x0C, isDown: true) // Q
        for _ in 0..<10 { brain.tick(1.0 / 60.0) }

        XCTAssertTrue(brain.held.isEmpty, "Brain must never receive key IDs when privacy mode is on")
        XCTAssertTrue(brain.pose.keys.isEmpty, "No key should light up in privacy mode")
        XCTAssertTrue(brain.pose.labels.isEmpty, "No label should appear in privacy mode")
        XCTAssertGreaterThan(brain.pose.paws.L.y, 320, "Left paw should still tap vaguely")

        router.handleKey(code: 0x0C, isDown: false)
        for _ in 0..<60 { brain.tick(1.0 / 60.0) }
        XCTAssertLessThan(hypot(brain.pose.paws.L.x - Geometry.pawRest.L.x, brain.pose.paws.L.y - Geometry.pawRest.L.y), 4)
    }

    func testInputRouterNormalModeRespectsShowLabelsToggle() {
        let suiteName = "app.typurr.tests.labels.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = Settings(defaults: defaults)
        settings.privacyMode = false
        settings.showLabels = false

        let brain = CatBrain(random: { 0.5 })
        brain.nextBlink = 1e9
        brain.nextEar = 1e9
        let router = InputRouter(labels: LayoutLabels(), brain: brain, settings: settings)

        router.handleKey(code: 0x00, isDown: true) // A
        for _ in 0..<10 { brain.tick(1.0 / 60.0) }
        XCTAssertEqual(brain.pose.keys["a"], 1)
        XCTAssertTrue(brain.pose.labels.isEmpty, "Labels suppressed when showLabels is false")

        router.handleKey(code: 0x00, isDown: false)
        settings.showLabels = true
        router.handleKey(code: 0x0C, isDown: true) // Q
        for _ in 0..<10 { brain.tick(1.0 / 60.0) }
        XCTAssertEqual(brain.pose.labels.count, 1)
    }

    func testLayoutLabelsPreservesSymbols() {
        let labels = LayoutLabels()
        XCTAssertEqual(labels.label(for: 0x37, fallback: "⌘"), "⌘")
        XCTAssertEqual(labels.label(for: 0x31, fallback: "space"), "space")
        XCTAssertEqual(labels.label(for: 0x24, fallback: "⏎"), "⏎")
        XCTAssertEqual(labels.label(for: 0x33, fallback: "⌫"), "⌫")
    }
}
