import XCTest
@testable import CentavoCore

/// El aviso antes de un cobro (AV-A, 2026-12-24).
final class ChargeRemindersTests: XCTestCase {
    private func calendar(_ zone: String = "America/Mexico_City") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testItSoundsTheDayBeforeAtNine() {
        let calendar = calendar()
        let plan = ChargeReminders.plan([.init(id: "a", lead: 1, dues: [date(2026, 12, 28, in: calendar)])],
                                        now: date(2026, 12, 24, in: calendar), calendar: calendar)
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan[0].fires, DateComponents(year: 2026, month: 12, day: 27, hour: 9))
        XCTAssertNil(plan[0].fires.timeZone, "Con zona horaria, en un viaje sonaría a otra hora")
    }

    func testAYearlyOneSoundsAWeekBefore() {
        XCTAssertEqual(ChargeReminders.lead(for: .months(12)), 7)
        for rule in [RepeatRule.weeks(1), .semimonthly, .monthly, .months(6)] { XCTAssertEqual(ChargeReminders.lead(for: rule), 1) }
        let calendar = calendar()
        let plan = ChargeReminders.plan([.init(id: "a", lead: 7, dues: [date(2027, 1, 3, in: calendar)])],
                                        now: date(2026, 12, 24, in: calendar), calendar: calendar)
        XCTAssertEqual(plan.map(\.day.text), ["2026-12-27"])
    }

    /// Encendido con menos de una semana: avisa este año, y los que siguen, siete días antes.
    func testAYearlyOneAskedForLateIsStillToldThisYear() {
        let calendar = calendar()
        let now = date(2026, 12, 24, 10, in: calendar)
        func told(_ due: Date, since: Date, now: Date) -> [String] {
            ChargeReminders.plan([.init(id: "a", lead: 7, dues: [due, calendar.date(byAdding: .year, value: 1, to: due)!], since: since)],
                                 now: now, calendar: calendar).map { "\($0.day.text) \($0.lead)" }
        }
        XCTAssertEqual(told(date(2026, 12, 28, in: calendar), since: now, now: now), ["2026-12-27 1", "2027-12-21 7"])
        XCTAssertEqual(told(date(2026, 12, 25, in: calendar), since: now, now: now), ["2026-12-25 0", "2027-12-18 7"], "Mañana, y hoy ya pasaron las 9")
        let early = date(2026, 12, 24, 8, in: calendar)
        XCTAssertEqual(told(date(2026, 12, 25, in: calendar), since: early, now: early).first, "2026-12-24 1", "Mañana, y todavía no son las 9")
        XCTAssertEqual(told(date(2026, 12, 24, in: calendar), since: now, now: now), ["2027-12-17 7"], "Hoy, ya pasadas las 9")
        XCTAssertEqual(told(date(2027, 1, 10, in: calendar), since: now, now: now).first, "2027-01-03 7", "Con tiempo, como siempre")
    }

    /// El de siete días ya sonó: abrir la app después no pone otro el día antes.
    func testAYearlyOneAlreadyToldDoesNotSoundTwice() {
        let calendar = calendar()
        let charge = ChargeReminders.Charge(id: "a", lead: 7, dues: [date(2026, 12, 28, in: calendar)], since: date(2026, 12, 1, in: calendar))
        for day in [21, 24, 27] {
            XCTAssertEqual(ChargeReminders.plan([charge], now: date(2026, 12, day, 10, in: calendar), calendar: calendar), [], "El \(day)")
        }
        let late = ChargeReminders.Charge(id: "a", lead: 7, dues: charge.dues, since: date(2026, 12, 24, 10, in: calendar))
        XCTAssertEqual(ChargeReminders.plan([late], now: date(2026, 12, 27, 10, in: calendar), calendar: calendar), [], "Ya sonó el 27: el 28 no")
    }

    func testSeveralTheSameDayAreOne() {
        let calendar = calendar()
        let due = date(2026, 12, 28, in: calendar)
        let plan = ChargeReminders.plan([.init(id: "a", lead: 1, dues: [due]), .init(id: "b", lead: 1, dues: [date(2026, 12, 28, 9, in: calendar)]),
                                         .init(id: "c", lead: 7, dues: [due])],
                                        now: date(2026, 12, 20, in: calendar), calendar: calendar)
        XCTAssertEqual(plan.map(\.charges), [["c"], ["a", "b"]], "El anual suena otro día: no se junta")
        XCTAssertEqual(Set(plan.map(\.id)).count, 2)
    }

    func testWhatAlreadySoundedNeverComesBack() {
        let calendar = calendar()
        let charge = ChargeReminders.Charge(id: "a", lead: 1, dues: [date(2026, 12, 25, in: calendar)])
        XCTAssertEqual(ChargeReminders.plan([charge], now: date(2026, 12, 24, 8, in: calendar), calendar: calendar).count, 1)
        XCTAssertEqual(ChargeReminders.plan([charge], now: date(2026, 12, 24, 9, in: calendar), calendar: calendar), [])
        XCTAssertEqual(ChargeReminders.plan([charge], now: date(2026, 12, 25, 8, in: calendar), calendar: calendar), [])
    }

    /// El 31 en un mes de 30 cae el 30, y se avisa el 29.
    func testTheLastDayOfAShorterMonth() {
        let calendar = calendar()
        let dues = RecurringSchedule.dates(rule: .monthly, anchor: date(2027, 3, 31, in: calendar), day: 31,
                                           after: date(2027, 3, 31, in: calendar), through: date(2027, 5, 31, 13, in: calendar), calendar: calendar)
        let plan = ChargeReminders.plan([.init(id: "a", lead: 1, dues: dues)], now: date(2027, 4, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(plan.map(\.day.text), ["2027-04-29", "2027-05-30"])
    }

    /// Guardado en México y visto en Tokio, Madrid u Honolulu: el del 28 se sigue avisando el 27.
    func testATripDoesNotMoveIt() {
        let home = calendar()
        let anchor = date(2026, 11, 28, in: home)
        for zone in ["America/Mexico_City", "Europe/Madrid", "Asia/Tokyo", "Pacific/Honolulu"] {
            let away = calendar(zone)
            let now = date(2026, 12, 20, in: away)
            let dues = RecurringSchedule.dates(rule: .monthly, anchor: anchor, day: 28, after: anchor, through: date(2027, 1, 20, in: away), calendar: away)
            let plan = ChargeReminders.plan([.init(id: "a", lead: 1, dues: dues)], now: now, calendar: away)
            XCTAssertEqual(plan.map(\.day.text), ["2026-12-27"], zone)
        }
    }

    /// La noche en que cambia la hora, el día de antes sigue siendo el de antes.
    func testTheChangeOfHourDoesNotMoveIt() {
        let calendar = calendar("America/Los_Angeles")
        for (due, told) in [(date(2027, 3, 15, 0, in: calendar), "2027-03-14"), (date(2027, 11, 8, 0, in: calendar), "2027-11-07"),
                            (date(2027, 11, 7, 23, in: calendar), "2027-11-06")] {
            let plan = ChargeReminders.plan([.init(id: "a", lead: 1, dues: [due])], now: date(2027, 1, 1, in: calendar), calendar: calendar)
            XCTAssertEqual(plan.map(\.day.text), [told])
        }
    }

    /// iOS guarda 64 por app: los de cada semana no dejan fuera al de cada año.
    func testManyWeeklyOnesNeverLeaveTheYearlyOneOut() {
        let calendar = calendar()
        let now = date(2026, 12, 24, in: calendar)
        let weekly = (0..<5).map { shift in
            ChargeReminders.Charge(id: "s\(shift)", lead: 1, dues: (0..<52).map { calendar.date(byAdding: .day, value: 2 + shift + 7 * $0, to: now)! })
        }
        let plan = ChargeReminders.plan(weekly + [.init(id: "anual", lead: 7, dues: [date(2027, 12, 20, in: calendar)])], now: now, calendar: calendar)
        XCTAssertEqual(plan.count, ChargeReminders.most)
        XCTAssertTrue(plan.contains { $0.charges == ["anual"] })
        XCTAssertEqual(plan.map(\.day), plan.map(\.day).sorted())
    }

    // MARK: Lo elegido

    func testTheNewestAnswerStaysOnBothPhones() {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let mine = ReminderChoice.setting("a", to: true, in: "", now: start)
        let theirs = ReminderChoice.setting("b", to: true, in: ReminderChoice.setting("a", to: false, in: mine, now: start.addingTimeInterval(60)), now: start)
        for both in [ReminderChoice.join(mine, theirs), ReminderChoice.join(theirs, mine)] {
            XCTAssertEqual(ReminderChoice.decode(both)["a"]?.isOn, false)
            XCTAssertEqual(ReminderChoice.decode(both)["b"]?.isOn, true)
        }
        XCTAssertEqual(ReminderChoice.join(mine, theirs), theirs, "Lo mismo no se vuelve a subir")
    }

    func testSaidAgainWithASlowClockStillCounts() {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let on = ReminderChoice.setting("a", to: true, in: "", now: start)
        let off = ReminderChoice.setting("a", to: false, in: on, now: start.addingTimeInterval(-3_600))
        XCTAssertEqual(ReminderChoice.decode(ReminderChoice.join(on, off))["a"]?.isOn, false)
    }

    func testWhatDoesNotReadIsKept() {
        let odd = "[{\"id\":\"x\",\"nuevo\":1}]"
        let stored = ReminderChoice.setting("a", to: true, in: odd, now: .now)
        XCTAssertTrue(stored.contains("nuevo"))
        XCTAssertEqual(ReminderChoice.join(stored, "roto"), stored)
    }
}
