import Foundation
import Testing
@testable import CentavoCore

/// By what a charge is known: the day it was due on, whatever is done to it and wherever it was written.
@Suite struct ChargeNameTests {
    private func calendar(_ zone: String) -> Calendar {
        var one = Calendar(identifier: .gregorian)
        one.timeZone = TimeZone(identifier: zone)!
        return one
    }

    private func due(_ zone: String, hour: Int = 9) -> Date {
        calendar(zone).date(from: DateComponents(year: 2026, month: 12, day: 5, hour: hour))!
    }

    /// Already in people's iCloud: a version that reads or orders them some other way makes two iPhones, one on
    /// each version, delete each other's. If this fails, it is the app that is wrong, not the test.
    @Test func theOnesAlreadyWrittenReadTheSame() throws {
        let one = try #require(ChargeName("#9|2026-12-05@818175600|ABC"))
        #expect(one.day == "2026-12-05" && one.second == 818_175_600 && one.own == "ABC" && one.turn == 9)
        #expect(one.id == "#9|2026-12-05@818175600|ABC")
        #expect(one.again(own: "ZZZ").id == "#8|2026-12-05@818175600|ZZZ")
    }

    @Test func itSaysTheDayAndNothingElseChangesIt() throws {
        let mexico = calendar("America/Mexico_City")
        let one = ChargeName(due: due("America/Mexico_City"), own: "A", calendar: mexico)
        #expect(one.day == "2026-12-05")
        #expect(ChargeName(one.id) == one)
        #expect(one.due == due("America/Mexico_City"))
    }

    /// The day is always written the same, also on an iPhone with another calendar.
    @Test func anotherCalendarWritesTheSameDay() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "America/Mexico_City")!
        #expect(ChargeName.day(of: due("America/Mexico_City"), calendar: buddhist) == "2026-12-05")
    }

    @Test func theOnesFromBeforeHaveNoDay() {
        for id in [nil, "", "7F1C9B1E-0B0B-4F0E-9C55-0123456789AB", "#9|2026-12-05|A", "#9|2026-12-05@x|A", "#9|2026-12-05@8|"] {
            #expect(ChargeName(id) == nil)
        }
    }

    /// The new ones stay over the ones from before, and one written again over the one it was.
    @Test func theLowestIsTheNewest() {
        let one = ChargeName(due: due("America/Mexico_City"), own: "F", calendar: calendar("America/Mexico_City"))
        #expect(one.id < "00000000-0000-0000-0000-000000000000")
        #expect(one.again(own: "Z").id < one.id)
    }

    @Test func theSameDayFromTwoTimeZonesIsOneCharge() {
        for zone in ["America/Tijuana", "America/New_York", "Europe/Madrid", "Asia/Tokyo", "Asia/Kolkata"] {
            let here = ChargeName(due: due("America/Mexico_City"), own: "A", calendar: calendar("America/Mexico_City"))
            let there = ChargeName(due: due(zone), own: "B", calendar: calendar(zone))
            #expect(here.isSame(day: there.day, second: there.second), "\(zone)")
            var all = SameCharges()
            all.add("serie", here.second, day: here.day, joins: true)
            all.add("serie", there.second, day: there.day, joins: true)
            #expect(all.name("serie", here.second) == all.name("serie", there.second), "\(zone)")
        }
    }

    /// Weekly changed from Mondays to Tuesdays: the one of the next day is another charge.
    @Test func theNextDayIsAnotherCharge() {
        let zone = calendar("America/Mexico_City"), one = due("America/Mexico_City")
        let next = zone.date(byAdding: .day, value: 1, to: one)!
        let a = ChargeName(due: one, own: "A", calendar: zone), b = ChargeName(due: next, own: "B", calendar: zone)
        #expect(!a.isSame(day: b.day, second: b.second))
        #expect(!ChargeName.isNear(a.second, b.second))
        // Nor one of a few hours and some seconds: nobody's clock changes by that.
        #expect(!ChargeName.isNear(a.second, a.second + 3_607))
    }

    /// One from before that isn't surely of that day counts only by its very second.
    @Test func whenInDoubtTheyAreTwo() {
        var all = SameCharges()
        all.add("serie", 1_000_000, day: nil, joins: true)
        all.add("serie", 1_003_600, day: nil, joins: false)
        #expect(all.name("serie", 1_000_000) != all.name("serie", 1_003_600))
        #expect(all.name("otra", 1_000_000) == "otra|1000000")
    }
}
