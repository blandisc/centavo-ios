import XCTest
@testable import Centavo

final class PrivacyPageTests: XCTestCase {
    func testEachLanguageHasItsPage() {
        XCTAssertEqual(PrivacyPage.url(language: "es-MX").absoluteString, "https://blandisc.github.io/al-dia/privacidad/")
        XCTAssertEqual(PrivacyPage.url(language: "en").absoluteString, "https://blandisc.github.io/al-dia/privacy/")
        XCTAssertEqual(PrivacyPage.url(language: nil), PrivacyPage.url(language: "es"))
    }
}
