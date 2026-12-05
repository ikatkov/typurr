import XCTest
@testable import Typurr

final class TypurrSmokeTests: XCTestCase {
    func testBundleResourcesPresent() {
        let bundle = Bundle(for: AppDelegate.self)
        for name in ["keyboard", "coats", "themes", "timing", "geometry"] {
            let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Data")
            XCTAssertNotNil(url, "Missing bundled resource Data/\(name).json")
        }
    }
}
