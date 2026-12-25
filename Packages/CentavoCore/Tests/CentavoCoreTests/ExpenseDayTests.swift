import CentavoCore
import XCTest

final class ExpenseDayTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Mexico_City") ?? .gmt
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    func testItsOwnDayComesBackWhole() {
        let own = date(12, 13, 7), now = date(24, 20)
        let today = ExpenseDay.moved(own, to: now, now: now, calendar: calendar)
        XCTAssertEqual(today, date(24, 13, 7), "«Hoy» cambió la hora del gasto")
        XCTAssertEqual(ExpenseDay.moved(own, to: date(12, 0), now: now, calendar: calendar), own)
    }

    func testNeverLandsAfterNow() {
        let now = date(24, 9)
        XCTAssertEqual(ExpenseDay.moved(date(12, 21), to: now, now: now, calendar: calendar), now)
    }

    func testANewExpenseTakesTheDateAsPicked() {
        XCTAssertEqual(ExpenseDay.moved(nil, to: date(23, 9), now: date(24, 9), calendar: calendar), date(23, 9))
    }

    func testOnlyAnOlderDayNeedsItsOwnKey() {
        let now = date(24, 9)
        XCTAssertEqual(ExpenseDay.ownKey(for: date(12, 13), now: now, calendar: calendar), date(12, 13))
        XCTAssertNil(ExpenseDay.ownKey(for: date(24, 1), now: now, calendar: calendar))
        XCTAssertNil(ExpenseDay.ownKey(for: date(23, 23), now: now, calendar: calendar))
        XCTAssertNil(ExpenseDay.ownKey(for: nil, now: now, calendar: calendar))
    }
}
