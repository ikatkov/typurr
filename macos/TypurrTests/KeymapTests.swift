import XCTest
@testable import Typurr

final class KeymapTests: XCTestCase {
    func testEveryInputMapsToDrawnKeyAndCodesAreUnique() {
        let km = Keymap.shared
        let drawn = Set(km.rows.flatMap { $0.map(\.id) })
        var webSet = Set<String>()
        var macSet = Set<UInt16>()

        XCTAssertFalse(km.inputMap.isEmpty)
        for entry in km.inputMap {
            XCTAssertTrue(drawn.contains(entry.key), "\(entry.web) -> \(entry.key) not drawn")
            XCTAssertFalse(webSet.contains(entry.web), "dup web \(entry.web)")
            webSet.insert(entry.web)
            if let mac = entry.mac {
                XCTAssertFalse(macSet.contains(mac), "dup mac 0x\(String(mac, radix: 16)) (\(entry.web))")
                macSet.insert(mac)
            }
        }
    }

    func testHandsMatchExpectedSplit() {
        let km = Keymap.shared
        XCTAssertEqual(km.hand(of: "q"), .left)
        XCTAssertEqual(km.hand(of: "t"), .left)
        XCTAssertEqual(km.hand(of: "lshift"), .left)
        XCTAssertEqual(km.hand(of: "lcmd"), .left)

        XCTAssertEqual(km.hand(of: "y"), .right)
        XCTAssertEqual(km.hand(of: "p"), .right)
        XCTAssertEqual(km.hand(of: "return"), .right)
        XCTAssertEqual(km.hand(of: "rcmd"), .right)
        XCTAssertEqual(km.hand(of: "fn"), .right)

        XCTAssertEqual(km.hand(of: "space"), .thumb)
    }

    func testGeometryKeysMatchRows() {
        let rowCount = Keymap.shared.rows.flatMap { $0 }.count
        XCTAssertEqual(Geometry.keys.count, rowCount)
        XCTAssertEqual(Geometry.keyById.count, rowCount)
        XCTAssertNotNil(Geometry.keyById["q"])
        XCTAssertNotNil(Geometry.keyById["space"])
        XCTAssertNotNil(Geometry.keyById["return"])
    }

    func testCoatsAndThemesLoadAndResolve() {
        XCTAssertEqual(Coats.builtIn.count, 15)
        XCTAssertEqual(Themes.builtIn.count, 4)
        for coat in Coats.builtIn {
            let resolved = Coats.resolve(coat)
            XCTAssertFalse(resolved.socks.isEmpty)
            XCTAssertFalse(resolved.ink.isEmpty)
        }
        let snow = Coats.resolve(Coats.byId["snow"]!)
        XCTAssertNotEqual(snow.eyesLR.0, snow.eyesLR.1)
    }
}
