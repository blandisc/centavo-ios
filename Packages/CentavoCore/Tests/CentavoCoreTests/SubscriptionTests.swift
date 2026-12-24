import Foundation
import Testing
@testable import CentavoCore

@Suite struct SubscriptionTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Mexico_City")!
        return calendar
    }()

    private func at(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func month(_ year: Int, _ month: Int) -> DateInterval { MonthNavigator.bounds(of: at(year, month, 1), calendar: Self.calendar) }

    private func cinema(_ amount: Decimal = 249, day: Int = 12, estimated: Bool = false, rule: RepeatRule = .monthly) -> Subscription {
        let first = at(2026, 10, day)
        return Subscription(name: "Cine Norte", icon: "film", color: 1,
                            terms: .init(from: first, amount: amount, currency: "MXN", estimated: estimated, rule: rule, first: first, calendar: Self.calendar))
    }

    private func pay(_ index: Int, _ date: Date, _ amount: Decimal = 249, _ merchant: String = "CINE NORTE",
                     currency: String = "MXN", filed: Bool = false) -> SubscriptionPayment {
        SubscriptionPayment(index: index, date: date, amount: amount, currency: currency, merchant: merchant, isSubscription: filed)
    }

    private func charges(_ list: [Subscription], _ payments: [SubscriptionPayment], in window: DateInterval,
                         now: Date) -> [SubscriptionCharge] {
        SubscriptionCharges.resolve(list, payments: payments, covering: DateInterval(start: at(2026, 1, 1), end: at(2027, 12, 31)),
                                    in: window, now: now, calendar: Self.calendar)
    }

    // MARK: Cancelling

    @Test func cancelledNothingComesAndResumedWhatFellMeanwhileIsNotAskedAbout() {
        var one = cinema()
        one.cancel(now: at(2026, 11, 1), calendar: Self.calendar)
        #expect(one.nextDue(from: at(2026, 11, 1), calendar: Self.calendar) == nil)
        #expect(one.dues(in: month(2026, 10), calendar: Self.calendar).count == 1)
        one.resume(now: at(2026, 12, 20), calendar: Self.calendar)
        let whole = DateInterval(start: at(2026, 11, 1), end: at(2027, 1, 31))
        #expect(charges([one], [], in: whole, now: at(2026, 12, 20)).map(\.due) == [at(2027, 1, 12)])
    }

    @Test func cancelledTheDayItWasPaidItStaysPaid() {
        var one = cinema()
        let payment = pay(0, at(2026, 11, 12, hour: 9)), now = at(2026, 11, 12, hour: 18)
        one.cancel(now: now, paid: charges([one], [payment], in: month(2026, 11), now: now), calendar: Self.calendar)
        #expect(charges([one], [payment], in: month(2026, 11), now: now).map(\.payment) == [payment])
        #expect(one.nextDue(from: now, calendar: Self.calendar) == nil)
    }

    @Test func farAwayItsDaysAndWhatWasSaidOfThemStay() {
        var tokyo = Self.calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var one = cinema(rule: .weeks(1))
        one.skip(at(2026, 10, 19), calendar: Self.calendar)
        let there = one.dues(in: MonthNavigator.bounds(of: at(2026, 10, 15), calendar: tokyo), calendar: tokyo)
        #expect(there.map { Subscription.dueKey($0.date, calendar: tokyo) } == ["2026-10-12", "2026-10-19", "2026-10-26"])
        #expect(one.marks["2026-10-19"]?.skipped == true)
    }

    // MARK: Its days

    @Test func itComesOnItsDayEachMonth() {
        let one = cinema()
        #expect(one.dues(in: month(2026, 9), calendar: Self.calendar).isEmpty)
        #expect(one.dues(in: month(2026, 10), calendar: Self.calendar).map(\.date) == [at(2026, 10, 12)])
        #expect(one.dues(in: month(2027, 3), calendar: Self.calendar).map(\.date) == [at(2027, 3, 12)])
    }

    @Test func aWindowFromTheMiddleOfAMonthKeepsThatMonthsCharge() {
        let one = cinema(day: 25)
        let window = DateInterval(start: at(2026, 11, 20), end: at(2027, 1, 10))
        #expect(one.dues(in: window, calendar: Self.calendar).map(\.date) == [at(2026, 11, 25), at(2026, 12, 25)])
    }

    @Test func theLastDayFollowsTheMonth() {
        var one = cinema()
        one.terms = [.init(from: at(2026, 11, 30), amount: 249, currency: "MXN", first: at(2026, 11, 30), day: 31, calendar: Self.calendar)]
        #expect(one.dues(in: month(2026, 12), calendar: Self.calendar).map(\.date) == [at(2026, 12, 31)])
        #expect(one.dues(in: month(2027, 2), calendar: Self.calendar).map(\.date) == [at(2027, 2, 28)])
    }

    @Test func yearlyWeeklyAndEveryTwoMonths() {
        #expect(cinema(rule: .months(12)).dues(in: month(2027, 10), calendar: Self.calendar).count == 1)
        #expect(cinema(rule: .months(12)).dues(in: month(2027, 9), calendar: Self.calendar).isEmpty)
        #expect(cinema(rule: .months(2)).dues(in: month(2026, 11), calendar: Self.calendar).isEmpty)
        #expect(cinema(rule: .months(2)).dues(in: month(2026, 12), calendar: Self.calendar).count == 1)
        #expect(cinema(rule: .weeks(1)).dues(in: month(2026, 11), calendar: Self.calendar).count == 5)
    }

    @Test func cancelledItStopsButKeepsWhatWas() {
        var one = cinema()
        one.untilDay = SavedDay(at(2026, 11, 20), calendar: Self.calendar)
        #expect(one.dues(in: month(2026, 11), calendar: Self.calendar).count == 1)
        #expect(one.dues(in: month(2026, 12), calendar: Self.calendar).isEmpty)
        #expect(one.nextDue(from: at(2026, 11, 21), calendar: Self.calendar) == nil)
    }

    // MARK: Paid only when its payment is there (CF1)

    @Test func theSamePaymentThatDayPaysIt() {
        let list = charges([cinema()], [pay(0, at(2026, 11, 12, hour: 3))], in: month(2026, 11), now: at(2026, 11, 20))
        #expect(list.map(\.isPaid) == [true])
        #expect(list[0].payment?.index == 0)
    }

    @Test func withNoPaymentItIsNeverPaid() {
        #expect(charges([cinema()], [], in: month(2026, 11), now: at(2026, 11, 13)).first?.state == .ask([]))
        #expect(charges([cinema()], [], in: month(2026, 11), now: at(2026, 11, 12, hour: 23)).first?.state == .next)
    }

    @Test(arguments: [(14, Decimal(249), "CINE NORTE"), (12, Decimal(279), "CINE NORTE"), (12, Decimal(249), "CN DIGITAL")])
    func anotherDayAmountOrNameIsAsked(day: Int, amount: Decimal, merchant: String) {
        let payment = pay(0, at(2026, 11, day), amount, merchant)
        let one = charges([cinema()], [payment], in: month(2026, 11), now: at(2026, 11, 20))[0]
        #expect(one.state == .ask([payment]))
        #expect(!one.isPending, "It was already spent: set apart it would count twice")
    }

    @Test func theDayItComesAnotherNameWithItsAmountIsAskedAndNotSetApart() {
        let one = cinema(499)
        let payment = pay(0, at(2026, 11, 12, hour: 9), 499, "DLOCAL XYZ")
        let charge = charges([one], [payment], in: month(2026, 11), now: at(2026, 11, 12, hour: 18))[0]
        #expect(charge.state == .ask([payment]))
        #expect(!charge.isPending)
        // The day before, the same amount says nothing yet.
        let early = pay(0, at(2026, 11, 11), 499, "DLOCAL XYZ")
        #expect(charges([one], [early], in: month(2026, 11), now: at(2026, 11, 11, hour: 18))[0].state == .next)
    }

    @Test func saidThatItHasNotComeYetItWaitsAgain() {
        var one = cinema()
        let trip = pay(0, at(2026, 11, 8), 180)
        #expect(charges([one], [trip], in: month(2026, 11), now: at(2026, 11, 9))[0].state == .ask([trip]))
        one.separate(trip, from: at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [trip], in: month(2026, 11), now: at(2026, 11, 9))[0].state == .next)
    }

    @Test func aJoinedPaymentWhoseShopWasEditedIsStillIts() {
        var one = cinema()
        one.join(pay(0, at(2026, 11, 14), 279), to: at(2026, 11, 12), calendar: Self.calendar)
        let edited = pay(0, at(2026, 11, 14), 279, "Cine del Norte")
        #expect(charges([one], [edited], in: month(2026, 11), now: at(2026, 11, 20))[0].payment == edited)
    }

    @Test func whatANewerVersionWroteIsKeptAsItWas() throws {
        let known = Subscription.encode([cinema()])
        for change in [(#""terms":["#, #""terms":[],"viejos":["#), (#""currency":"MXN""#, #""currency":"MXN","rule":"lunas:3""#)] {
            let newer = known.replacingOccurrences(of: change.0, with: change.1)
            #expect(newer != known)
            #expect(Subscription.decode(newer).isEmpty)
            let saved = Subscription.encode([cinema(99)], keepingUnreadFrom: newer)
            #expect(Subscription.decode(saved).count == 1)
            #expect(saved.contains(change.1.contains("lunas") ? "lunas:3" : "viejos"))
        }
        #expect(LenientList.isList("[]") && LenientList.isList("") && !LenientList.isList("[{\"id\"") && !LenientList.isList("{}"))
    }

    @Test func aPaymentThatHasNothingToDoIsNotOffered() {
        let list = charges([cinema()], [pay(0, at(2026, 11, 12), 80, "OXXO"), pay(1, at(2026, 11, 28))],
                           in: month(2026, 11), now: at(2026, 11, 29))
        #expect(list[0].state == .ask([]))
    }

    @Test func onePaymentIsNeverTwoCharges() {
        let twins = [cinema(), cinema()]
        let list = charges(twins, [pay(0, at(2026, 11, 12))], in: month(2026, 11), now: at(2026, 11, 20))
        #expect(list.filter(\.isPaid).count == 1)
        #expect(list.contains { $0.state == .ask([]) })
    }

    @Test func aRefundPaysNothing() {
        let list = charges([cinema()], [pay(0, at(2026, 11, 12), -249)], in: month(2026, 11), now: at(2026, 11, 20))
        #expect(list[0].state == .ask([]))
    }

    @Test func anEstimatedOneTakesWhateverItCameTo() {
        let list = charges([cinema(600, estimated: true)], [pay(0, at(2026, 11, 12), 731)], in: month(2026, 11), now: at(2026, 11, 20))
        #expect(list[0].isPaid)
        #expect(list[0].amount == 731)
        #expect(!list[0].isEstimated)
        #expect(charges([cinema(600, estimated: true)], [], in: month(2026, 12), now: at(2026, 11, 20))[0].isEstimated)
    }

    // MARK: What the person says

    @Test func joiningTeachesItTheName() {
        var one = cinema()
        let odd = pay(0, at(2026, 11, 14), 249, "CN DIGITAL")
        one.join(odd, to: at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [odd], in: month(2026, 11), now: at(2026, 11, 20))[0].isPaid)
        let next = pay(0, at(2026, 12, 12), 249, "CN DIGITAL")
        #expect(charges([one], [next], in: month(2026, 12), now: at(2026, 12, 13))[0].isPaid)
    }

    @Test func aDeletedPaymentIsAskedAgain() {
        var one = cinema()
        one.join(pay(0, at(2026, 11, 14)), to: at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [], in: month(2026, 11), now: at(2026, 11, 20))[0].state == .ask([]))
    }

    @Test func aPaymentOutsideWhatWasLookedAtIsBelieved() {
        var one = cinema(day: 1)
        one.join(pay(0, at(2026, 10, 30)), to: at(2026, 11, 1), calendar: Self.calendar)
        let list = SubscriptionCharges.resolve([one], payments: [], covering: month(2026, 11), in: month(2026, 11),
                                               now: at(2026, 11, 20), calendar: Self.calendar)
        #expect(list[0].state == .paid(nil))
    }

    @Test func separatedItIsNotTakenAgain() {
        var one = cinema()
        let payment = pay(0, at(2026, 11, 12))
        one.separate(payment, from: at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [payment], in: month(2026, 11), now: at(2026, 11, 20))[0].state == .ask([]))
        one.join(payment, to: at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [payment], in: month(2026, 11), now: at(2026, 11, 20))[0].isPaid)
    }

    @Test func skippedItLeavesTheMonth() {
        var one = cinema()
        one.skip(at(2026, 11, 12), calendar: Self.calendar)
        #expect(charges([one], [], in: month(2026, 11), now: at(2026, 11, 20)).isEmpty)
        #expect(one.nextDue(from: at(2026, 11, 1), calendar: Self.calendar)?.date == at(2026, 12, 12))
        one.clearMark(at(2026, 11, 12), calendar: Self.calendar)
        #expect(one.marks.isEmpty)
    }

    // MARK: Changing it

    @Test func aNewPriceLeavesWhatWasPaid() {
        var one = cinema()
        let new = Subscription.Terms(from: at(2026, 11, 20), amount: 279, currency: "MXN", first: at(2026, 12, 15), calendar: Self.calendar)
        one.change(to: new, lastPaid: at(2026, 11, 12), now: at(2026, 11, 20), calendar: Self.calendar)
        #expect(charges([one], [pay(0, at(2026, 11, 12))], in: month(2026, 11), now: at(2026, 11, 20)).map(\.isPaid) == [true])
        let december = charges([one], [], in: month(2026, 12), now: at(2026, 11, 20))
        #expect(december.map(\.due) == [at(2026, 12, 15)])
        #expect(december.map(\.amount) == [279])
    }

    @Test func aMistakeBeforeAnyPaymentIsJustCorrected() {
        var one = cinema()
        one.change(to: .init(from: at(2026, 10, 1), amount: 99, currency: "USD", first: at(2026, 10, 5), calendar: Self.calendar), lastPaid: nil,
                   now: at(2026, 10, 1), calendar: Self.calendar)
        #expect(one.terms.count == 1)
        #expect(one.dues(in: month(2026, 10), calendar: Self.calendar).map(\.date) == [at(2026, 10, 5)])
    }

    @Test func renamedItStillKnowsItsPayments() {
        var one = cinema()
        one.rename(to: "Películas")
        #expect(one.recognizes("CINE NORTE"))
    }

    // MARK: Money

    @Test func eachCurrencyHasItsOwnTotal() {
        let totals = ChargeTotal.of([("USD", 16, false), ("MXN", 249, false), ("EUR", 5, false), ("MXN", 640, true)], main: "MXN")
        #expect(totals.map(\.currency) == ["MXN", "EUR", "USD"])
        #expect(totals[0].amount == 889)
        #expect(totals.map(\.isEstimated) == [true, false, false])
    }

    @Test func onlyWhatIsToComeIsSetApart() {
        let list = [cinema(), cinema(100, day: 25)]
        let resolved = charges(list, [pay(0, at(2026, 11, 12))], in: month(2026, 11), now: at(2026, 11, 20))
        #expect(SubscriptionCharges.pending(resolved, in: "MXN") == 100)
        #expect(SubscriptionCharges.pending(resolved, in: "USD") == 0)
    }

    // MARK: Kept

    @Test func whatIsSavedComesBackAndUnreadableIsKept() {
        var one = cinema()
        one.join(pay(0, at(2026, 11, 14)), to: at(2026, 11, 12), calendar: Self.calendar)
        let text = Subscription.encode([one])
        #expect(Subscription.decode(text) == [one])
        let newer = text.dropLast() + ",{\"algo\":\"de otra versión\"}]"
        #expect(Subscription.decode(String(newer)) == [one])
        #expect(Subscription.encode([one], keepingUnreadFrom: String(newer)).contains("de otra versi"))
        #expect(Subscription.decode("basura").isEmpty)
    }

    // MARK: What repeats (DU1)

    private func find(_ payments: [SubscriptionPayment], _ list: [Subscription] = [], dismissed: Set<String> = [],
                      now: Date? = nil) -> [RepeatedPayment] {
        RepeatedPayment.find(in: payments, subscriptions: list, dismissed: dismissed, now: now ?? at(2026, 12, 23), calendar: Self.calendar)
    }

    @Test func threeAMonthApartAreOffered() {
        let run = [pay(0, at(2026, 10, 8), 79, "VOCES"), pay(1, at(2026, 11, 9), 79, "VOCES"), pay(2, at(2026, 12, 8), 79, "VOCES")]
        let found = find(run)
        #expect(found.map(\.amount) == [79])
        #expect(found[0].usualDay(calendar: Self.calendar) == 8)
        #expect(find(run, dismissed: [found[0].id]).isEmpty)
        #expect(find(Array(run.prefix(2))).isEmpty)
        #expect(find(run, now: at(2027, 3, 1)).isEmpty, "It stopped long ago")
    }

    @Test func dailyCoffeeIsNotASubscription() {
        let coffee = (1...20).map { pay($0, at(2026, 12, $0), 65, "CAFETERIA") }
        #expect(find(coffee).isEmpty)
    }

    @Test func twoAreEnoughWhenFiledAsSuscripciones() {
        #expect(find([pay(0, at(2026, 11, 9), 79, "VOCES", filed: true), pay(1, at(2026, 12, 8), 79, "VOCES", filed: true)]).count == 1)
    }

    @Test func aPriceThatMovesALittleIsEstimated() {
        let run = [pay(0, at(2026, 10, 21), 291, "TRAZO", filed: true), pay(1, at(2026, 11, 21), 298.5, "TRAZO", filed: true),
                   pay(2, at(2026, 12, 21), 302, "TRAZO", filed: true)]
        #expect(find(run).map(\.isEstimated) == [true])
    }

    @Test func joinedEveryPaymentIsPaidAndNotOfferedAgain() {
        let run = [pay(0, at(2026, 10, 9), 79, "VOCES"), pay(1, at(2026, 11, 8), 79, "VOCES"), pay(2, at(2026, 12, 8), 79, "VOCES")]
        let made = find(run)[0].subscription(icon: "mic", color: 2, calendar: Self.calendar)
        let window = DateInterval(start: at(2026, 10, 1), end: at(2026, 12, 31))
        let resolved = charges([made], run, in: window, now: at(2026, 12, 23))
        #expect(resolved.map(\.isPaid) == [true, true, true])
        #expect(resolved.compactMap { $0.payment?.index } == [0, 1, 2])
        #expect(find(run, [made]).isEmpty)
        #expect(made.nextDue(from: at(2026, 12, 23), calendar: Self.calendar)?.date == at(2027, 1, 8))
    }
}
