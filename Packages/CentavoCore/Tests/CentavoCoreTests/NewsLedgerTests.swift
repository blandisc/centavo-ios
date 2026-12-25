import XCTest
@testable import CentavoCore

final class NewsLedgerTests: XCTestCase {
    private let all = ["c", "b", "a"]

    func testSomeoneNewIsToldNothing() {
        let stored = NewsLedger.opening(stored: nil, isNewPerson: true, known: all)
        XCTAssertEqual(NewsLedger.untold(all, stored: stored), [])
        XCTAssertEqual(NewsLedger.untold(["d"] + all, stored: stored), ["d"], "La versión siguiente sí se cuenta")
    }

    func testSomeoneWhoHadTheAppIsToldEverything() {
        let stored = NewsLedger.opening(stored: nil, isNewPerson: false, known: all)
        XCTAssertEqual(NewsLedger.untold(all, stored: stored), all)
    }

    func testOpeningAgainKeepsWhatWasTold() {
        XCTAssertEqual(NewsLedger.opening(stored: "a", isNewPerson: true, known: all), "a")
    }

    /// Vio «a», se saltó «b» y «c»: las dos juntas, una sola vez.
    func testTwoVersionsSkippedComeTogetherAndOnce() {
        let fresh = NewsLedger.untold(all, stored: "a")
        XCTAssertEqual(fresh, ["c", "b"])
        let stored = NewsLedger.telling(fresh, stored: "a")
        XCTAssertEqual(NewsLedger.untold(all, stored: stored), [])
        XCTAssertEqual(NewsLedger.telling(fresh, stored: stored), stored)
    }
}
