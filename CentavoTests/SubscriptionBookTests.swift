import CentavoCore
import SwiftData
import XCTest
@testable import Centavo

/// The subscriptions next to the real expenses (SU2, 2026-12-24): nothing said of a subscription
/// changes an expense, nothing is counted twice, and they travel in the backup.
@MainActor
final class SubscriptionBookTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var savedList = ""
    private var savedDismissed = ""
    private let calendar = Calendar.current

    override func setUp() async throws {
        savedList = SubscriptionBook.stored
        savedDismissed = UserDefaults.standard.string(forKey: Subscription.dismissedKey) ?? ""
        UserDefaults.standard.set("", forKey: Subscription.key)
        UserDefaults.standard.set("", forKey: Subscription.dismissedKey)
        container = try ModelContainer(for: Expense.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedList, forKey: Subscription.key)
        UserDefaults.standard.set(savedDismissed, forKey: Subscription.dismissedKey)
        container = nil
    }

    private func at(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @discardableResult
    private func spend(_ amount: Decimal, _ merchant: String, _ date: Date, marker: String = "$") -> Expense {
        let expense = Expense(amount: amount, currencyMarker: marker, merchant: merchant, date: date, category: "Suscripciones")
        context.insert(expense)
        return expense
    }

    private func sub(_ name: String, _ amount: Decimal, day: Int, currency: String = "MXN") -> Subscription {
        Subscription(name: name, icon: "cloud", color: 1,
                     terms: .init(from: at(10, day), amount: amount, currency: currency, first: at(10, day)))
    }

    private func rows() throws -> [Expense] {
        try context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date)]))
    }

    private func snapshot(_ list: [Subscription], budget: Decimal = 8000, now: Date) throws -> WidgetSnapshot {
        TodayBudget.snapshot(budget: budget, rows: try rows(), originals: [], plans: [], primary: "MXN", month: now, now: now,
                             mode: .spread, history: "", subscriptions: list)
    }

    // MARK: Mes con mes

    private func reserved(_ list: [Subscription], now: Date) throws -> Decimal {
        let month = MonthNavigator.bounds(of: now)
        return SubscriptionBook.budgetPart(list, rows: try rows().filter { $0.date >= month.start && $0.date < month.end },
                                           primary: "MXN", month: now, now: now, in: context).reserved
    }

    /// Pagado el 31 un cobro del 1: el 1 no se vuelve a apartar, ni con el mes todavía vacío.
    func testPaidTheMonthBeforeIsNotSetApartAgain() throws {
        spend(300, "NUBE", at(11, 30))
        try context.save()
        XCTAssertEqual(try reserved([sub("Nube", 300, day: 1)], now: at(12, 1)), 0)
    }

    /// Un cobro de noviembre pagado el 1 de diciembre no paga también el que sigue.
    func testAPaymentOfLastMonthsChargeDoesNotHideTheNext() throws {
        var one = sub("Nube", 300, day: 1)
        one.terms = [.init(from: at(11, 25), amount: 300, currency: "MXN", rule: .weeks(2), first: at(11, 25))]
        let late = spend(300, "NUBE", at(12, 1))
        try context.save()
        one.join(SubscriptionPayment(index: 0, date: late.date, amount: 300, currency: "MXN", merchant: "NUBE"), to: at(11, 25))
        XCTAssertEqual(try reserved([one], now: at(12, 2)), 600, "Faltan el del 9 y el del 23")
    }

    func testAListThatDoesNotReadIsKeptBeforeWritingOverIt() {
        UserDefaults.standard.set("[{\"id\":", forKey: Subscription.key)
        defer { UserDefaults.standard.removeObject(forKey: SubscriptionBook.unreadableKey) }
        SubscriptionBook.add(sub("Nube", 300, day: 1))
        XCTAssertEqual(SubscriptionBook.saved.count, 1)
        XCTAssertEqual(UserDefaults.standard.string(forKey: SubscriptionBook.unreadableKey), "[{\"id\":")
    }

    // MARK: Los gastos no cambian

    func testNothingSaidOfASubscriptionChangesAnExpense() throws {
        for month in 10...12 { spend(79, "VOCES", at(month, 8)) }
        spend(499, "RED DEL VALLE", at(12, 17))
        try context.save()
        let before = try rows().map(\.backedUp)

        let payments = SubscriptionBook.payments(try rows(), primary: "MXN")
        let found = try XCTUnwrap(RepeatedPayment.find(in: payments, subscriptions: [], dismissed: [], now: at(12, 20)).first)
        let joined = found.subscription(icon: "mic", color: 2)
        SubscriptionBook.add(joined)
        SubscriptionBook.change(joined.id) { $0.rename(to: "Podcasts") }
        SubscriptionBook.change(joined.id) { $0.separate(payments[0], from: self.at(10, 8)) }
        SubscriptionBook.change(joined.id) { $0.cancel(now: self.at(12, 20)) }
        SubscriptionBook.change(joined.id) { $0.resume(now: self.at(12, 21)) }
        SubscriptionBook.remove(joined.id)
        SubscriptionBook.dismiss(found.id)

        XCTAssertFalse(context.hasChanges, "Una suscripción no toca el almacén de gastos")
        XCTAssertEqual(try rows().map(\.backedUp), before)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
    }

    // MARK: El presupuesto

    func testAChargeToComeIsSetApartAndItsPaymentIsNotCountedTwice() throws {
        let list = [sub("Internet", 500, day: 15)]
        let waiting = try snapshot(list, now: at(12, 10))
        XCTAssertEqual(waiting.reserved, 500)
        XCTAssertEqual(waiting.fixedSpent, 0)

        spend(500, "Internet", at(12, 15))
        try context.save()
        let paid = try snapshot(list, now: at(12, 16))
        XCTAssertEqual(paid.reserved, 0)
        XCTAssertEqual(paid.fixedSpent, 500)
        XCTAssertEqual(paid.spent, 500, "El pago se cuenta una sola vez")
    }

    func testALikelyPaymentIsNotSetApartToo() throws {
        spend(500, "RED DEL VALLE", at(12, 17))
        try context.save()
        let shot = try snapshot([sub("Internet", 500, day: 15)], now: at(12, 20))
        XCTAssertEqual(shot.reserved, 0, "Ya salió: apartarlo lo contaría dos veces")
        XCTAssertEqual(shot.fixedSpent, 0, "Nadie ha dicho que sea ese")
    }

    func testAnotherCurrencyIsNeverSetApart() throws {
        XCTAssertEqual(try snapshot([sub("Nube", 3, day: 28, currency: "USD")], now: at(12, 10)).reserved, 0)
    }

    func testWithoutSubscriptionsTheBudgetIsTheSame() throws {
        spend(120, "Taxi", at(12, 3))
        try context.save()
        let shot = try snapshot([], now: at(12, 10))
        XCTAssertEqual(shot.reserved, 0)
        XCTAssertEqual(shot.fixedSpent, 0)
        XCTAssertEqual(shot.spent, 120)
    }

    // MARK: Dos aparatos

    /// Cambiadas sin red en los dos: cada uno escribe solo lo que le falta, y luego nadie contesta más.
    func testTwoPhonesEndWithTheSameList() throws {
        let internet = sub("Internet", 500, day: 15), cloud = sub("Nube", 300, day: 1)
        for (mine, remote) in [([internet], [cloud]), ([cloud], [internet])] {
            let here = Subscription.encode(mine), there = Subscription.encode(remote)
            let first = SubscriptionBook.join(mine: here, remote: there)
            let both = try XCTUnwrap(first.local)
            XCTAssertEqual(first.cloud, both)
            XCTAssertEqual(Set(Subscription.decode(both).map(\.name)), ["Internet", "Nube"])
            let other = SubscriptionBook.join(mine: there, remote: both)
            XCTAssertEqual(other.local, both)
            XCTAssertNil(other.cloud, "Ya no hay nada que contestar")
        }
        // Una lista que esta versión no entiende no se toca, ni se pierde la de aquí.
        let unknown = SubscriptionBook.join(mine: Subscription.encode([internet]), remote: "{\"version\":2}")
        XCTAssertTrue(unknown.local == nil && unknown.cloud == nil)
    }

    func testDeletedItIsHiddenButKeptForTheOtherPhone() {
        let one = sub("Internet", 500, day: 15)
        SubscriptionBook.add(one)
        let otherPhone = SubscriptionBook.stored
        SubscriptionBook.remove(one.id)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
        SubscriptionBook.add(sub("Nube", 300, day: 1))
        XCTAssertEqual(Subscription.decode(SubscriptionMerge.merge(SubscriptionBook.stored, otherPhone)).map(\.name), ["Nube"])
    }

    // MARK: El respaldo

    func testTheyTravelInTheBackupAndComeBack() throws {
        let one = sub("Internet", 500, day: 15)
        SubscriptionBook.add(one)
        SubscriptionBook.dismiss("voces|MXN")
        let settings = DailyBackup.Settings.current()
        UserDefaults.standard.removeObject(forKey: Subscription.key)
        UserDefaults.standard.removeObject(forKey: Subscription.dismissedKey)
        DailyBackup.Settings.restore(settings)
        // As a new one: the one there was, deleted here, must not come back from another phone.
        XCTAssertEqual(SubscriptionBook.saved.map(\.name), [one.name])
        XCTAssertEqual(SubscriptionBook.saved.map(\.terms), [one.terms])
        XCTAssertEqual(SubscriptionBook.dismissed(UserDefaults.standard.string(forKey: Subscription.dismissedKey) ?? ""),
                       ["voces|MXN"])
        XCTAssertTrue(DailyBackup.personalKeys.contains(Subscription.key))
        XCTAssertTrue(BudgetSync.keys.contains(Subscription.key) && BudgetSync.keys.contains(Subscription.dismissedKey))
    }

    /// A backup made by 347, which didn't know them: it says nothing, so the ones here stay.
    func testABackupFromBeforeThemKeepsTheOnesHere() {
        var before = DailyBackup.Settings.current()
        before[Subscription.key] = nil
        before[Subscription.dismissedKey] = nil
        before[SubscriptionBook.unreadableKey] = nil
        var one = sub("Internet", 500, day: 15)
        one.marks["2026-11-15"] = .init(skipped: true)
        SubscriptionBook.add(one)
        SubscriptionBook.dismiss("voces|MXN")
        let list = SubscriptionBook.stored
        XCTAssertTrue(DailyBackup.Settings.isBeforeSubscriptions(before))
        DailyBackup.Settings.restore(before)
        XCTAssertEqual(SubscriptionBook.stored, list, "Ni cambia ni entra como nueva")
        XCTAssertEqual(SubscriptionBook.dismissed(UserDefaults.standard.string(forKey: Subscription.dismissedKey) ?? ""),
                       ["voces|MXN"])
        let question = BackupSettingsView.question("Respaldo.", plan: .copyToFolder, folder: "Al día", keepsSubscriptions: true)
        XCTAssertTrue(question.contains(String(localized: "Este respaldo es anterior a los cobros que esperan tu pago; se quedan los que tienes.")))
    }

    /// One made with them, with a list: it rules.
    func testABackupWithAListReplacesTheOnesHere() {
        SubscriptionBook.add(sub("Internet", 500, day: 15))
        let backup = DailyBackup.Settings.current()
        UserDefaults.standard.set("", forKey: Subscription.key)
        SubscriptionBook.add(sub("Nube", 300, day: 1))
        XCTAssertFalse(DailyBackup.Settings.isBeforeSubscriptions(backup))
        DailyBackup.Settings.restore(backup)
        XCTAssertEqual(SubscriptionBook.saved.map(\.name), ["Internet"])
    }

    /// One made with them, before adding any: it says there were none, and it rules too.
    func testABackupWithNoneTakesAwayTheOnesHere() {
        UserDefaults.standard.removeObject(forKey: Subscription.key)
        let backup = DailyBackup.Settings.current()
        XCTAssertFalse(DailyBackup.Settings.isBeforeSubscriptions(backup))
        XCTAssertFalse(BackupSafetyPlan.isConfigured(backup, keys: [Subscription.key]), "Sin ninguna, el iPhone sigue vacío")
        SubscriptionBook.add(sub("Nube", 300, day: 1))
        DailyBackup.Settings.restore(backup)
        XCTAssertTrue(SubscriptionBook.saved.isEmpty)
    }

    // MARK: Los ejemplos

    /// Los datos de ejemplo usan su propio cajón: abrirlos no cambia las suscripciones de verdad.
    func testOpeningTheExamplesLeavesTheSavedListAsItWas() throws {
        SubscriptionBook.save([sub("Nube Clara", 300, day: 20)])
        SubscriptionBook.dismiss("ondas")
        let list = SubscriptionBook.stored, dismissed = UserDefaults.standard.string(forKey: Subscription.dismissedKey)
        for arguments in [["-centavo-demo", "-centavo-cobros", "-centavo-cobros-extremos"], ["-centavo-demo"], ["-centavo-empty"]] {
            _ = try DemoData.makeContainer(arguments: arguments)
            XCTAssertEqual(SubscriptionBook.stored, list, "Los ejemplos cambiaron la lista guardada: \(arguments)")
            XCTAssertEqual(UserDefaults.standard.string(forKey: Subscription.dismissedKey), dismissed)
        }
    }

    // MARK: Por qué bajó la cifra

    /// Lo que se anota solo y lo que espera el pago se llaman igual: «cobros» (NO2, 2026-12-24).
    func testWhatIsSetApartIsCalledCobros() throws {
        SubscriptionBook.save([sub("Nube Clara", 300, day: 20)])
        let now = at(12, 10)
        let line = try XCTUnwrap(MonthStatus.budgetSentence(in: context, budget: 9_300, now: now, primary: "MXN"))
        XCTAssertTrue(line.contains("apartados para cobros"), line)
        XCTAssertFalse(line.contains("fijos") || line.contains("suscripciones"), line)
        let siri = try MonthStatus.todaySentence(in: context, budget: 9_300, now: now, primary: "MXN", explains: true)
        XCTAssertTrue(siri.contains("300"), siri)
        XCTAssertTrue(siri.contains("para cobros"), siri)
    }

    /// Sin nada por venir, no se dice nada de más.
    func testWithoutSubscriptionsNothingIsAdded() throws {
        let now = at(12, 10)
        let siri = try MonthStatus.todaySentence(in: context, budget: 9_300, now: now, primary: "MXN", explains: true)
        XCTAssertFalse(siri.contains("cobros"), siri)
        let plain = try snapshot([], now: now)
        XCTAssertNil(plain.subscriptionsToCome)
        XCTAssertNil(plain.subscriptionsSpent)
    }

    /// Lo pagado y lo que viene, cada parte aparte y sin cambiar la suma.
    func testTheSumKnowsHowMuchIsSubscriptions() throws {
        spend(120, "Ondas", at(12, 3))
        let list = [sub("Ondas", 120, day: 3), sub("Nube Clara", 300, day: 20)]
        let now = at(12, 10)
        let pace = try XCTUnwrap(try snapshot(list, now: now).pace(at: now))
        XCTAssertEqual(pace.subscriptionsToCome, 300)
        XCTAssertEqual(pace.subscriptionsMonth, 420)
        XCTAssertEqual(pace.fixedMonth, 420)
    }

    // MARK: El calendario

    /// Con el 28 de diciembre abierto, al pasar a enero se encendía un momento el 28 de enero.
    func testADayPickedInOneMonthIsNotPickedInAnother() {
        let december = MonthNavigator.bounds(of: at(12, 1)).start
        let january = MonthNavigator.month(offsetBy: 1, from: december)
        XCTAssertEqual(MonthPick(month: december).holding(28, on: december), 28)
        XCTAssertNil(MonthPick(month: december).holding(28, on: january))
        XCTAssertNil(MonthPick().holding(28, on: december))
    }

    func testTheMonthShowsWhatWasPaidWhatComesAndWhatToCheck() throws {
        spend(129, "Ondas", at(12, 3))
        spend(500, "RED DEL VALLE", at(12, 17))
        try context.save()
        let list = [sub("Ondas", 129, day: 3), sub("Internet", 500, day: 15), sub("Nube", 3, day: 28, currency: "USD")]
        let month = MonthNavigator.bounds(of: at(12, 1))
        let charges = MonthCharges.make(viewed: at(12, 20), now: at(12, 20), subscriptions: list, dismissed: [], rows: try rows(),
                                        covering: month, originals: [], plans: [], primary: "MXN",
                                        catalog: .empty)
        XCTAssertEqual(charges.items.map(\.status), [.paid, .ask, .next])
        XCTAssertEqual(charges.items.map(\.day), [3, 15, 28])
        XCTAssertEqual(MonthCharges.totals(charges.items, main: "MXN").map(\.currency), ["MXN", "USD"])
    }

    func testAMonthAheadBecomesThisMonthAndNeverGoesPast() {
        XCTAssertEqual(ViewedMonth.offset(2, from: at(11, 30), to: at(12, 1), calendar: calendar), 1)
        XCTAssertEqual(ViewedMonth.offset(1, from: at(10, 30), to: at(12, 1), calendar: calendar), 0)
    }

    // MARK: Las fechas que siguen

    func testTheFollowingChargesAreTheTwoAfterTheOneShown() {
        let calendar = Calendar.current
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 12))! }
        let monthly = SubscriptionWords.following(.monthly, anchor: day(1, 31), day: 31, after: day(1, 31))
        XCTAssertTrue(monthly.contains("28") && monthly.contains("31"), "El 31 no se queda en 28: \(monthly)")
        let yearly = SubscriptionWords.following(.months(12), anchor: day(5, 20), day: nil, after: day(5, 20))
        XCTAssertTrue(yearly.contains("2028") && yearly.contains("2029"), "La misma fecha dos veces: \(yearly)")
        XCTAssertTrue(yearly.contains("may\u{00A0}2028") || yearly.contains("May\u{00A0}20"), "Una fecha puede partirse en dos renglones: \(yearly)")
    }
}
