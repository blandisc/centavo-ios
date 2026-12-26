import CentavoCore
import SwiftData
import XCTest
@testable import Centavo

/// «Se repite» y «¿Cómo se anota?» (RE1, 2026-12-24): cada paso de una manera a la otra, con el
/// presupuesto antes y después. Un mismo cobro se aparta una sola vez, y nada de lo anotado se pierde.
@MainActor
final class RepeatSwitchTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var kept: [String: String?] = [:]
    private let calendar = Calendar.current
    private let keys = [Subscription.key, Subscription.dismissedKey, FixedPlan.key, FixedPlan.removedKey, AnsweredCharges.key]

    override func setUp() async throws {
        for key in keys {
            kept[key] = UserDefaults.standard.string(forKey: key)
            UserDefaults.standard.set("", forKey: key)
        }
        UserDefaults.standard.removeObject(forKey: ChargeWays.key)
        container = try ModelContainer(for: Expense.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    override func tearDown() async throws {
        for (key, value) in kept { UserDefaults.standard.set(value, forKey: key) }
        UserDefaults.standard.removeObject(forKey: ChargeWays.key)
        container = nil
    }

    private func at(_ month: Int, _ day: Int, hour: Int = 9, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @discardableResult
    private func spend(_ amount: Decimal, _ merchant: String, _ date: Date, wallet: Bool = false) -> Expense {
        let expense = Expense(amount: amount, currencyMarker: "MXN", merchant: merchant, date: date, category: "Servicios",
                              rawAmount: wallet ? "$\(amount)" : nil)
        context.insert(expense)
        return expense
    }

    private func rows() throws -> [Expense] { try context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date)])) }

    /// Lo apartado y lo gastado en cobros este mes, como lo ve «Hoy».
    private func budget(_ now: Date) throws -> (reserved: Decimal, fixed: Decimal, spent: Decimal) {
        let shot = TodayBudget.snapshot(budget: 8000, rows: try rows(), originals: try context.fetch(HomeModel.originals),
                                        plans: FixedPlan.saved, primary: "MXN", month: now, now: now, mode: .spread, history: "",
                                        in: context)
        return (shot.reserved, shot.fixedSpent, shot.spent)
    }

    private func charges(_ now: Date, viewed: Date? = nil) throws -> MonthCharges {
        MonthCharges.make(viewed: viewed ?? now, now: now, subscriptions: SubscriptionBook.saved, dismissed: [], rows: try rows(),
                          covering: DateInterval(start: .distantPast, end: .distantFuture),
                          originals: try context.fetch(HomeModel.originals), plans: FixedPlan.saved, primary: "MXN",
                          catalog: .empty)
    }

    private func state(_ expense: Expense, _ now: Date) -> RepeatSwitch.State {
        RepeatSwitch.state(of: expense, in: context, primary: "MXN", now: now)
    }

    /// Como «Guardar»: primero los gastos, después los ajustes.
    private func choose(_ how: HowNoted?, _ expense: Expense, rule: RepeatRule = .monthly, dateUnchanged: Bool = true,
                        earlier: Bool = false, _ now: Date) throws {
        let settle = RepeatSwitch.apply(.init(how: how, rule: rule, takesEarlier: earlier), to: expense, from: state(expense, now),
                                        dateUnchanged: dateUnchanged, in: context, primary: "MXN", now: now)
        try PairedSave.save(context, after: expense, settle: settle)
        XCTAssertNil(UserDefaults.standard.data(forKey: PairedSave.journalKey), "No queda nada pendiente")
    }

    // MARK: Una sola elección (`docs/una-decision-por-cobro.md`)

    /// De ida y vuelta en un solo iPhone, el cobro que sigue se anota siempre (semilla 1436: dejaba de anotarse).
    func testBackAndForthTheNextChargeIsAlwaysWritten() throws {
        let now = at(3, 17)
        let rent = spend(100, "Renta", at(3, 4))
        try choose(.alone, rent, rule: .weeks(1), now)
        for (how, rule) in [(HowNoted.payment, RepeatRule.weeks(1)), (.payment, .monthly), (.alone, .monthly), (.payment, .monthly), (.alone, .weeks(1))] {
            let one = try XCTUnwrap(try rows().last { state($0, now).how != nil })
            try choose(how, one, rule: rule, now)
        }
        _ = try RecurringExpenses.logDue(in: context, now: now)
        let before = try rows().count
        _ = try RecurringExpenses.logDue(in: context, now: at(4, 14))
        XCTAssertGreaterThan(try rows().count, before)
        XCTAssertEqual(try context.fetch(HomeModel.originals).count, 1)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
    }

    /// La elección llegó del otro iPhone y su gasto no: se ve en «Cobros», se le espera un día y luego sigue solo.
    func testAChoiceWithNoExpenseIsShownAndGoesOnByItself() throws {
        let now = at(3, 17), rent = spend(100, "Renta", at(3, 4))
        try choose(.alone, rent, rule: .weeks(1), now)
        context.delete(rent)
        try context.save()
        _ = try RecurringExpenses.logDue(in: context, now: now)
        XCTAssertTrue(try rows().isEmpty, "Puede venir en camino")
        XCTAssertEqual(ChargeWays.onTheirWay(originals: [], plans: [], now: now).map(\.merchant), ["Renta"])
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 19))
        XCTAssertEqual(try rows().count, 1)
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 26))
        XCTAssertEqual(try rows().map(\.date).map { calendar.component(.day, from: $0) }, [18, 25], "Lo de antes no se anota otra vez")
    }

    /// «Dejar de repetir» en un iPhone apaga también el gasto que el otro tenía repitiendo.
    func testNoLongerRepeatingIsObeyedByTheExpense() throws {
        let now = at(3, 17), rent = spend(100, "Renta", at(3, 4))
        try choose(.alone, rent, rule: .weeks(1), now)
        SubscriptionBook.choose(.none, for: rent.fixedID, like: rent, now: now)
        _ = try RecurringExpenses.logDue(in: context, now: at(4, 14))
        XCTAssertNotEqual(rent.repeatsMonthly, true)
        XCTAssertEqual(try rows().count, 1)
    }

    /// Dos colegiaturas iguales, del mismo día y monto, son dos cobros; el mismo gasto en dos iPhone es uno.
    func testTwoAlikeAreTwoCharges() throws {
        for how in [HowNoted.alone, .payment] {
            SubscriptionBook.save([])
            UserDefaults.standard.removeObject(forKey: Subscription.key)
            try rows().forEach(context.delete)
            let now = at(2, 17), one = spend(3000, "Colegiatura", at(2, 10)), other = spend(3000, "Colegiatura", at(2, 10))
            try context.save()
            XCTAssertNotEqual(ChargeWays.id(from: one, in: context), ChargeWays.id(from: other, in: context))
            try choose(how, one, now)
            let first = how == .alone ? try XCTUnwrap(one.fixedID) : try XCTUnwrap(SubscriptionBook.saved.first).id.uuidString
            XCTAssertNotEqual(ChargeWays.id(from: other, in: context), first)
            guard how == .alone else { continue }
            try choose(how, other, now)
            _ = try RecurringExpenses.logDue(in: context, now: at(3, 17))
            XCTAssertEqual(try rows().filter { $0.isRepeat == true }.count, 2, "Una de cada una en marzo")
            try choose(nil, other, at(3, 17))
            _ = try RecurringExpenses.logDue(in: context, now: at(4, 14))
            XCTAssertEqual(one.repeatsMonthly, true, "Parar una no para la otra")
            XCTAssertEqual(try rows().filter { $0.isRepeat == true && $0.fixedOf == first }.count, 2)
        }
        context.rollback()
        try rows().forEach(context.delete)
        let alone = spend(90, "Cine", at(2, 10))
        try context.save()
        let id = ChargeWays.id(from: alone, in: context)
        SubscriptionBook.choose(.alone, for: id, like: alone, now: at(3, 1))
        XCTAssertEqual(ChargeWays.id(from: alone, in: context), id, "Encendido en el otro iPhone, es el mismo")
    }

    /// De dos iguales, lo que se hace con uno no toca al otro: ni al cambiar cómo se anota, ni al borrar uno de sus cobros.
    func testWhatIsDoneToOneOfTwoAlikeLeavesTheOther() throws {
        let now = at(2, 17), one = spend(3000, "Colegiatura", at(2, 10)), other = spend(3000, "Colegiatura", at(2, 10))
        try context.save()
        try choose(.alone, one, now)
        try choose(.alone, other, now)
        let its = try XCTUnwrap(other.fixedID)
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 17))
        try choose(.payment, one, at(3, 17))
        let mine = try XCTUnwrap(try rows().first { $0.fixedOf != nil && $0.fixedOf == one.fixedID && $0 !== one })
        context.delete(mine)
        try context.save()
        try choose(.alone, one, at(3, 17))
        _ = try RecurringExpenses.logDue(in: context, now: at(4, 14))
        XCTAssertEqual(try rows().filter { $0.fixedID == its || $0.fixedOf == its }.count, 3, "El otro conserva febrero, marzo y abril")
        XCTAssertEqual(other.repeatsMonthly, true)
    }

    /// Lo que escribió uno que se detuvo sigue siendo suyo: el otro lo tomaba como su pago y perdía el propio.
    func testWhatOneThatStoppedWroteIsStillItsOwn() throws {
        let one = spend(3000, "Colegiatura", at(2, 10)), other = spend(3000, "Colegiatura", at(2, 10))
        try context.save()
        try choose(.alone, one, at(2, 17))
        try choose(.alone, other, at(2, 17))
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 17))
        let id = try XCTUnwrap(one.fixedID)
        SubscriptionBook.choose(.none, for: id, like: one, now: at(3, 17))
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 17))
        let all = try rows(), mine = all.indices.filter { all[$0].fixedID == id || all[$0].fixedOf == id }
        XCTAssertEqual(mine.count, 2)
        let payments = SubscriptionBook.payments(all, primary: "MXN")
        XCTAssertTrue(mine.allSatisfy { payments[$0].isKept })
    }

    /// El otro iPhone lo empezó solo a las 9:00 y aquí ya estaba, más tarde ese día: es el mismo cobro.
    func testOneStartedAloneOnTheOtherIPhoneIsTheSameCharge() throws {
        let rent = spend(100, "Renta", at(3, 10, hour: 12))
        try choose(.alone, rent, at(3, 11))
        let id = try XCTUnwrap(rent.fixedID), nine = at(3, 10, hour: 9)
        let theirs = spend(100, "Renta", nine.addingTimeInterval(0.000_2))
        theirs.category = SubscriptionBook.category
        (theirs.isRepeat, theirs.fixedOf) = (true, id)
        theirs.fixedID = ChargeName(due: nine, own: "\(UUID().uuidString)~\(id)", calendar: .current).id
        try context.save()
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 11))
        XCTAssertEqual(try rows().map(\.fixedID), [id])
        _ = try RecurringExpenses.logDue(in: context, now: at(3, 14))
        XCTAssertEqual(try rows().count, 1, "Lo que se apartó no vuelve")
    }

    /// Dos hijos en la misma escuela, con colegiatura distinta: los dos se ven, aunque el gasto de uno venga en camino.
    func testTwoOfOneShopWithTheirOwnPriceAreBothShown() throws {
        let now = at(3, 17), one = spend(3000, "Colegiatura", at(3, 10)), other = spend(3500, "Colegiatura", at(3, 10).addingTimeInterval(60))
        try choose(.alone, one, now)
        try choose(.alone, other, now)
        let its = try XCTUnwrap(other.fixedID)
        context.delete(other)
        try context.save()
        XCTAssertEqual(ChargeWays.onTheirWay(originals: [one], plans: [], now: now).map(\.id.uuidString), [its])
    }

    /// Visto en la 454 (26 dic 2026): cada semana, con uno sin pagar; se cambia a cada mes y luego a «Solo», y el
    /// gasto del día 1 salía dos veces.
    func testFromWeeksToMonthsAndByItselfWritesNothingTwice() throws {
        let rent = spend(100, "Renta", at(12, 1, hour: 12))
        try choose(.payment, rent, rule: .weeks(1), at(12, 1, hour: 13))
        _ = try RecurringExpenses.logDue(in: context, now: at(12, 9))
        try choose(.payment, rent, rule: .monthly, at(12, 9))
        try choose(.alone, rent, rule: .monthly, at(12, 9, hour: 10))
        _ = try RecurringExpenses.logDue(in: context, now: at(12, 9, hour: 11))
        XCTAssertEqual(try rows().count, 1)
        _ = try RecurringExpenses.logDue(in: context, now: at(1, 2, year: 2027))
        XCTAssertEqual(try rows().count, 2)
    }

    /// Lo que se guarda del cobro lleva cada cuándo y el nombre de hoy: si su gasto falta, sigue con eso.
    func testWhatIsKeptOfItSaysItsDaysAndNameAsTheyAreNow() throws {
        let now = at(3, 17), rent = spend(100, "Renta", at(3, 4))
        try choose(.payment, rent, rule: .monthly, now)
        try choose(.alone, rent, rule: .weeks(1), now)
        var kept = try XCTUnwrap(Subscription.everyone(SubscriptionBook.stored).first)
        XCTAssertEqual(kept.way, .alone)
        XCTAssertEqual(kept.current.repeatRule, .weeks(1))
        let water = spend(50, "Agua", at(3, 5))
        try choose(.alone, water, now)
        water.displayName = "Agua de la casa"
        try choose(.alone, water, at(3, 18))
        kept = try XCTUnwrap(Subscription.everyone(SubscriptionBook.stored).first { $0.id.uuidString == water.fixedID })
        XCTAssertEqual(kept.name, "Agua de la casa")
    }

    /// El mismo monto, escrito o calculado, es el mismo cobro en los dos iPhone.
    func testTheSameAmountGivesTheSameCharge() throws {
        let exact = spend(try XCTUnwrap(Decimal(string: "129.99")), "Cine", at(2, 10))
        try context.save()
        let first = ChargeWays.id(from: exact, in: context)
        context.delete(exact)
        try context.save()
        let worked = spend(try XCTUnwrap(Decimal(string: "129.98999999999998")), "Cine", at(2, 10))
        try context.save()
        XCTAssertEqual(ChargeWays.id(from: worked, in: context), first)
    }

    /// Lo que viene en camino del otro iPhone se aparta igual en «Hoy» y en su tarjeta.
    func testOneOnItsWayIsSetApart() throws {
        let now = at(3, 17), rent = spend(100, "Renta", at(2, 25))
        try choose(.alone, rent, now)
        context.delete(rent)
        try context.save()
        let inputs = MonthInputs(viewed: now, now: now, isCurrent: true, budget: "8000", plans: "", subscriptions: SubscriptionBook.stored,
                                 currency: "MXN", mode: "", selectedDay: nil, selectedCategory: nil)
        let shown = HomeModel().month(inputs, rows: [], originals: [], in: context)
        XCTAssertEqual(shown.pace?.reserved, 100, "Hoy")
        let said = try XCTUnwrap(MonthStatus.budgetSentence(in: context, budget: 8000, now: now, primary: "MXN"))
        XCTAssertTrue(said.contains("100"), "Siri y el aviso: \(said)")
    }

    /// Corregir el monto aquí no deshace lo que el otro iPhone eligió; lo que se guarda de él sí se pone al día.
    func testCorrectingItChoosesNothing() throws {
        let now = at(3, 17), rent = spend(100, "Renta", at(3, 4))
        try choose(.alone, rent, now)
        let before = try XCTUnwrap(Subscription.everyone(SubscriptionBook.stored).first)
        rent.amount = 120
        try choose(.alone, rent, at(3, 18))
        let after = try XCTUnwrap(Subscription.everyone(SubscriptionBook.stored).first)
        XCTAssertEqual(after.chosen, before.chosen)
        XCTAssertEqual(after.current.value, 120)
    }

    // MARK: Encenderlo

    func testAPaymentThatRepeatsWaitsForTheNext() throws {
        let now = at(12, 24)
        let gym = spend(650, "GIMNASIO ROBLE", at(12, 12), wallet: true)
        try choose(.payment, gym, now)
        let made = try XCTUnwrap(SubscriptionBook.saved.first)
        XCTAssertEqual(made.name, gym.shownName)
        XCTAssertFalse(gym.isFixed, "El gasto no cambia")
        XCTAssertEqual(state(gym, now), .waiting(made.id, due: Subscription.noon(of: at(12, 12))))
        let after = try budget(now)
        XCTAssertEqual(after.reserved, 0, "El de este mes ya se pagó")
        XCTAssertEqual(after.fixed, 650)
        // El que sigue se aparta, y al llegar el pago se reconoce.
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 650)
        spend(650, "Gimnasio Roble", at(1, 12, year: 2027), wallet: true)
        let paid = try budget(at(1, 13, year: 2027))
        XCTAssertEqual(paid.reserved, 0)
        XCTAssertEqual(paid.spent, 650)
    }

    func testItsOlderPaymentsJoinOnlyWhenAsked() throws {
        let now = at(12, 24)
        for month in 9...11 { spend(249, "CINE NORTE", at(month, 12), wallet: true) }
        let last = spend(249, "CINE NORTE", at(12, 12), wallet: true)
        XCTAssertEqual(RepeatSwitch.earlier(of: last, rule: .monthly, in: context, primary: "MXN").count, 3)
        try choose(.payment, last, now)
        XCTAssertEqual(SubscriptionBook.saved[0].current.first, Subscription.noon(of: at(12, 12)))
        SubscriptionBook.remove(SubscriptionBook.saved[0].id)
        try choose(.payment, last, earlier: true, now)
        XCTAssertEqual(SubscriptionBook.saved[0].current.first, Subscription.noon(of: at(9, 12)))
        XCTAssertEqual(SubscriptionBook.saved[0].marks.count, 4)
        XCTAssertTrue(try charges(now).repeated.isEmpty, "Ya no se ofrece juntarlos")
    }

    func testARefundOnlyRepeatsByItself() throws {
        let back = spend(-100, "Reembolso", at(12, 12))
        try choose(.payment, back, at(12, 24))
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        XCTAssertEqual(back.repeatsMonthly, true)
    }

    func testOneThatDoesNotCountSetsNothingApart() throws {
        let work = spend(300, "NUBE TRABAJO", at(11, 28), wallet: true)
        work.markUncounted(.reimbursed)
        try choose(.payment, work, at(12, 10))
        XCTAssertEqual(SubscriptionBook.saved.map(\.counts), [false], "Sí quedó el cobro, sin contar")
        XCTAssertEqual(try budget(at(12, 10)).reserved, 0)
    }

    // MARK: De «solo» a «cuando llegue mi pago»

    /// El defecto que contó doble (24 dic): fijo y suscripción a la vez se apartaban los dos.
    func testAFixedOneThatStartsToWaitIsSetApartOnce() throws {
        let rent = spend(8_000, "Renta", at(11, 28))
        try choose(.alone, rent, at(11, 29))
        let before = try budget(at(12, 10))
        XCTAssertEqual(before.reserved, 8_000)
        try choose(.payment, rent, at(12, 10))
        let after = try budget(at(12, 10))
        XCTAssertEqual(after.reserved, 8_000, "Un mismo cobro se aparta una sola vez")
        XCTAssertEqual(after.fixed, before.fixed)
        XCTAssertEqual(try charges(at(12, 10)).items.count, 1, "Y sale una sola vez en el calendario")
    }

    func testWhatItWroteDownStaysAsItsHistory() throws {
        let web = spend(499, "Internet", at(9, 15))
        try choose(.alone, web, at(9, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 20))
        XCTAssertEqual(try rows().count, 4)
        let before = try budget(at(12, 20)), items = try charges(at(12, 20)).items.count
        try choose(.payment, web, at(12, 20))
        let after = try budget(at(12, 20))
        XCTAssertEqual(after.fixed, before.fixed, "«Hoy puedes gastar» no se mueve")
        XCTAssertEqual(after.reserved, before.reserved)
        XCTAssertEqual(try charges(at(12, 20)).items.count, items)
        XCTAssertTrue(try charges(at(12, 20)).asks.isEmpty)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(2, 20, year: 2027)), 0, "Ya no se anota solo")
        XCTAssertEqual(try rows().count, 4)
        for row in try rows() { XCTAssertNotNil(state(row, at(12, 20)).how, "Cada uno dice que se repite") }
    }

    func testACopyDeletedByHandIsNotAskedFor() throws {
        let web = spend(499, "Internet", at(9, 15))
        try choose(.alone, web, at(9, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 20))
        context.delete(try rows().last!)
        try context.save()
        try choose(.payment, web, at(12, 20))
        XCTAssertTrue(try charges(at(12, 20)).asks.isEmpty)
    }

    func testTheDayAskedForStays() throws {
        let rent = spend(8_000, "Renta", at(11, 30))
        try choose(.alone, rent, at(11, 30))
        rent.repeatDay = 31
        try choose(.payment, rent, at(12, 1))
        XCTAssertEqual(SubscriptionBook.saved[0].nextDue(from: at(12, 2)).map { calendar.component(.day, from: $0.date) }, 31)
    }

    // MARK: De «cuando llegue mi pago» a «solo»

    func testAWaitingOneWrittenAloneIsNotCountedAgain() throws {
        let now = at(12, 24)
        for month in 10...11 { spend(249, "CINE NORTE", at(month, 12), wallet: true) }
        let last = spend(249, "CINE NORTE", at(12, 12), wallet: true)
        try choose(.payment, last, earlier: true, now)
        let before = try budget(now)
        try choose(.alone, last, now)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        let after = try budget(now)
        XCTAssertEqual(after.fixed, before.fixed)
        XCTAssertEqual(after.reserved, before.reserved)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: now), 0, "El de este mes ya está")
        XCTAssertEqual(try rows().count, 3)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 13, year: 2027)), 1)
        XCTAssertEqual(try rows().count, 4)
    }

    /// Pagado antes de su día: al llegar el día no se anota otra vez.
    func testOnePaidAheadIsNotWrittenDownOnItsDay() throws {
        let first = spend(249, "CINE NORTE", at(11, 28), wallet: true)
        try choose(.payment, first, at(11, 29))
        let id = SubscriptionBook.saved[0].id
        let early = spend(249, "CINE NORTE", at(12, 24), wallet: true)
        try context.save()
        SubscriptionBook.change(id) { $0.join(SubscriptionBook.payment(early, primary: "MXN"), to: at(12, 28)) }
        try choose(.alone, early, at(12, 25))
        XCTAssertEqual(try budget(at(12, 25)).reserved, 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 30)), 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 29, year: 2027)), 1)
    }

    /// Cambiado desde un pago viejo, el que se repite es el último, con su precio.
    func testFromAnOldPaymentTheLastOneIsRepeated() throws {
        let old = spend(199, "CINE NORTE", at(11, 12), wallet: true)
        try choose(.payment, old, at(11, 13))
        let id = SubscriptionBook.saved[0].id
        let new = spend(249, "CINE NORTE", at(12, 12), wallet: true)
        try context.save()
        SubscriptionBook.change(id) { $0.join(SubscriptionBook.payment(new, primary: "MXN"), to: at(12, 12)) }
        try choose(.alone, old, at(12, 24))
        // Hoy cuesta 199 según el cobro y se pagaron 249: el que sigue es un plan con el precio del cobro.
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        XCTAssertTrue(old.isFixed && new.isFixed)
        XCTAssertEqual(FixedPlan.saved.map(\.value), [199])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 24)), 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 13, year: 2027)), 1)
    }

    func testThereAndBackKeepsEveryExpense() throws {
        let web = spend(499, "Internet", at(9, 15))
        try choose(.alone, web, at(9, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 20))
        let before = try budget(at(12, 20)), count = try rows().count
        try choose(.payment, web, at(12, 20))
        try choose(.alone, web, at(12, 20))
        try choose(.payment, try rows().last!, at(12, 20))
        try choose(.alone, web, at(12, 20))
        let after = try budget(at(12, 20))
        XCTAssertEqual(after.fixed, before.fixed)
        XCTAssertEqual(after.reserved, before.reserved)
        XCTAssertEqual(try rows().count, count)
        XCTAssertEqual(try context.fetch(HomeModel.originals).filter { $0.repeatsMonthly == true }.count, 1, "Uno solo se repite")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 20)), 0)
        XCTAssertEqual(try rows().count, count, "Ordenar las copias no borra ninguna")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 16, year: 2027)), 1)
    }

    /// Sin ningún pago todavía, empieza en su próximo día.
    func testOneNeverPaidBecomesAPlan() throws {
        let one = Subscription(name: "Nube", icon: "cloud", color: 0,
                               terms: .init(from: at(12, 28), amount: 300, currency: "MXN", first: at(12, 28), day: 28))
        SubscriptionBook.add(one)
        XCTAssertEqual(try budget(at(12, 24)).reserved, 300)
        RepeatSwitch.writeAlone(one.id, in: context, primary: "MXN", now: at(12, 24))()
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        XCTAssertEqual(FixedPlan.saved.map { calendar.component(.day, from: $0.firstDate) }, [28])
        XCTAssertEqual(try budget(at(12, 24)).reserved, 300)
    }

    /// Desde «Cobros», uno que espera pasa a anotarse solo: lo pagado se queda y nada se aparta dos veces.
    func testTurnedAloneFromItsOwnSheetItStartsOnTheDayPicked() throws {
        let gym = spend(499, "Gimnasio", at(12, 10), wallet: true)
        try choose(.payment, gym, at(12, 24))
        let id = SubscriptionBook.saved[0].id
        SubscriptionBook.change(id) { ($0.icon, $0.color) = ("music.note", 3) }
        let look = SubscriptionBook.saved[0]
        let first = Subscription.noon(of: at(1, 15, year: 2027))
        try RepeatSwitch.turnAlone(id, from: first, in: context, primary: "MXN", now: at(12, 24)) { one in
            one.rename(to: "Gimnasio Norte")
            one.change(to: .init(from: first, amount: 550, currency: "MXN", first: first, day: 15), lastPaid: at(12, 10), now: at(12, 24))
        }
        XCTAssertTrue(SubscriptionBook.saved.isEmpty, "Ya no espera")
        XCTAssertNil(UserDefaults.standard.data(forKey: PairedSave.journalKey), "No queda nada pendiente")
        let plan = try XCTUnwrap(FixedPlan.saved.first)
        XCTAssertEqual(FixedPlan.saved.count, 1)
        XCTAssertEqual([plan.merchant, plan.amount], ["Gimnasio Norte", "550"])
        XCTAssertEqual([calendar.component(.month, from: plan.firstDate), calendar.component(.day, from: plan.firstDate)], [1, 15])
        XCTAssertEqual(try rows().map(\.amount), [499], "El pago de diciembre no cambia")
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
        XCTAssertEqual(try budget(at(1, 2, year: 2027)).reserved, 550, "En enero se aparta una sola vez")
        XCTAssertEqual(try charges(at(1, 2, year: 2027)).items.map(\.icon), [look.icon], "Se sigue viendo igual")
        XCTAssertEqual(try charges(at(1, 2, year: 2027)).items.map(\.color), [look.color])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 16, year: 2027)), 1)
        XCTAssertEqual(try rows().map(\.amount), [499, 550])
        XCTAssertEqual(try budget(at(1, 16, year: 2027)).reserved, 0)
    }

    /// Sin tocar nada más, el de este mes que falta se anota una vez.
    func testTurnedAloneFromItsOwnSheetWithOneMissing() throws {
        let gym = spend(499, "Gimnasio", at(11, 10), wallet: true)
        try choose(.payment, gym, at(11, 24))
        try RepeatSwitch.turnAlone(SubscriptionBook.saved[0].id, from: at(1, 10, year: 2027), in: context, primary: "MXN",
                                   now: at(12, 24)) { _ in }
        XCTAssertEqual(try rows().map { calendar.component(.month, from: $0.date) }, [11, 12])
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        XCTAssertEqual(planDays(), ["2027-01-10"])
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 26)), 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 10, hour: 10, year: 2027)), 1)
        XCTAssertEqual(try rows().count, 3)
    }

    private func planDays() -> [String] { FixedPlan.saved.map { Subscription.dueKey($0.firstDate) } }

    /// Un cobro que espera, con lo que ya se pagó.
    private func waits(_ amount: Decimal, rule: RepeatRule, first: Date, paid: [Date]) -> UUID {
        for date in paid { spend(amount, "Gimnasio", date, wallet: true) }
        let one = Subscription(name: "Gimnasio", icon: "dumbbell", color: 0,
                               terms: .init(from: first, amount: amount, currency: "MXN", rule: rule, first: first,
                                            day: rule.kind == .months ? calendar.component(.day, from: first) : nil))
        SubscriptionBook.add(one)
        return one.id
    }

    private func turnAlone(_ id: UUID, from next: Date, amount: Decimal = 499, rule: RepeatRule, lastPaid: Date?, now: Date) throws {
        try RepeatSwitch.turnAlone(id, from: Subscription.noon(of: next), in: context, primary: "MXN", now: now) { one in
            one.change(to: .init(from: next, amount: amount, currency: "MXN", rule: rule, first: Subscription.noon(of: next),
                                 day: rule.kind == .months ? self.calendar.component(.day, from: next) : nil),
                       lastPaid: lastPaid, now: now)
        }
    }

    /// Con uno vencido, el día elegido manda: lo vencido se anota aparte, con lo que costaba.
    func testTurnedAloneWithOneMissingTheDayPickedRules() throws {
        let weekly = waits(499, rule: .weeks(1), first: at(12, 16), paid: [at(12, 16)])
        try turnAlone(weekly, from: at(1, 1, year: 2027), amount: 550, rule: .weeks(1), lastPaid: at(12, 16), now: at(12, 24))
        XCTAssertEqual(try rows().map { calendar.component(.day, from: $0.date) }, [16, 23])
        XCTAssertEqual(try rows().map(\.amount), [499, 499], "El vencido se anota con su precio")
        XCTAssertEqual(planDays(), ["2027-01-01"])
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0, "El miércoles 30 ya no viene")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 9, year: 2027)), 2)
        XCTAssertEqual(try rows().suffix(2).map { calendar.component(.day, from: $0.date) }, [1, 8])
    }

    func testTurnedAloneEveryTwoMonthsDoesNotSkipTheDayPicked() throws {
        let id = waits(499, rule: .months(2), first: at(10, 20), paid: [at(10, 20)])
        try turnAlone(id, from: at(1, 15, year: 2027), rule: .months(2), lastPaid: at(10, 20), now: at(12, 24))
        XCTAssertEqual(try rows().map { calendar.component(.month, from: $0.date) }, [10, 12])
        XCTAssertEqual(planDays(), ["2027-01-15"])
    }

    /// Con otra frecuencia, lo vencido con la anterior ya no es un cobro.
    func testTurnedAloneWithAnotherRuleTheMissingOneIsNotACharge() throws {
        let id = waits(499, rule: .monthly, first: at(11, 20), paid: [at(11, 20)])
        try turnAlone(id, from: at(1, 20, year: 2027), rule: .months(12), lastPaid: at(11, 20), now: at(12, 24))
        XCTAssertEqual(try rows().count, 1)
        XCTAssertEqual(planDays(), ["2027-01-20"])
    }

    /// «Esta vez no se cobró» vale también al pasar a «Solo», desde aquí o desde el gasto.
    func testTurnedAloneTheOneSaidNotToComeStaysOut() throws {
        for fromSheet in [true, false] {
            let id = waits(499, rule: .monthly, first: at(12, 28), paid: [])
            SubscriptionBook.change(id) { $0.skip(self.at(12, 28)) }
            if fromSheet {
                try RepeatSwitch.turnAlone(id, from: at(12, 28), in: context, primary: "MXN", now: at(12, 24)) { _ in }
            } else {
                RepeatSwitch.writeAlone(id, in: context, primary: "MXN", now: at(12, 24))()
            }
            XCTAssertEqual(planDays(), ["2027-01-28"])
            XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
            FixedPlan.save([])
        }
    }

    /// Una fecha pasada o de hoy se anota, como promete la hoja, a cualquier hora.
    func testTurnedAloneFromADayThatCameItIsWrittenDown() throws {
        for (day, hour) in [(20, 9), (24, 11), (24, 18)] {
            try rows().forEach(context.delete)
            let id = waits(499, rule: .monthly, first: at(12, 10), paid: [at(12, 10)])
            try turnAlone(id, from: at(12, day), rule: .monthly, lastPaid: at(12, 10), now: at(12, 24, hour: hour))
            XCTAssertEqual(try rows().map { calendar.component(.day, from: $0.date) }, [10, day], "El \(day) a las \(hour)")
            XCTAssertTrue(FixedPlan.saved.isEmpty)
            XCTAssertEqual(try budget(at(12, 24, hour: hour)).reserved, 0)
        }
    }

    /// «No cuenta» se queda al pasar a «Solo», también en el vencido.
    func testTurnedAloneKeepsNotCounting() throws {
        let id = waits(650, rule: .monthly, first: at(11, 10), paid: [at(11, 10)])
        SubscriptionBook.change(id) { $0.counts = false }
        try RepeatSwitch.turnAlone(id, from: at(1, 10, year: 2027), in: context, primary: "MXN", now: at(12, 24)) { _ in }
        XCTAssertEqual(FixedPlan.saved.map(\.counts), [false])
        XCTAssertEqual(try rows().last?.isUncounted, true)
        XCTAssertEqual(try budget(at(12, 24)).spent, 0)
    }

    /// Un respaldo de antes trae como fijo uno que hoy espera su pago: queda uno.
    func testAnOldBackupWithTheFixedOneLeavesOnlyThatOne() throws {
        let gym = spend(650, "Gimnasio", at(12, 10))
        try choose(.alone, gym, at(12, 10))
        let id = try XCTUnwrap(gym.fixedID)
        SubscriptionBook.add(Subscription(id: try XCTUnwrap(UUID(uuidString: id)), name: "Gimnasio", icon: "dumbbell", color: 0,
                                          terms: .init(from: at(12, 10), amount: 650, currency: "MXN", first: at(12, 10), day: 10)))
        let other = waits(100, rule: .monthly, first: at(12, 28), paid: [])
        var backup = DailyBackup.Settings.current()
        backup[Subscription.key] = nil
        DailyBackup.Settings.restore(backup, fixed: [id])
        XCTAssertEqual(SubscriptionBook.saved.map(\.id), [other], "Las demás se quedan")
    }

    /// Con un día ya pagado (o que no se cobró) después del elegido, ese no se anota otra vez.
    func testTurnedAloneFromBeforeOneAlreadyPaidItIsNotWrittenAgain() throws {
        for skips in [false, true] {
            try rows().forEach(context.delete)
            // Cada vuelta empieza sin el cobro de la otra: que falte su gasto no lo apaga.
            UserDefaults.standard.set("", forKey: Subscription.key)
            UserDefaults.standard.removeObject(forKey: ChargeWays.key)
            let id = waits(499, rule: .weeks(1), first: at(12, 2), paid: skips ? [at(12, 2)] : [at(12, 2), at(12, 16)])
            if skips { SubscriptionBook.change(id) { $0.skip(self.at(12, 16)) } }
            try turnAlone(id, from: at(12, 9), rule: .weeks(1), lastPaid: at(12, skips ? 2 : 16), now: at(12, 24))
            XCTAssertEqual(try rows().map { calendar.component(.day, from: $0.date) }, skips ? [2, 9, 23] : [2, 9, 16, 23])
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 31)), 1)
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 31)), 0)
            XCTAssertTrue(FixedPlan.saved.isEmpty)
        }
    }

    /// Ya pagado noviembre y dicho que diciembre no se cobró: «Solo» desde el gasto empieza en enero.
    func testAloneFromTheExpenseTheNextOneSaidNotToComeStaysOut() throws {
        let id = waits(499, rule: .monthly, first: at(11, 28), paid: [at(11, 28)])
        SubscriptionBook.change(id) { $0.skip(self.at(12, 28)) }
        try choose(.alone, try XCTUnwrap(try rows().first), at(12, 24))
        XCTAssertEqual(planDays(), ["2027-01-28"])
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 29)), 0)
        XCTAssertEqual(try rows().count, 1)
    }

    /// Vencida la del 15 y dicho que la del 31 no se cobró: desde el gasto se anota solo la del 15.
    func testAloneFromTheExpenseOneMissingAndTheNextSaidNotToCome() throws {
        let id = waits(499, rule: .semimonthly, first: at(11, 30), paid: [at(11, 30)])
        SubscriptionBook.change(id) { $0.skip(self.at(12, 31)) }
        try choose(.alone, try XCTUnwrap(try rows().first), rule: .semimonthly, at(12, 24))
        XCTAssertEqual(try rows().map { calendar.component(.day, from: $0.date) }, [30, 15])
        _ = try RecurringExpenses.logDue(in: context, now: at(1, 2, year: 2027))
        XCTAssertEqual(try rows().count, 2)
    }

    /// Con un pago parecido por contestar ese día, no se anota otro.
    func testTurnedAloneFromADayWithAPaymentToAnswerItIsNotWritten() throws {
        let id = waits(499, rule: .monthly, first: at(11, 15), paid: [at(11, 15)])
        spend(520, "Gimnasio", at(12, 15), wallet: true)
        try context.save()
        try turnAlone(id, from: at(12, 15), rule: .monthly, lastPaid: at(11, 15), now: at(12, 24))
        XCTAssertEqual(try rows().map(\.amount), [499, 520])
        XCTAssertEqual(planDays(), ["2027-01-15"])
    }

    /// Dos pagos reales a la misma hora son dos: ninguno se borra como repetido.
    func testTwoPaymentsAtTheSameTimeAreBothKept() throws {
        let id = waits(499, rule: .weeks(2), first: at(12, 2), paid: [])
        let both = [spend(499, "Gimnasio", at(12, 9)), spend(499, "Gimnasio", at(12, 9))]
        try context.save()
        for (row, due) in zip(both, [at(12, 2), at(12, 16)]) {
            SubscriptionBook.change(id) { $0.join(SubscriptionBook.payment(row, primary: "MXN"), to: due) }
        }
        try turnAlone(id, from: at(12, 30), rule: .weeks(2), lastPaid: at(12, 16), now: at(12, 24))
        _ = try RecurringExpenses.logDue(in: context, now: at(12, 25))
        XCTAssertEqual(try rows().count, 2)
    }

    /// Dos iPhone sin red anotan el mismo vencido: al juntarse queda uno, también antes de empezar.
    func testTheMissingOneWrittenOnTwoPhonesIsLeftOnce() throws {
        let id = waits(499, rule: .monthly, first: at(11, 10), paid: [at(11, 10)])
        try RepeatSwitch.turnAlone(id, from: at(1, 10, year: 2027), in: context, primary: "MXN", now: at(12, 24)) { _ in }
        let mine = try XCTUnwrap(try rows().last)
        let theirs = Expense(amount: mine.amount, currencyMarker: mine.currencyMarker, merchant: mine.merchant,
                             date: mine.date.addingTimeInterval(0.000_1), category: mine.category)
        (theirs.isRepeat, theirs.fixedOf, theirs.fixedID) = (true, mine.fixedOf, mine.fixedID)
        context.insert(theirs)
        try context.save()
        XCTAssertEqual(try rows().count, 3)
        _ = try RecurringExpenses.logDue(in: context, now: at(12, 25))
        XCTAssertEqual(try rows().map { calendar.component(.month, from: $0.date) }, [11, 12])
        XCTAssertEqual(try rows().last?.date, mine.date, "Los dos iPhone conservan el mismo")
    }

    /// «Es el mismo pago» sobre el vencido recién anotado: el que iba a empezar en enero espera su pago.
    func testTheMissingOnePaidAfterAllMakesThePlanWait() throws {
        let id = waits(499, rule: .monthly, first: at(11, 22), paid: [at(11, 22)])
        try RepeatSwitch.turnAlone(id, from: at(1, 22, year: 2027), in: context, primary: "MXN", now: at(12, 24)) { _ in }
        let copy = try XCTUnwrap(try rows().last)
        let paid = spend(529, "SMARTFIT 123", at(12, 23), wallet: true)
        try context.save()
        try RepeatSwitch.keepPayment(paid, insteadOf: copy, in: context, primary: "MXN", now: at(12, 26))
        XCTAssertEqual(try rows().count, 2)
        XCTAssertTrue(FixedPlan.saved.isEmpty)
        XCTAssertEqual(SubscriptionBook.saved.map { Subscription.dueKey($0.current.first) }, ["2027-01-22"])
        let after = try budget(at(12, 26))
        XCTAssertEqual([after.reserved, after.spent, after.fixed], [0, 529, 529], "Sigue siendo el cobro, no un gasto del día")
        XCTAssertEqual(try budget(at(1, 2, year: 2027)).reserved, 529, "Con lo que cuesta ahora")
        spend(529, "SMARTFIT 123", at(1, 22, year: 2027), wallet: true)
        try context.save()
        XCTAssertEqual(try budget(at(1, 23, year: 2027)).reserved, 0, "Lo reconoce por el nombre con que llegó")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 23, year: 2027)), 0, "Desde ahora espera el pago")
    }

    // MARK: Apagarlo y volverlo a encender

    func testTurnedOffWhatWasPaidStaysAndNothingElseComes() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        try choose(nil, gym, at(12, 24))
        XCTAssertNil(state(gym, at(12, 24)).how)
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 0)
        XCTAssertEqual(try budget(at(12, 24)).fixed, 650)
        try choose(.payment, gym, at(12, 25))
        XCTAssertEqual(SubscriptionBook.saved.count, 1, "Es la misma, no otra")
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 650)
    }

    func testAnEndedOneWrittenAloneIsNotAskedFor() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        try choose(nil, gym, at(12, 24))
        try choose(.alone, gym, at(12, 24))
        XCTAssertTrue(try charges(at(12, 24)).asks.isEmpty)
        XCTAssertEqual(try charges(at(12, 24)).items.count, 1)
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 650)
    }

    // MARK: Corregir el gasto

    func testCorrectingItsAmountNameOrDayKeepsItJoined() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        let was = state(gym, at(12, 24))
        gym.amount = 700
        gym.merchant = "Roble"
        gym.date = at(12, 14)
        let settle = RepeatSwitch.apply(.init(how: .payment), to: gym, from: was, dateUnchanged: false, sent: "GIMNASIO",
                                        in: context, primary: "MXN", now: at(12, 24))
        try context.save()
        settle()
        XCTAssertEqual(state(gym, at(12, 24)), was)
        XCTAssertTrue(SubscriptionBook.saved[0].recognizes("GIMNASIO") && SubscriptionBook.saved[0].recognizes("Roble"))
        XCTAssertTrue(try charges(at(12, 24)).asks.isEmpty)
    }

    func testAnotherRuleCountsFromTheLastPayment() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        try choose(.payment, gym, rule: .months(12), at(12, 24))
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 0)
        XCTAssertEqual(try budget(at(12, 5, year: 2027)).reserved, 650)
        XCTAssertEqual(try budget(at(12, 24)).fixed, 650, "El de este mes sigue pagado")
    }

    func testTurnedIntoARefundItNoLongerPaysIt() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        let was = state(gym, at(12, 24))
        gym.amount = -650
        let settle = RepeatSwitch.apply(.init(how: .payment), to: gym, from: was, dateUnchanged: true, in: context, primary: "MXN", now: at(12, 24))
        try context.save()
        settle()
        XCTAssertFalse(gym.isFixed)
        XCTAssertEqual(SubscriptionBook.saved.count, 1)
    }

    // MARK: Anotado y además pagado

    func testTheSameChargeWrittenAndPaidIsAskedAndLeftOnce() throws {
        let web = spend(499, "Internet", at(11, 15))
        try choose(.alone, web, at(11, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 15))
        let paid = spend(520, "INTERNET", at(12, 16), wallet: true)
        try context.save()
        XCTAssertEqual(try budget(at(12, 20)).spent, 1_019, "Mientras no se conteste, están los dos")
        let found = try XCTUnwrap(try charges(at(12, 20)).doubled.first).found
        let all = try rows()
        XCTAssertTrue(all[found.payment.index] === paid)
        try RepeatSwitch.keepPayment(all[found.payment.index], insteadOf: all[found.copy.index], in: context, primary: "MXN", now: at(12, 20))
        XCTAssertEqual(try rows().count, 2)
        let after = try budget(at(12, 20))
        XCTAssertEqual(after.spent, 520)
        XCTAssertEqual(after.fixed, 520)
        XCTAssertEqual(after.reserved, 0)
        let shown = try charges(at(12, 20))
        XCTAssertTrue(shown.doubled.isEmpty && shown.asks.isEmpty)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 20, year: 2027)), 0, "Desde ahora espera el pago")
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 520)
    }

    /// «Es el mismo pago» quita la copia, y la del otro iPhone no la repone.
    func testKeepingThePaymentIsRememberedForTheOtherPhone() throws {
        let web = spend(499, "Internet", at(11, 15))
        try choose(.alone, web, at(11, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 15))
        let paid = spend(520, "INTERNET", at(12, 16), wallet: true)
        try context.save()
        let copy = try XCTUnwrap(try rows().first { $0.isRepeat == true && $0 !== web })
        let charge = try XCTUnwrap(RecurringExpenses.chargeID(copy))
        try RepeatSwitch.keepPayment(paid, insteadOf: copy, in: context, primary: "MXN", now: at(12, 20))
        XCTAssertTrue(AnsweredCharges.gone(UserDefaults.standard.string(forKey: AnsweredCharges.key) ?? "").keys.contains(charge))
    }

    func testAHandTypedOneIsNotTakenForAWalletPayment() throws {
        let web = spend(499, "Internet", at(11, 15))
        try choose(.alone, web, at(11, 16))
        try RecurringExpenses.logDue(in: context, now: at(12, 15))
        spend(499, "Internet", at(12, 16))
        XCTAssertTrue(try charges(at(12, 20)).doubled.isEmpty)
    }

    /// Revisión independiente (24 dic): contestar por un lunes dejaba dobles los demás.
    func testEachWeekWrittenAndPaidIsAskedInTurn() throws {
        let class1 = spend(500, "Clase", at(12, 1))
        try choose(.alone, class1, rule: .weeks(1), at(12, 1, hour: 10))
        try RecurringExpenses.logDue(in: context, now: at(12, 16))
        for day in [8, 15] { spend(500, "CLASE", at(12, day, hour: 18), wallet: true) }
        try context.save()
        XCTAssertEqual(try rows().count, 5)
        for left in [4, 3] {
            let shown = try charges(at(12, 16)).doubled
            XCTAssertEqual(shown.count, 1, "Una pregunta a la vez")
            let item = try XCTUnwrap(shown.first).found, all = try rows()
            try RepeatSwitch.keepPayment(all[item.payment.index], insteadOf: all[item.copy.index], in: context, primary: "MXN", now: at(12, 16))
            XCTAssertEqual(try rows().count, left)
        }
        let after = try charges(at(12, 16))
        XCTAssertTrue(after.doubled.isEmpty && after.asks.isEmpty)
        XCTAssertEqual(try budget(at(12, 16)).spent, 1_500)
        XCTAssertEqual(SubscriptionBook.saved.count, 1)
    }

    /// El primero también: se anotó al agregarlo y el mismo día llegó de Wallet.
    func testTheFirstOneWrittenAndPaidIsAskedToo() throws {
        let web = spend(499, "Internet", at(12, 15))
        try choose(.alone, web, at(12, 15))
        let paid = spend(499, "INTERNET", at(12, 16), wallet: true)
        try context.save()
        let item = try XCTUnwrap(try charges(at(12, 20)).doubled.first).found
        XCTAssertTrue(try rows()[item.copy.index] === web)
        try RepeatSwitch.keepPayment(paid, insteadOf: web, in: context, primary: "MXN", now: at(12, 20))
        XCTAssertEqual(try rows().count, 1)
        XCTAssertNotNil(state(paid, at(12, 20)).how)
        XCTAssertEqual(try budget(at(12, 20)).reserved, 0)
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 499)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 20, year: 2027)), 0)
    }

    // MARK: Casos de la revisión independiente (24 dic)

    func testAnEndedOneWrittenAloneSaysSoAndCanWaitAgain() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        try choose(nil, gym, at(12, 24))
        try choose(.alone, gym, at(12, 24))
        XCTAssertEqual(state(gym, at(12, 24)), .alone)
        try choose(.payment, gym, at(12, 24))
        XCTAssertEqual(state(gym, at(12, 24)).how, .payment)
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 650, "Una sola vez")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 20, year: 2027)), 0)
    }

    /// Un cobro del 31 pagado el 2 del mes siguiente.
    func testPaidTheMonthAfterItsDayNoneIsRepeatedNorLost() throws {
        for (rule, next) in [(RepeatRule.monthly, at(1, 31, year: 2027)), (.months(12), at(12, 31, year: 2027))] {
            for key in keys { UserDefaults.standard.set("", forKey: key) }
            for row in try rows() { context.delete(row) }
            SubscriptionBook.add(Subscription(name: "Seguro", icon: "shield", color: 0,
                                              terms: .init(from: at(12, 31), amount: 900, currency: "MXN", rule: rule, first: at(12, 31), day: 31)))
            let paid = spend(900, "Seguro", at(1, 2, year: 2027), wallet: true)
            try context.save()
            SubscriptionBook.change(SubscriptionBook.saved[0].id) { $0.join(SubscriptionBook.payment(paid, primary: "MXN"), to: at(12, 31)) }
            let now = at(1, 5, year: 2027), before = try budget(now).reserved
            try choose(.alone, paid, rule: rule, now)
            XCTAssertEqual(try budget(now).reserved, before)
            let days = next.addingTimeInterval(-86_400)
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: days), 0, "\(rule)")
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: next.addingTimeInterval(3_600)), 1, "\(rule)")
            XCTAssertEqual(try rows().last.map { calendar.isDate($0.date, inSameDayAs: next) }, true)
        }
    }

    /// Venció sin pago y se dice que se anota solo: se anota, y la cifra no se mueve.
    func testThisMonthsUnpaidOneIsWrittenDown() throws {
        let rent = spend(8_000, "Renta", at(11, 20))
        try choose(.payment, rent, at(11, 21))
        XCTAssertEqual(try budget(at(12, 24)).reserved, 8_000)
        try choose(.alone, rent, at(12, 24))
        let after = try budget(at(12, 24))
        XCTAssertEqual(after.reserved, 0)
        XCTAssertEqual(after.fixed, 8_000)
        XCTAssertEqual(try rows().count, 2)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 30)), 0)
    }

    func testSavingWithoutTouchingItKeepsItJoined() throws {
        let pay = spend(300, "Clase", at(12, 8))
        try choose(.payment, pay, rule: .semimonthly, at(12, 10))
        let was = state(pay, at(12, 10))
        XCTAssertNotNil(was.how)
        try choose(.payment, pay, rule: .semimonthly, at(12, 10))
        XCTAssertEqual(state(pay, at(12, 10)), was)
    }

    /// Movido el original del 12 al 15, la copia del 12 es el cobro del 15.
    func testAfterMovingItsDayTheCopyStillPaidIt() throws {
        let web = spend(499, "Internet", at(11, 12))
        try choose(.alone, web, at(11, 13))
        try RecurringExpenses.logDue(in: context, now: at(12, 13))
        web.date = at(11, 15)
        try choose(.alone, web, dateUnchanged: false, at(12, 13))
        try choose(.payment, web, at(12, 20))
        XCTAssertTrue(try charges(at(12, 20)).asks.isEmpty)
        XCTAssertEqual(try budget(at(12, 20)).reserved, 0)
    }

    func testRenamedInTheSameEditItsOlderPaymentsStillJoin() throws {
        for month in 10...11 { spend(249, "CINE NORTE", at(month, 12), wallet: true) }
        let last = spend(249, "CINE NORTE", at(12, 12), wallet: true)
        last.merchant = "Cine"
        let settle = RepeatSwitch.apply(.init(how: .payment, takesEarlier: true), to: last, from: .off, dateUnchanged: true,
                                        sent: "CINE NORTE", in: context, primary: "MXN", now: at(12, 24))
        try context.save()
        settle()
        XCTAssertEqual(SubscriptionBook.saved[0].marks.count, 3)
    }

    func testCorrectingAPaymentDoesNotChangeWhetherTheRestCount() throws {
        let work = spend(300, "NUBE", at(11, 12), wallet: true)
        work.markUncounted(.reimbursed)
        try choose(.payment, work, at(11, 13))
        let next = spend(300, "NUBE", at(12, 12), wallet: true)
        try choose(.payment, next, at(12, 13))
        XCTAssertEqual(SubscriptionBook.saved[0].counts, false)
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 0)
        // Y al pasar a «Solo» con otro precio, el plan tampoco cuenta.
        SubscriptionBook.change(SubscriptionBook.saved[0].id) { $0.terms[0].amount = "350" }
        RepeatSwitch.writeAlone(SubscriptionBook.saved[0].id, in: context, primary: "MXN", now: at(12, 20))()
        XCTAssertEqual(FixedPlan.saved.map(\.counts), [false], "Sí quedó el plan, sin contar")
        XCTAssertEqual(try budget(at(1, 5, year: 2027)).reserved, 0)
    }

    func testDeletingItsOnlyPaymentTakesTheChargeAlong() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 24))
        XCTAssertEqual(RepeatSwitch.onlyPaid(by: gym, in: context, primary: "MXN", now: at(12, 24))?.id, SubscriptionBook.saved[0].id)
        let gone = try XCTUnwrap(SubscriptionBook.saved.first)
        SubscriptionBook.remove(gone.id)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        SubscriptionBook.restore(gone)
        XCTAssertEqual(state(gym, at(12, 24)).how, .payment, "Deshacer lo regresa")
    }

    // MARK: Segunda revisión independiente (24 dic)

    /// Una suscripción con un pago ya junto a su cobro.
    private func waiting(_ amount: Decimal, rule: RepeatRule, first: Date, day: Int? = nil, paid: Date, due: Date) throws -> Expense {
        SubscriptionBook.add(Subscription(name: "Seguro", icon: "shield", color: 0,
                                          terms: .init(from: first, amount: amount, currency: "MXN", rule: rule, first: first, day: day)))
        let payment = spend(amount, "Seguro", paid, wallet: true)
        try context.save()
        SubscriptionBook.change(SubscriptionBook.saved[0].id) { $0.join(SubscriptionBook.payment(payment, primary: "MXN"), to: due) }
        return payment
    }

    /// Pagado antes de su día y por la tarde: no se aparta ni se anota otra vez.
    func testPaidAheadInTheEveningIsNotWrittenAgain() throws {
        let cases: [(RepeatRule, Date, Date, Date)] = [
            (.months(12), at(12, 28), at(12, 24, hour: 18), at(12, 24, hour: 20)),
            (.months(2), at(12, 28), at(12, 24, hour: 18), at(12, 24, hour: 20)),
            (.semimonthly, at(12, 31), at(12, 28, hour: 18), at(12, 28, hour: 20))
        ]
        for (rule, due, paid, now) in cases {
            for key in keys { UserDefaults.standard.set("", forKey: key) }
            for row in try rows() { context.delete(row) }
            let payment = try waiting(900, rule: rule, first: due, day: rule.kind == .months ? 28 : nil, paid: paid, due: due)
            try choose(.alone, payment, rule: rule, now)
            XCTAssertEqual(state(payment, now), .alone, "\(rule)")
            XCTAssertEqual(try budget(now).reserved, 0, "\(rule)")
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 10, year: 2027)), 0, "\(rule)")
        }
    }

    /// Otra frecuencia y «Solo» en el mismo guardado: cuenta desde el cobro pagado, no desde el pago.
    func testAnotherRuleAndAloneAtOnceCountsFromTheChargePaid() throws {
        let now = at(1, 5, year: 2027), paid = at(1, 2, year: 2027)
        let yearly = try waiting(900, rule: .monthly, first: at(12, 31), day: 31, paid: paid, due: at(12, 31))
        try choose(.alone, yearly, rule: .months(12), now)
        XCTAssertEqual(try budget(now).reserved, 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 30, year: 2027)), 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 31, hour: 10, year: 2027)), 1)

        for key in keys { UserDefaults.standard.set("", forKey: key) }
        for row in try rows() { context.delete(row) }
        let monthly = try waiting(500, rule: .weeks(1), first: at(12, 28), paid: paid, due: at(12, 28))
        try choose(.alone, monthly, rule: .monthly, now)
        XCTAssertEqual(try budget(now).reserved, 500)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 29, year: 2027)), 1, "Enero no se pierde")
    }

    /// Era de cada mes y pasa a cada dos: el de diciembre ya no es un cobro.
    func testWithAnotherRuleTheUnpaidOneIsNoLongerACharge() throws {
        let rent = spend(8_000, "Renta", at(11, 20))
        try choose(.payment, rent, at(11, 21))
        try choose(.alone, rent, rule: .months(2), at(12, 24))
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
        XCTAssertEqual(try rows().count, 1)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(1, 21, year: 2027)), 1)
    }

    /// El pago del 12 corregido al 10 en la misma edición sigue siendo el del 12.
    func testCorrectingItsDayWhileTurningItAloneWritesNothingElse() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 13))
        let was = state(gym, at(12, 24))
        gym.date = at(12, 10)
        let settle = RepeatSwitch.apply(.init(how: .alone), to: gym, from: was, dateUnchanged: false, in: context,
                                        primary: "MXN", now: at(12, 24))
        try context.save()
        settle()
        XCTAssertEqual(try rows().count, 1)
        XCTAssertEqual(try budget(at(12, 24)).reserved, 0)
    }

    /// Uno de madrugada también se anota.
    func testAnUnpaidOneOfTheSmallHoursIsWrittenDown() throws {
        let rent = spend(8_000, "Renta", at(11, 1, hour: 1))
        try choose(.payment, rent, rule: .semimonthly, at(11, 2))
        let class1 = try rows().count
        let before = try budget(at(11, 20)).reserved
        try choose(.alone, rent, rule: .semimonthly, at(11, 20))
        let after = try budget(at(11, 20))
        XCTAssertEqual(try rows().count, class1 + 1)
        XCTAssertEqual(after.reserved + 8_000, before)
    }

    /// Dos iPhone sin red lo pasan a «Solo»: los dos hacen el mismo, no dos.
    func testTurnedAloneOnTwoPhonesItIsOne() throws {
        let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
        try choose(.payment, gym, at(12, 13))
        let id = SubscriptionBook.saved[0].id.uuidString
        try choose(.alone, gym, at(12, 24))
        XCTAssertEqual(gym.fixedID, id)
    }

    /// La lista que llega de iCloud no borra lo que solo este iPhone sabe, ni regresa lo quitado.
    func testAPlanOnlyThisPhoneHasOutlivesTheOneFromICloud() {
        func plan(_ name: String) -> FixedPlan { FixedPlan(merchant: name, amount: "299", currency: "MXN", firstDate: at(1, 5, year: 2027)) }
        let mine = plan("Netflix"), theirs = plan("Renta"), gone = plan("Luz")
        let then = at(12, 20), removed = [gone.id.uuidString: then]
        let joined = FixedPlan.join(mine: FixedPlan.encode([mine, gone]), remote: FixedPlan.encode([theirs, gone]), removed: removed)
        XCTAssertEqual(FixedPlan.decode(joined).map(\.merchant), ["Renta", "Netflix"], "Lo quitado no regresa de ningún lado")
        // Vuelto a poner después, con el mismo id, sí se queda.
        let again = FixedPlan.replacing([], with: [gone], removed: removed, now: at(12, 21))
        XCTAssertEqual(FixedPlan.decode(FixedPlan.join(mine: FixedPlan.encode(again.list), remote: FixedPlan.encode([gone]),
                                                       removed: again.removed)).map(\.made), [at(12, 21)])
    }

    func testTakingOneAwayAndPuttingItBack() {
        let plan = FixedPlan(merchant: "Luz", amount: "299", currency: "MXN", firstDate: at(1, 5, year: 2027))
        func removed() -> [String: Date] { FixedPlan.removed(UserDefaults.standard.string(forKey: FixedPlan.removedKey) ?? "") }
        func alive() -> [String] {
            FixedPlan.decode(FixedPlan.join(mine: "", remote: FixedPlan.encode(FixedPlan.saved), removed: removed())).map(\.merchant)
        }
        FixedPlan.save([plan])
        XCTAssertTrue(removed().isEmpty)
        XCTAssertEqual(alive(), ["Luz"])
        FixedPlan.save([])
        XCTAssertEqual(Set(removed().keys), [plan.id.uuidString])
        // Quitado y vuelto a poner en el mismo instante, y otra vez.
        for _ in 0..<3 {
            FixedPlan.save([plan])
            XCTAssertEqual(alive(), ["Luz"])
            FixedPlan.save([])
            XCTAssertEqual(FixedPlan.join(mine: "", remote: FixedPlan.encode([plan]), removed: removed()), "[]")
        }
    }

    /// El respaldo es de cuando esperaba el pago: el plan de después no regresa del otro iPhone.
    func testABackupTakesAwayThePlansItDoesNotHave() {
        let after = FixedPlan(merchant: "Netflix", amount: "299", currency: "MXN", firstDate: at(1, 5, year: 2027))
        let inBackup = FixedPlan(merchant: "Renta", amount: "8000", currency: "MXN", firstDate: at(1, 1, year: 2027))
        FixedPlan.save([inBackup])
        let backup = DailyBackup.Settings.current()
        FixedPlan.save([after])
        let otherPhone = FixedPlan.encode(FixedPlan.saved)
        DailyBackup.Settings.restore(backup)
        XCTAssertEqual(FixedPlan.saved.map(\.merchant), ["Renta"])
        let joined = FixedPlan.join(mine: otherPhone, remote: UserDefaults.standard.string(forKey: FixedPlan.key) ?? "",
                                    removed: FixedPlan.removed(UserDefaults.standard.string(forKey: FixedPlan.removedKey) ?? ""))
        XCTAssertEqual(FixedPlan.decode(joined).map(\.merchant), ["Renta"], "Ni regresa Netflix ni se pierde Renta")
    }

    // MARK: La app se cierra a la mitad

    /// Corta justo en medio: el almacén ya se guardó (o no) y los ajustes todavía no.
    private func cut(_ how: HowNoted?, _ expense: Expense, _ now: Date, saved: Bool) throws {
        let settle = RepeatSwitch.apply(.init(how: how), to: expense, from: state(expense, now), dateUnchanged: true,
                                        in: context, primary: "MXN", now: now)
        _ = try PairedSave.prepare(context, after: expense) { settle() }
        if saved { try context.save() } else { context.rollback() }
    }

    func testClosedHalfwayItIsNeitherTwiceNorLost() throws {
        let now = at(12, 24), next = at(1, 5, year: 2027)
        for saved in [true, false] {
            for (from, to) in [(HowNoted.payment, HowNoted?.some(.alone)), (.alone, .payment)] {
                let name = "\(from) a \(String(describing: to)), guardado: \(saved)"
                for key in keys { UserDefaults.standard.set("", forKey: key) }
                for row in try rows() { context.delete(row) }
                let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
                try context.save()
                try choose(from, gym, now)
                try cut(to, gym, now, saved: saved)
                PairedSave.recover(in: context)
                // Otra vez no cambia nada.
                PairedSave.recover(in: context)
                XCTAssertEqual(state(gym, now).how, saved ? to : from, name)
                XCTAssertEqual(try budget(next).reserved, 650, name)
                XCTAssertEqual(try rows().count, 1, name)
                XCTAssertNil(UserDefaults.standard.data(forKey: PairedSave.journalKey), name)
            }
        }
    }

    func testADeleteClosedHalfwayTakesItsChargeOrKeepsBoth() throws {
        for saved in [true, false] {
            for key in keys { UserDefaults.standard.set("", forKey: key) }
            for row in try rows() { context.delete(row) }
            let gym = spend(650, "GIMNASIO", at(12, 12), wallet: true)
            try context.save()
            try choose(.payment, gym, at(12, 24))
            // Otro idéntico, como de un CSV: no es el que se borra.
            spend(650, "GIMNASIO", at(12, 12), wallet: true)
            try context.save()
            let id = SubscriptionBook.saved[0].id, gone = PairedSave.Row(gym)
            context.delete(gym)
            _ = try PairedSave.prepare(context, gone: gone) { SubscriptionBook.remove(id) }
            XCTAssertEqual(SubscriptionBook.saved.count, 1, "Todavía no se escribe")
            if saved { try context.save() } else { context.rollback() }
            PairedSave.recover(in: context)
            XCTAssertEqual(SubscriptionBook.saved.count, saved ? 0 : 1)
            XCTAssertEqual(try rows().count, saved ? 1 : 2)
        }
    }

    /// Solo cambió que ya no cuenta, y no alcanzó a guardarse: sus cobros siguen apartándose.
    func testOnlyNotCountingClosedHalfwayIsNotTakenAsSaved() throws {
        let gym = spend(649.95, "GIMNASIO", at(12, 12), wallet: true)
        try context.save()
        try choose(.payment, gym, at(12, 24))
        let before = SubscriptionBook.stored
        for saved in [false, true] {
            gym.countedAmount = 0
            _ = try PairedSave.prepare(context, after: gym) { SubscriptionBook.remove(SubscriptionBook.saved[0].id) }
            if saved { try context.save() } else { context.rollback() }
            PairedSave.recover(in: ModelContext(context.container))
            XCTAssertEqual(SubscriptionBook.stored == before, !saved, "guardado: \(saved)")
        }
    }

    /// Mientras la app estaba cerrada llegó otro plan de iCloud: al terminar, quedan los dos.
    func testFinishingLateKeepsWhatCameMeanwhile() throws {
        func plan(_ name: String) -> FixedPlan { FixedPlan(merchant: name, amount: "299", currency: "MXN", firstDate: at(1, 5, year: 2027)) }
        let old = plan("Luz"), new = plan("Agua"), other = plan("Gimnasio")
        FixedPlan.save([old])
        _ = try PairedSave.prepare(context) { FixedPlan.save([new]) }
        FixedPlan.save([old, other])
        PairedSave.recover(in: context)
        XCTAssertEqual(Set(FixedPlan.saved.map(\.merchant)), ["Agua", "Gimnasio"])
    }

    // MARK: Dos con el mismo nombre

    func testItWarnsOfTheSameNameInEitherKind() throws {
        let rent = spend(8_000, "Renta", at(12, 1))
        try choose(.alone, rent, at(12, 2))
        let gym = spend(650, "GIMNASIO", at(12, 12))
        try choose(.payment, gym, at(12, 24))
        XCTAssertTrue(RepeatSwitch.isTaken("renta", in: context, now: at(12, 24)))
        XCTAssertTrue(RepeatSwitch.isTaken("Gimnasio", in: context, now: at(12, 24)))
        XCTAssertFalse(RepeatSwitch.isTaken("renta", in: context, besides: rent, now: at(12, 24)))
        XCTAssertFalse(RepeatSwitch.isTaken("Luz", in: context, now: at(12, 24)))
    }
}
