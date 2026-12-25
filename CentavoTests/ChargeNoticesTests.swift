import CentavoCore
import SwiftData
import XCTest
@testable import Centavo

/// El aviso antes de un cobro (AV-A, 2026-12-24): suena una vez, dice lo de hoy y abre ese cobro.
@MainActor
final class ChargeNoticesTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let calendar = Calendar.current
    private var now: Date { at(12, 24, hour: 10) }

    override func setUp() async throws {
        container = try ModelContainer(for: Expense.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    override func tearDown() async throws { container = nil }

    private func at(_ month: Int, _ day: Int, hour: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @discardableResult
    private func add(_ name: String, _ amount: Decimal, first: Date, rule: RepeatRule = .monthly, estimated: Bool = false,
                     notice: Bool? = true) -> Subscription {
        let one = Subscription(name: name, icon: "cloud", color: 1,
                               terms: .init(from: calendar.startOfDay(for: first), amount: amount, currency: CurrencyPreference.current,
                                            estimated: estimated, rule: rule, first: first))
        SubscriptionBook.add(one)
        if let notice { ReminderBook.set(one.id.uuidString, to: notice, at: now) }
        return one
    }

    private func notices(at now: Date? = nil) throws -> [ChargeNotices.Notice] {
        try XCTUnwrap(ChargeNotices.notices(in: context, now: now ?? self.now))
    }

    // MARK: Lo que dice y cuándo

    func testTomorrowsChargeIsToldOnceWithItsNameAndPrice() throws {
        let one = add("Ondas", 129, first: at(10, 26))
        let told = try notices().filter { $0.fires.year == 2026 }
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told[0].fires, DateComponents(year: 2026, month: 12, day: 25, hour: 9))
        XCTAssertTrue(told[0].title.contains("Ondas"), told[0].title)
        XCTAssertTrue(told[0].body.contains("129"), told[0].body)
        XCTAssertEqual(ChargeNotices.route(told[0].link, in: context), .detail(one.id))
    }

    func testNothingIsToldUntilItIsTurnedOn() throws {
        add("Ondas", 129, first: at(10, 26), notice: nil)
        add("Nube", 49, first: at(10, 26), notice: false)
        XCTAssertEqual(try notices(), [])
    }

    func testSeveralTheSameDayAreOneAndOpenTheList() throws {
        add("Cine Norte", 199, first: at(10, 26))
        add("Nube Clara", 49, first: at(10, 26))
        let told = try notices().filter { $0.fires.year == 2026 }
        XCTAssertEqual(told.count, 1)
        XCTAssertTrue(told[0].title.contains("2"), told[0].title)
        XCTAssertTrue(told[0].body.contains("Cine Norte") && told[0].body.contains("Nube Clara"), told[0].body)
        XCTAssertEqual(ChargeNotices.route(told[0].link, in: context), .all)
    }

    func testAYearlyOneIsToldAWeekBefore() throws {
        add("Trazo Pro", 960, first: at(1, 10, year: 2027), rule: .months(12))
        XCTAssertEqual(try notices().first?.fires, DateComponents(year: 2027, month: 1, day: 3, hour: 9))
    }

    private func addYearly(due: Date, since: Date) -> Subscription {
        let one = add("Dominio", 960, first: due, rule: .months(12), notice: nil)
        ReminderBook.set(one.id.uuidString, to: true, at: since)
        return one
    }

    /// Guardado con menos de una semana, avisa este año; lo que dice cambia con el día.
    func testAYearlyOneSavedLateIsToldThisYear() throws {
        let price = SubscriptionWords.price(960, currency: CurrencyPreference.current, main: CurrencyPreference.current)
        let near = addYearly(due: at(12, 28), since: now)
        var told = try notices()
        XCTAssertEqual(told.map(\.fires.day), [27, 21])
        XCTAssertEqual(told.first?.title, "Mañana se cobra Dominio")
        XCTAssertEqual(told.first?.body, "\(price) por un año. Estás a tiempo de cancelar.")
        XCTAssertEqual(ChargeNotices.next(of: near.id.uuidString, in: context, now: now)?.lead, 1)
        SubscriptionBook.remove(near.id)

        let tomorrow = addYearly(due: at(12, 25), since: now)
        told = try notices()
        XCTAssertEqual(told.first?.fires, DateComponents(year: 2026, month: 12, day: 25, hour: 9))
        XCTAssertEqual(told.first?.title, "Hoy se cobra Dominio")
        XCTAssertEqual(told.first?.body, "\(price) por un año.", "Ese día ya no se promete que se pueda cancelar")
        SubscriptionBook.remove(tomorrow.id)
    }

    /// Con otro identificador, el que ya sonó no vuelve a sonar.
    func testOneAlreadyToldStaysToldUnderAnotherId() {
        ReminderBook.set("viejo", to: true, at: at(12, 1))
        ReminderBook.carry(from: "viejo", to: "nuevo")
        XCTAssertEqual(ReminderBook.since("nuevo"), at(12, 1))
    }

    /// Cambiarle el día cuenta como pedirlo de nuevo; guardarlo sin tocar nada, no.
    func testOnlyAnotherDayAsksForItAgain() throws {
        ReminderBook.set("anual", to: true, at: at(12, 1, year: 2020))
        let opened = NoticeChoice(id: "anual", rule: .months(12), anchor: at(12, 28))
        opened.settle("anual", rule: .months(12), anchor: at(12, 28))
        XCTAssertEqual(ReminderBook.since("anual"), at(12, 1, year: 2020))
        opened.settle("anual", rule: .months(12), anchor: at(12, 30))
        XCTAssertGreaterThan(try XCTUnwrap(ReminderBook.since("anual")), at(12, 1, year: 2020))
    }

    func testTheDayInsideASentenceGoesInLowercase() {
        guard Locale.current.language.languageCode == .spanish else { return }
        XCTAssertEqual(SubscriptionWords.dayInSentence(at(12, 24), now: now), "hoy")
        XCTAssertEqual(SubscriptionWords.dayInSentence(at(12, 25), now: now), "mañana")
        XCTAssertEqual(SubscriptionWords.dayInSentence(at(1, 2, year: 2027), now: now), "sáb 2 ene 2027")
    }

    /// Una fecha de otro año dice cuál, en cualquier cobro; las de este año, no.
    func testADateOfAnotherYearSaysWhich() {
        let next = at(10, 20, year: 2027), soon = at(12, 30)
        for text in [SubscriptionWords.day(next, now: now), SubscriptionWords.shortDay(next, now: now),
                     SubscriptionWords.listDay(next, now: now), SubscriptionWords.dayInSentence(next, now: now)] {
            XCTAssertTrue(text.contains("2027"), text)
            XCTAssertFalse(text.contains(".") , text)
        }
        for text in [SubscriptionWords.day(soon, now: now), SubscriptionWords.shortDay(soon, now: now), SubscriptionWords.listDay(soon, now: now)] {
            XCTAssertFalse(text.contains("20"), text)
        }
        XCTAssertFalse(SubscriptionWords.day(at(1, 1, year: 2027), now: at(12, 31)).contains("2027"), "Es mañana")
        XCTAssertFalse(SubscriptionWords.listDay(next, now: now, underItsMonth: true).contains("2027"), "Ya lo dice el título")
    }

    /// Dos del mismo año lo dicen una vez; si cambian de año, cada uno el suyo.
    func testTheTwoThatFollowSayTheirYearOnce() {
        let both = SubscriptionWords.following(.monthly, anchor: at(12, 26), day: nil, after: at(12, 26), now: now)
        XCTAssertEqual(both.components(separatedBy: "2027").count, 2, both)
        let across = SubscriptionWords.following(.monthly, anchor: at(11, 28), day: nil, after: at(11, 28), now: now)
        XCTAssertEqual(across.components(separatedBy: "2027").count, 2, across)
        let yearly = SubscriptionWords.following(.months(12), anchor: at(10, 20), day: nil, after: at(10, 20), now: now)
        XCTAssertTrue(yearly.contains("2027") && yearly.contains("2028"), yearly)
    }

    /// Encendido siempre quiere decir que va a sonar.
    func testWithoutPermissionItIsNeverShownOn() {
        XCTAssertFalse(ChargeNotices.works(isOn: true, access: .denied))
        XCTAssertTrue(ChargeNotices.works(isOn: true, access: .allowed))
        XCTAssertTrue(ChargeNotices.works(isOn: true, access: .unasked), "Ahí se pide")
        XCTAssertFalse(ChargeNotices.works(isOn: false, access: .allowed))
    }

    /// Nunca con el «≈» de la pantalla: en un aviso se dice con palabras.
    func testAnAmountThatChangesIsSaidAsAGuess() throws {
        add("Luz", 430, first: at(10, 26), estimated: true)
        let body = try XCTUnwrap(notices().first?.body)
        XCTAssertTrue(body.contains("430"), body)
        XCTAssertFalse(body.contains("≈"), body)
        XCTAssertNotEqual(body.prefix(1), "$")
    }

    // MARK: Las frases, en los dos idiomas

    /// Lo que dice en español, palabra por palabra: también la clave de su inglés, abajo.
    func testWhatItSaysInSpanish() throws {
        let price = { (amount: Decimal) in SubscriptionWords.price(amount, currency: CurrencyPreference.current, main: CurrencyPreference.current) }
        func only(_ name: String, _ amount: Decimal, estimated: Bool = false, rule: RepeatRule = .monthly) throws -> ChargeNotices.Notice {
            let one = add(name, amount, first: at(1, 20, year: 2027), rule: rule, estimated: estimated)
            defer { SubscriptionBook.remove(one.id) }
            return try XCTUnwrap(notices().first)
        }
        let monthly = try only("Ondas", 129)
        XCTAssertEqual(monthly.title, "Mañana se cobra Ondas")
        XCTAssertTrue(monthly.body.hasPrefix("\(price(129)), "), monthly.body)
        let light = try only("Luz", 430, estimated: true)
        XCTAssertEqual(light.body, "Cerca de \(price(430)).")
        let yearly = try only("Dominio", 960, rule: .months(12))
        XCTAssertEqual(yearly.title, "En 7 días se renueva Dominio")
        XCTAssertEqual(yearly.body, "\(price(960)) por un año. Estás a tiempo de cancelar.")
        XCTAssertEqual(try only("Seguro", 960, estimated: true, rule: .months(12)).body, "Cerca de \(price(960)) por un año. Estás a tiempo de cancelar.")

        for name in ["Cine Norte", "Nube Clara"] { add(name, 49, first: at(12, 28)) }
        for name in ["Dominio", "Seguro"] { add(name, 960, first: at(1, 20, year: 2027), rule: .months(12)) }
        let told = try notices()
        XCTAssertEqual(told.first?.title, "Mañana se cobran 2")
        XCTAssertEqual(told.first?.body, "Cine Norte y Nube Clara.")
        XCTAssertTrue(told.contains { $0.title == "En 7 días se renuevan 2" })
    }

    func testWhatItSaysInEnglish() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let english = try XCTUnwrap(Bundle(path: path))
        func say(_ key: String, _ arguments: CVarArg...) -> String {
            String(format: english.localizedString(forKey: key, value: nil, table: nil), arguments: arguments)
        }
        XCTAssertEqual(say("Mañana se cobra %@", "Ondas"), "Ondas is charged tomorrow")
        XCTAssertEqual(say("Mañana se cobran %lld", 2), "2 charges tomorrow")
        XCTAssertEqual(say("En 7 días se renueva %@", "Dominio"), "Dominio renews in 7 days")
        XCTAssertEqual(say("En 7 días se renuevan %lld", 2), "2 charges renew in 7 days")
        XCTAssertEqual(say("Hoy se cobra %@", "Dominio"), "Dominio is charged today")
        XCTAssertEqual(say("Hoy se cobran %lld", 2), "2 charges today")
        XCTAssertEqual(say("%@ por un año.", "$960"), "$960 for a year.")
        XCTAssertEqual(say("Cerca de %@ por un año.", "$960"), "About $960 for a year.")
        XCTAssertEqual(say("Cerca de %@.", "$430"), "About $430.")
        XCTAssertEqual(say("%@ por un año. Estás a tiempo de cancelar.", "$960"), "$960 for a year. You still have time to cancel.")
        XCTAssertEqual(say("Cerca de %@ por un año. Estás a tiempo de cancelar.", "$960"), "About $960 for a year. You still have time to cancel.")
    }

    // MARK: Nunca el aviso viejo

    func testPaidAheadItIsNotTold() throws {
        let one = add("Ondas", 129, first: at(10, 26))
        let expense = Expense(amount: 129, currencyMarker: CurrencyPreference.current, merchant: "Ondas", date: at(12, 24, hour: 9), category: "Suscripciones")
        context.insert(expense)
        try context.save()
        let payment = SubscriptionBook.payment(expense, primary: CurrencyPreference.current)
        SubscriptionBook.change(one.id) { $0.join(payment, to: at(12, 26)) }
        XCTAssertEqual(try notices().filter { $0.fires.year == 2026 }, [])
        XCTAssertEqual(try notices().first?.fires.month, 1, "El de enero sí")
    }

    /// El del día 1, pagado el 31: es de otro mes.
    func testNextMonthsPaidAheadIsNotTold() throws {
        let one = add("Ondas", 129, first: at(10, 1))
        let expense = Expense(amount: 129, currencyMarker: CurrencyPreference.current, merchant: "Ondas", date: at(12, 30, hour: 9), category: "Suscripciones")
        context.insert(expense)
        try context.save()
        let payment = SubscriptionBook.payment(expense, primary: CurrencyPreference.current)
        SubscriptionBook.change(one.id) { $0.join(payment, to: at(1, 1, year: 2027)) }
        XCTAssertEqual(try notices(at: at(12, 30, hour: 10)).first?.fires, DateComponents(year: 2027, month: 1, day: 31, hour: 9))
    }

    func testStoppedOrDeletedItIsNotTold() throws {
        let one = add("Ondas", 129, first: at(10, 26)), other = add("Nube", 49, first: at(10, 27))
        SubscriptionBook.change(one.id) { $0.cancel(now: now, paid: []) }
        SubscriptionBook.remove(other.id)
        XCTAssertEqual(try notices(), [])
    }

    func testChangedItIsToldAsItIsNow() throws {
        let one = add("Ondas", 129, first: at(12, 26))
        SubscriptionBook.change(one.id) {
            var terms = Subscription.Terms(from: calendar.startOfDay(for: at(12, 28)), amount: 159, currency: CurrencyPreference.current, first: at(12, 28))
            terms.estimated = false
            $0.change(to: terms, lastPaid: nil, now: now)
        }
        let first = try XCTUnwrap(notices().first)
        XCTAssertEqual(first.fires.day, 27)
        XCTAssertTrue(first.body.contains("159"), first.body)
    }

    // MARK: Los que la app anota

    func testOneTheAppWritesDownIsToldAndOpensItsExpense() throws {
        let rent = Expense(amount: 9500, currencyMarker: CurrencyPreference.current, merchant: "Renta", date: at(11, 28, hour: 9))
        ExpenseEditorView.setRepeats(rent, repeats: true, rule: .monthly, date: rent.date, now: now)
        rent.fixedID = "renta"
        context.insert(rent)
        try context.save()
        ReminderBook.set("renta", to: true)
        let first = try XCTUnwrap(notices().first)
        XCTAssertEqual(first.fires, DateComponents(year: 2026, month: 12, day: 27, hour: 9))
        XCTAssertEqual(ChargeNotices.route(first.link, in: context), .expense(rent.persistentModelID))
    }

    func testOneStillToStartIsToldOnItsFirstDay() throws {
        let plan = FixedPlan(merchant: "Gimnasio", amount: "600", currency: CurrencyPreference.current, category: nil, card: nil, rule: nil,
                             firstDate: at(12, 28, hour: 9))
        FixedPlan.save([plan])
        ReminderBook.set(plan.id.uuidString, to: true)
        let first = try XCTUnwrap(notices().first)
        XCTAssertEqual(first.fires.day, 27)
        XCTAssertEqual(ChargeNotices.route(first.link, in: context), .plan(plan.id))
    }

    /// De «Espera tu pago» a «Se anota solo» sigue siendo el mismo cobro.
    func testItStaysOnWhenItChangesHowItIsNoted() throws {
        let one = add("Ondas", 129, first: at(12, 28))
        try RepeatSwitch.turnAlone(one.id, from: at(12, 28), in: context, now: now) { _ in }
        let told = try notices()
        XCTAssertEqual(told.first?.fires.day, 27)
        XCTAssertEqual(ChargeNotices.route(try XCTUnwrap(told.first).link, in: context), .plan(one.id))
    }

    func testGoneSinceItWasToldItOpensTheList() {
        XCTAssertEqual(ChargeNotices.route(ChargeNotices.link(UUID().uuidString), in: context), .all)
    }

    // MARK: El interruptor

    func testAYearlyOneComesOnAndAMonthlyOneDoesNot() {
        XCTAssertTrue(NoticeChoice().isOn(.months(12)))
        XCTAssertFalse(NoticeChoice().isOn(.monthly))
        var said = NoticeChoice()
        said.chosen = false
        XCTAssertFalse(said.isOn(.months(12)), "Apagado a mano, se queda apagado")
    }

    func testOpeningAnOldYearlyOneDoesNotTurnItOn() {
        let old = NoticeChoice(id: "anual", rule: .months(12), anchor: now)
        XCTAssertFalse(old.isOn(.months(12)))
        old.settle("anual", rule: .months(12), anchor: now)
        XCTAssertNil(ReminderBook.choice("anual"), "Sin decir nada: «Cobros» todavía lo sugiere")
        XCTAssertTrue(NoticeChoice(id: "mensual", rule: .monthly, anchor: now).isOn(.months(12)), "Al volverse anual, sí")
    }

    /// Sin encender nada, nada queda escrito ni se pide el permiso (`settle` solo pide si está encendido).
    func testSavingAMonthlyOneSaysNothing() {
        NoticeChoice().settle("mensual", rule: .monthly, anchor: now)
        XCTAssertEqual(ReminderBook.stored, "")
    }

    func testAYearlyOneTurnedOffIsNotSuggestedAgain() {
        var said = NoticeChoice()
        said.chosen = false
        said.settle("anual", rule: .months(12), anchor: now)
        XCTAssertEqual(ReminderBook.choice("anual"), false)
    }

    func testItTravelsWithTheRestOfTheSettings() {
        ReminderBook.set("a", to: true)
        XCTAssertTrue(BudgetSync.keys.contains(ReminderChoice.key))
        XCTAssertNotNil(DailyBackup.Settings.current()[ReminderChoice.key])
    }
}
