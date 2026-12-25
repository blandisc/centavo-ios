import Foundation
import Testing
@testable import CentavoCore

/// «Se repite» puesto en un gasto que ya existe (RE1, 2026-12-24).
@Suite("Un gasto que se repite")
struct RepeatingExpenseTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Mexico_City")!
        return calendar
    }()

    func at(_ month: Int, _ day: Int, year: Int = 2026, hour: Int = 19) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func pay(_ index: Int, _ date: Date, _ amount: Decimal = 249, _ merchant: String = "CINE NORTE",
             fixed: Bool = false) -> SubscriptionPayment {
        SubscriptionPayment(index: index, date: date, amount: amount, currency: "MXN", merchant: merchant, isFixed: fixed)
    }

    func mark(_ payment: SubscriptionPayment, rule: RepeatRule = .monthly, day: Int? = nil, counts: Bool = true,
              earlier: [Subscription.Earlier] = [], all: [SubscriptionPayment] = [],
              handled: Date? = nil, now: Date) -> Subscription {
        Subscription.marking(payment, name: "Cine Norte", icon: "play.rectangle", color: 0, rule: rule, day: day,
                             counts: counts, earlier: earlier, payments: all, handled: handled, now: now,
                             calendar: calendar)
    }

    func charges(_ one: Subscription, _ payments: [SubscriptionPayment], from: Date, to: Date, now: Date) -> [SubscriptionCharge] {
        SubscriptionCharges.resolve([one], payments: payments, covering: DateInterval(start: .distantPast, end: .distantFuture),
                                    in: DateInterval(start: from, end: to), now: now, calendar: calendar)
    }

    func days(_ dates: [Date]) -> [String] { dates.map { Subscription.dueKey($0, calendar: calendar) } }

    // MARK: Marcarlo

    @Test("El de este mes queda pagado y solo falta el que sigue")
    func marksThisOne() {
        let payment = pay(0, at(12, 12)), now = at(12, 24)
        let one = mark(payment, all: [payment], now: now)
        let all = charges(one, [payment], from: at(12, 1), to: at(2, 1, year: 2027), now: now)
        #expect(days(all.map(\.due)) == ["2026-12-12", "2027-01-12"])
        #expect(all.map(\.isPaid) == [true, false])
        #expect(SubscriptionCharges.pending(all.filter { $0.due < at(1, 1, year: 2027) }, in: "MXN") == 0)
        #expect(one.recognizes("Cine Norte") && one.recognizes("CINE NORTE"))
    }

    @Test("Marcado desde un gasto viejo no pregunta por cada mes que pasó")
    func anOldOneDoesNotAskForEachMonth() {
        let old = pay(0, at(3, 12)), now = at(12, 24)
        let all = charges(mark(old, all: [old], now: now), [old], from: at(3, 1), to: at(2, 1, year: 2027), now: now)
        #expect(!all.contains { $0.isAsk })
        #expect(all.first { $0.isNext }.map { days([$0.due]) } == ["2027-01-12"])
    }

    @Test("Los pagos que ya llegaron después se reconocen solos")
    func laterPaymentsAreRecognized() {
        let list = [pay(0, at(10, 12)), pay(1, at(11, 12)), pay(2, at(12, 12))]
        let all = charges(mark(list[0], all: list, now: at(12, 24)), list, from: at(10, 1), to: at(1, 1, year: 2027), now: at(12, 24))
        #expect(all.map(\.isPaid) == [true, true, true])
    }

    @Test("Uno que tocaba hace unos días y no aparece sí se pregunta")
    func aRecentMissingOneIsAsked() {
        let payment = pay(0, at(11, 20)), now = at(12, 24)
        let all = charges(mark(payment, all: [payment], now: now), [payment], from: at(11, 1), to: at(1, 1, year: 2027), now: now)
        #expect(all.last?.state == .ask([]))
    }

    @Test("El día 31 sigue siendo el último día en los meses cortos")
    func theLastDayStaysLast() {
        let payment = pay(0, at(12, 31)), now = at(12, 31, hour: 20)
        let dues = mark(payment, now: now).dues(in: DateInterval(start: at(1, 1, year: 2027), end: at(4, 1, year: 2027)), calendar: calendar)
        #expect(days(dues.map(\.date)) == ["2027-01-31", "2027-02-28", "2027-03-31"])
    }

    @Test("Quincena: el pago es del 15 o del último más cercano, no de su propio día")
    func semimonthlyTakesThePayday() {
        let payment = pay(0, at(12, 13)), now = at(12, 14)
        let all = charges(mark(payment, rule: .semimonthly, all: [payment], now: now), [payment],
                          from: at(12, 1), to: at(1, 1, year: 2027), now: now)
        #expect(days(all.map(\.due)) == ["2026-12-15", "2026-12-31"])
        #expect(all.map(\.isPaid) == [true, false])
        // El 1 paga el último del mes anterior.
        let late = pay(1, at(12, 1))
        #expect(days([Subscription.dueDay(of: late.date, rule: .semimonthly, calendar: calendar)]) == ["2026-11-30"])
    }

    @Test("Lo que no cuenta no aparta dinero")
    func uncountedSetsNothingApart() {
        let payment = pay(0, at(11, 28)), now = at(12, 24)
        let window = (at(12, 1), at(1, 1, year: 2027))
        let counted = mark(payment, all: [payment], now: now), not = mark(payment, counts: false, all: [payment], now: now)
        #expect(SubscriptionCharges.pending(charges(counted, [payment], from: window.0, to: window.1, now: now), in: "MXN") == 249)
        #expect(SubscriptionCharges.pending(charges(not, [payment], from: window.0, to: window.1, now: now), in: "MXN") == 0)
        #expect(Subscription.decode(Subscription.encode([not])).first?.counts == false)
    }

    // MARK: Los de antes

    @Test("Encuentra uno por mes hacia atrás y se detiene donde falta")
    func findsEarlierOnes() {
        let list = [pay(0, at(6, 12)), pay(1, at(9, 11)), pay(2, at(10, 13)), pay(3, at(11, 12)), pay(4, at(12, 12))]
        let found = Subscription.earlier(than: list[4], rule: .monthly, among: list, calendar: calendar)
        #expect(found.map(\.payment.index) == [1, 2, 3], "Junio se queda fuera: falta julio y agosto")
        #expect(days(found.map(\.due)) == ["2026-09-12", "2026-10-12", "2026-11-12"])
        let one = mark(list[4], earlier: found, all: list, now: at(12, 24))
        let all = charges(one, list, from: at(9, 1), to: at(1, 1, year: 2027), now: at(12, 24))
        #expect(all.allSatisfy(\.isPaid) && all.count == 4)
        #expect(!one.current.estimated)
    }

    @Test("Una tienda de todos los días no ofrece pagos anteriores")
    func aDailyShopOffersNone() {
        let list = (1...30).map { pay($0, at(11, $0), Decimal(40 + $0), "OXXO") } + [pay(99, at(12, 12), 500, "OXXO")]
        #expect(Subscription.earlier(than: list[30], rule: .monthly, among: list, calendar: calendar).isEmpty)
    }

    @Test("Ni otro comercio, ni otra moneda, ni lo que anotó Al día")
    func earlierOnesAreTheSameShop() {
        let usd = SubscriptionPayment(index: 2, date: at(11, 12), amount: 249, currency: "USD", merchant: "CINE NORTE")
        let list = [pay(1, at(11, 12), 249, "OTRO"), usd, pay(3, at(11, 12), fixed: true), pay(4, at(12, 12))]
        #expect(Subscription.earlier(than: list[3], rule: .monthly, among: list, calendar: calendar).isEmpty)
    }

    @Test("Semana y quincena también caminan hacia atrás")
    func otherRulesWalkBack() {
        let weeks = [pay(0, at(12, 1)), pay(1, at(12, 8)), pay(2, at(12, 15))]
        #expect(Subscription.earlier(than: weeks[2], rule: .weeks(1), among: weeks, calendar: calendar).map(\.payment.index) == [0, 1])
        let paydays = [pay(0, at(11, 15)), pay(1, at(11, 30)), pay(2, at(12, 15))]
        let found = Subscription.earlier(than: paydays[2], rule: .semimonthly, among: paydays, calendar: calendar)
        #expect(days(found.map(\.due)) == ["2026-11-15", "2026-11-30"])
    }

    @Test("Un aumento es un precio nuevo; un monto que cambia siempre es estimado")
    func aRaiseIsNotAnEstimate() {
        let raised = [pay(0, at(10, 12), 199), pay(1, at(11, 12), 199), pay(2, at(12, 12), 249)]
        let light = [pay(0, at(10, 12), 510), pay(1, at(11, 12), 640), pay(2, at(12, 12), 580)]
        for (list, estimated) in [(raised, false), (light, true)] {
            let found = Subscription.earlier(than: list[2], rule: .monthly, among: list, calendar: calendar)
            #expect(found.count == 2)
            #expect(mark(list[2], earlier: found, all: list, now: at(12, 24)).current.estimated == estimated)
        }
    }

    // MARK: Los que siguen

    @Test("Los próximos tres, con cualquier frecuencia")
    func theNextOnes() {
        func next(_ rule: RepeatRule, _ date: Date, day: Int? = nil, after: Date? = nil) -> [String] {
            days(RecurringSchedule.upcoming(3, rule: rule, anchor: date, day: day, after: after, now: at(12, 24), calendar: calendar))
        }
        #expect(next(.monthly, at(12, 12)) == ["2027-01-12", "2027-02-12", "2027-03-12"])
        #expect(next(.monthly, at(3, 12)) == ["2027-01-12", "2027-02-12", "2027-03-12"])
        #expect(next(.monthly, at(11, 30), day: 31) == ["2026-12-31", "2027-01-31", "2027-02-28"])
        #expect(next(.weeks(1), at(12, 22)) == ["2026-12-29", "2027-01-05", "2027-01-12"])
        #expect(next(.semimonthly, at(12, 15)) == ["2026-12-31", "2027-01-15", "2027-01-31"])
        #expect(next(.months(12), at(12, 12)) == ["2027-12-12", "2028-12-12", "2029-12-12"])
        #expect(next(.weeks(12), at(12, 12)).count == 3)
        #expect(next(.monthly, at(11, 28), after: at(12, 28)) == ["2027-01-28", "2027-02-28", "2027-03-28"], "Diciembre ya se pagó")
    }

    // MARK: Lo que anotó Al día

    @Test("Un gasto que anotó Al día paga un cobro solo si se dijo")
    func aFixedOneIsNeverRecognizedByItself() {
        let copy = pay(0, at(12, 12), fixed: true), now = at(12, 24)
        let waiting = Subscription(name: "Cine Norte", icon: "tv", color: 0,
                                   terms: .init(from: at(12, 12), amount: 249, currency: "MXN", first: at(12, 12), calendar: calendar))
        #expect(charges(waiting, [copy], from: at(12, 1), to: at(1, 1, year: 2027), now: now).first?.state == .ask([]))
        var joined = waiting
        joined.join(copy, to: at(12, 12), calendar: calendar)
        #expect(charges(joined, [copy], from: at(12, 1), to: at(1, 1, year: 2027), now: now).first?.isPaid == true)
    }

    @Test("De «solo» a «cuando llegue mi pago», lo anotado queda como historial y no se vuelve a pedir")
    func whatWasWrittenDownStaysAsHistory() {
        let list = [pay(0, at(9, 12), fixed: true), pay(1, at(10, 12), fixed: true), pay(3, at(12, 12), fixed: true)]
        // El de noviembre se borró a mano: no se pregunta por él.
        let before = list.dropLast().map { Subscription.Earlier(due: $0.date, payment: $0) }
        let one = mark(list[2], earlier: before, all: list, handled: at(12, 12), now: at(12, 14))
        let all = charges(one, list, from: at(9, 1), to: at(2, 1, year: 2027), now: at(12, 14))
        #expect(all.filter(\.isPaid).count == 3)
        #expect(!all.contains { $0.isAsk })
        #expect(all.filter(\.isNext).count == 1)
    }

    // MARK: Anotado y además pagado

    func row(_ index: Int, _ date: Date, _ amount: Decimal, _ merchant: String) -> DoubledCharge.Row {
        .init(index: index, date: date, amount: amount, currency: "MXN", merchant: merchant)
    }

    @Test("El mismo cobro anotado y pagado se pregunta una vez")
    func findsTheDoubledOne() {
        let copy = (row: row(0, at(12, 12), 499, "Internet"), of: "a")
        let same = row(1, at(12, 14), 520, "INTERNET"), renamed = row(2, at(12, 13), 499, "RED DEL VALLE")
        #expect(DoubledCharge.find(copies: [copy], payments: [same], dismissed: [], calendar: calendar).map(\.payment.index) == [1])
        #expect(DoubledCharge.find(copies: [copy], payments: [renamed], dismissed: [], calendar: calendar).map(\.payment.index) == [2])
    }

    @Test("Lejos, de otro monto o ya contestado no se pregunta")
    func leavesTheRestAlone() {
        let copy = (row: row(0, at(12, 12), 499, "Internet"), of: "a")
        for other in [row(1, at(12, 20), 499, "Internet"), row(1, at(12, 12), 900, "Internet"), row(1, at(12, 12), 500, "Cena")] {
            #expect(DoubledCharge.find(copies: [copy], payments: [other], dismissed: [], calendar: calendar).isEmpty)
        }
        let found = DoubledCharge.find(copies: [copy], payments: [row(1, at(12, 12), 499, "Internet")], dismissed: [], calendar: calendar)
        let next = (row: row(5, at(1, 12, year: 2027), 499, "Internet"), of: "a")
        #expect(DoubledCharge.find(copies: [next], payments: [row(6, at(1, 12, year: 2027), 499, "Internet")],
                                   dismissed: Set(found.map(\.id)), calendar: calendar).isEmpty, "Son dos: no se pregunta cada mes")
    }

    @Test("Un pago no cierra dos cobros")
    func onePaymentIsOneCharge() {
        let copies = [(row: row(0, at(12, 12), 100, "Colegio"), of: "a"), (row: row(1, at(12, 12), 100, "Colegio"), of: "b")]
        #expect(DoubledCharge.find(copies: copies, payments: [row(2, at(12, 12), 100, "COLEGIO")], dismissed: [], calendar: calendar).count == 1)
    }
}
