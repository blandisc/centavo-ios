import XCTest
@testable import CentavoCore

/// What the passes before TestFlight found (2026-12-23).
final class BugsAntesDeTestFlightTests: XCTestCase {
    func testAMaskedCardIsNeverTheAmount() {
        XCTAssertNil(CaptureText.amount(in: "•••• 1234"))
        XCTAssertNil(CaptureText.amount(in: "#4521"))
        XCTAssertEqual(CaptureText.amount(in: "$89.00")?.value, 89)
    }

    func testSpokenThousands() {
        XCTAssertEqual(AmountParser.expandingSpokenThousands("2 mil"), "2000")
        XCTAssertEqual(AmountParser.expandingSpokenThousands("2 mil pesos"), "2000 pesos")
        XCTAssertEqual(AmountParser.expandingSpokenThousands("89 pesos"), "89 pesos")
        XCTAssertEqual(AmountParser.expandingSpokenThousands("2 mil 500"), "2 mil 500")
    }

    func testAChargeIsNotLoggedAgainAnHourLater() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9)))
        let week = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: anchor))
        // Logged an hour before it now reads.
        let dates = RecurringSchedule.dates(rule: .weeks(1), anchor: anchor, after: week.addingTimeInterval(-3600),
                                            through: week, calendar: calendar)
        XCTAssertEqual(dates, [])
    }
}
