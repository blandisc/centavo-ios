import XCTest
@testable import Centavo

final class PrivacyPageTests: XCTestCase {
    func testEachLanguageHasItsPage() {
        XCTAssertEqual(PrivacyPage.url(language: "es-MX").absoluteString, "https://blandisc.github.io/centavo-ios/privacidad/")
        XCTAssertEqual(PrivacyPage.url(language: "en").absoluteString, "https://blandisc.github.io/centavo-ios/privacy/")
        XCTAssertEqual(PrivacyPage.url(language: nil), PrivacyPage.url(language: "es"))
    }
}
