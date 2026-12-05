import AppKit
import XCTest
@testable import Typurr

final class WindowAndSettingsTests: XCTestCase {
    func testSettingsPersistenceAndDefaults() {
        let suiteName = "app.typurr.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = Settings(defaults: defaults)
        XCTAssertEqual(s1.coatId, "tuxedo")
        XCTAssertEqual(s1.themeId, "oat")
        XCTAssertEqual(s1.sizePreset, .small)
        XCTAssertEqual(s1.opacity, 1.0)
        XCTAssertFalse(s1.locked)
        XCTAssertFalse(s1.privacyMode)
        XCTAssertEqual(s1.daydreamAfter, 45)
        XCTAssertEqual(s1.sleepAfter, 180)

        s1.coatId = "calico"
        s1.themeId = "midnight"
        s1.sizePreset = .large
        s1.opacity = 0.6
        s1.locked = true
        s1.privacyMode = true
        s1.leftHanded = true
        s1.saveWindowOrigin(NSPoint(x: 123, y: 456), for: "fp1")

        let s2 = Settings(defaults: defaults)
        XCTAssertEqual(s2.coatId, "calico")
        XCTAssertEqual(s2.themeId, "midnight")
        XCTAssertEqual(s2.sizePreset, .large)
        XCTAssertEqual(s2.opacity, 0.6, accuracy: 0.001)
        XCTAssertTrue(s2.locked)
        XCTAssertTrue(s2.privacyMode)
        XCTAssertTrue(s2.leftHanded)
        XCTAssertEqual(s2.savedWindowOrigin(for: "fp1"), NSPoint(x: 123, y: 456))
    }

    func testCatPanelNeverBecomesKeyOrMain() {
        let panel = CatPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 263))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
    }

    func testSizePresetAspectRatio() {
        for preset in CatSizePreset.allCases {
            let ratio = Double(preset.heightPoints) / Double(preset.widthPoints)
            XCTAssertEqual(ratio, 420.0 / 480.0, accuracy: 0.01)
        }
    }

    func testCustomCoatAndThemeSurviveRelaunchAndAppearInMenu() {
        let suiteName = "app.typurr.tests.custom.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = Settings(defaults: defaults)
        let customCoat = Coat(
            id: "custom-matcha-cat",
            name: "Matcha Cat",
            base: "#9fc2b2",
            ink: nil,
            belly: "#fffdf8",
            blaze: true,
            socks: nil,
            stripes: "#5a8272",
            patches: nil,
            points: nil,
            eyes: .odd("#78bff0", "#e9c23d"),
            nose: "#ef8786",
            innerEar: "#f7c3c6",
            whisker: "#ffffff"
        )
        var customTheme = Themes.defaultTheme
        customTheme.id = "custom-cyber"
        customTheme.name = "Cyber Desk"
        customTheme.keyLit = "#00ffaa"

        s1.customCoats.append(customCoat)
        s1.coatId = customCoat.id
        s1.customThemes.append(customTheme)
        s1.themeId = customTheme.id

        // Simulate relaunch with fresh Settings reading same UserDefaults
        let s2 = Settings(defaults: defaults)
        XCTAssertEqual(s2.customCoats, [customCoat])
        XCTAssertEqual(s2.activeCoat, customCoat)
        XCTAssertEqual(s2.customThemes, [customTheme])
        XCTAssertEqual(s2.activeTheme, customTheme)

        // Verify menu bar lists custom coat and custom theme with checkmarks
        let menuBar = MenuBarController(settings: s2)
        menuBar.rebuildMenu()
        let coatSubmenu = menuBar.menu.item(withTitle: "Coat")?.submenu
        let coatItem = coatSubmenu?.item(withTitle: "Matcha Cat")
        XCTAssertNotNil(coatItem)
        XCTAssertEqual(coatItem?.state, .on)

        let deskSubmenu = menuBar.menu.item(withTitle: "Desk")?.submenu
        let deskItem = deskSubmenu?.item(withTitle: "Cyber Desk")
        XCTAssertNotNil(deskItem)
        XCTAssertEqual(deskItem?.state, .on)
    }

    func testCustomHotkeysSurviveRelaunch() {
        let suiteName = "app.typurr.tests.hotkeys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = Settings(defaults: defaults)
        let customCombo = HotKeyCombo(keyCode: 0x00, carbonModifiers: HotKeyCombo.defaultToggleLock.carbonModifiers)
        s1.hotkeyToggleLock = customCombo

        let s2 = Settings(defaults: defaults)
        XCTAssertEqual(s2.hotkeyToggleLock, customCombo)
    }
}
