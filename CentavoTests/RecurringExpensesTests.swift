import CentavoCore
import SwiftData
import XCTest
@testable import Centavo

/// Fixed expenses logging themselves, against an in-memory store.
final class RecurringExpensesTests: XCTestCase {
    private var context: ModelContext!
    private let calendar = Calendar.current

    /// `logDue` also starts the fixed expenses planned in the app's settings: a test must not
    /// pick up whatever the simulator had saved (a plan left there made one test log twice).
    private var savedPlans: [FixedPlan] = []

    override func tearDown() {
        FixedPlan.save(savedPlans)
    }

    override func setUpWithError() throws {
        savedPlans = FixedPlan.saved
        // Lo que dijo otra prueba no cuenta en ésta.
        forgetWhatWasSaid()
        FixedPlan.save([])
        let container = try ModelContainer(
            for: Expense.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        context = ModelContext(container)
    }

    private func at(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9))!
    }

    private func all() throws -> [Expense] {
        try context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date)]))
    }

    private func addNetflix() -> Expense {
        let netflix = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix",
                              date: at(8, 24), category: "Suscripciones")
        netflix.repeatsMonthly = true
        netflix.repeatsThrough = netflix.date
        context.insert(netflix)
        return netflix
    }

    func testLogsEachMonthThatCameWithEverythingCopied() throws {
        _ = addNetflix()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 2)
        let copies = try all().filter { $0.isRepeat == true }
        XCTAssertEqual(copies.map(\.date), [at(9, 24), at(10, 24)])
        XCTAssertEqual(copies.first?.amount, 219)
        XCTAssertEqual(copies.first?.category, "Suscripciones")
        XCTAssertEqual(copies.first?.currencyMarker, "MXN")
        XCTAssertNil(copies.first?.repeatsMonthly, "Una copia no debe generar más copias")
    }

    func testRunningAgainLogsNothingNew() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
        XCTAssertEqual(try all().count, 3)
    }

    func testADeletedCopyStaysDeleted() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let october = try XCTUnwrap(all().last)
        context.delete(october)
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 31)), 0)
        XCTAssertEqual(try all().count, 2)
    }

    func testStoppingItStopsTheCopies() throws {
        let netflix = addNetflix()
        netflix.repeatsMonthly = nil
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(12, 31)), 0)
    }

    /// Another phone on the same iCloud already logged October before this one heard of it.
    func testACopyFromAnotherDeviceIsNotRepeated() throws {
        _ = addNetflix()
        let fromOtherPhone = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(10, 24))
        fromOtherPhone.isRepeat = true
        context.insert(fromOtherPhone)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 1, "Solo septiembre")
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.count, 2)
    }

    /// Asked for the 31st, started on the 30th: October still lands on the 31st.
    func testTheDayAskedForIsKept() throws {
        let rent = Expense(amount: 9500, currencyMarker: "MXN", merchant: "Renta", date: at(9, 30))
        rent.repeatsMonthly = true
        rent.repeatsThrough = rent.date
        rent.repeatDay = 31
        context.insert(rent)
        try RecurringExpenses.logDue(in: context, now: at(10, 31).addingTimeInterval(3600))
        XCTAssertEqual(try all().last?.date, at(10, 31))
    }

    // MARK: Other rules

    private func addCleaning(rule: RepeatRule = .weeks(1)) -> Expense {
        // Monday 5 October 2026.
        let cleaning = Expense(amount: 500, currencyMarker: "MXN", merchant: "Limpieza", date: at(10, 5))
        cleaning.repeatsMonthly = true
        cleaning.repeatsThrough = cleaning.date
        cleaning.repeatRule = rule.stored
        context.insert(cleaning)
        return cleaning
    }

    func testAWeeklyOneLogsEveryMondayThatCame() throws {
        _ = addCleaning()
        // Monday the 19th at 8:00: the 9:00 one has not come yet.
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 8))!
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: now), 1)
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.date), [at(10, 12)])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 19)), 1, "Llegó el de las 9:00")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 19)), 0)
    }

    func testTwoWeeklyChargesInOneMonthAreTwoCopies() throws {
        _ = addCleaning()
        try RecurringExpenses.logDue(in: context, now: at(10, 31))
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.count, 3, "12, 19 y 26 de octubre")
    }

    func testWhatIsComingThisMonthIsSetApart() throws {
        let cleaning = addCleaning()
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 12))!
        try RecurringExpenses.logDue(in: context, now: now)
        let reserved = FixedOutlook.reserved(originals: [cleaning], plans: [], primary: "MXN", now: now)
        XCTAssertEqual(reserved, 500, "Solo falta el lunes 26")
    }

    func testCopiesOfOneThatDoesNotCountDoNotCountEither() throws {
        let netflix = addNetflix()
        netflix.markUncounted(.reimbursed)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let copies = try all().filter { $0.isRepeat == true }
        XCTAssertEqual(copies.count, 2)
        XCTAssertTrue(copies.allSatisfy(\.isUncounted), "Una copia volvió a contar")
        XCTAssertEqual(copies.map(\.reason), [.reimbursed, .reimbursed])
        XCTAssertEqual(copies.map(\.amount), [219, 219], "La copia perdió su monto real")
    }

    func testOneThatDoesNotCountSetsNothingApart() throws {
        let cleaning = addCleaning()
        cleaning.markUncounted(.betweenAccounts)
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 12))!
        try RecurringExpenses.logDue(in: context, now: now)
        XCTAssertEqual(FixedOutlook.reserved(originals: [cleaning], plans: [], primary: "MXN", now: now), 0)
        cleaning.markCounted()
        XCTAssertEqual(FixedOutlook.reserved(originals: [cleaning], plans: [], primary: "MXN", now: now), 500)
    }

    func testAFixedExpenseThatStartsLaterLogsNothingUntilItsDay() throws {
        let plan = FixedPlan(merchant: "Gimnasio", amount: "650", currency: "MXN", rule: RepeatRule.monthly.stored,
                             firstDate: at(11, 3))
        UserDefaults.standard.set(FixedPlan.encode([plan]), forKey: FixedPlan.key)
        defer { UserDefaults.standard.removeObject(forKey: FixedPlan.key) }
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
        XCTAssertTrue(try all().isEmpty, "Nada con fecha futura")
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 3)), 1)
        let original = try XCTUnwrap(all().first)
        XCTAssertEqual(original.repeatsMonthly, true)
        // Its own fraction of a millisecond (the tie-break between devices), never more.
        XCTAssertEqual(original.date.timeIntervalSince1970, at(11, 3).timeIntervalSince1970, accuracy: 0.001)
        XCTAssertTrue(FixedPlan.saved.isEmpty, "El plan ya empezó")
    }

    /// Two fixed expenses that look the same (two children at one school) each log their copy.
    func testTwoIdenticalFixedExpensesEachLogTheirCopy() throws {
        for _ in 0..<2 {
            let school = Expense(amount: 5_000, currencyMarker: "MXN", merchant: "Colegio", date: at(8, 5))
            school.repeatsMonthly = true
            school.repeatsThrough = school.date
            context.insert(school)
        }
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 4)
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.count, 4)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
    }

    /// Copies from before the ids still count: nothing is logged twice after the update.
    func testCopiesFromBeforeIdsAreNotLoggedAgain() throws {
        let netflix = addNetflix()
        let old = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(9, 24))
        old.isRepeat = true
        context.insert(old)
        netflix.repeatsThrough = at(8, 24)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 1)
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.date), [at(9, 24), at(10, 24)])
    }

    /// Two devices on one iCloud logging the same copy leave one.
    func testTheSameCopyTwiceIsLeftOnce() throws {
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let twin = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(9, 24))
        twin.isRepeat = true
        twin.fixedOf = netflix.fixedID
        context.insert(twin)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.count, 1)
    }

    /// Two devices each logged the copy: both keep the same one, never each its own.
    func testTheCopyKeptIsTheSameOnEveryDevice() throws {
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(8, 30))
        netflix.fixedID = "netflix"
        for id in ["b", "a"] {
            let copy = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(9, 24))
            copy.isRepeat = true
            copy.fixedOf = "netflix"
            copy.fixedID = id
            context.insert(copy)
        }
        netflix.repeatsThrough = at(9, 24)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.fixedID), ["a"])
    }

    /// Two phones wrote the same charge down and one was corrected: the one that stays has the
    /// correction, whichever goes.
    func testTheCorrectedAmountStaysWhicheverCopyGoes() throws {
        for corrected in ["a", "b"] {
            try all().forEach(context.delete)
            let netflix = addNetflix()
            netflix.fixedID = "netflix"
            netflix.repeatsThrough = at(9, 24)
            for id in ["b", "a"] {
                let copy = Expense(amount: id == corrected ? 260 : 219, currencyMarker: "MXN", merchant: "Netflix", date: at(9, 24),
                                   category: "Suscripciones")
                copy.isRepeat = true
                copy.fixedOf = "netflix"
                copy.fixedID = id
                if id == corrected { copy.markUncounted(.reimbursed) }
                context.insert(copy)
            }
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            let left = try all().filter { $0.isRepeat == true }
            XCTAssertEqual(left.map(\.fixedID), ["a"], "Cada equipo debe quedarse con la misma")
            XCTAssertEqual(left.first?.amount, 260, "Se perdió la corrección de «\(corrected)»")
            XCTAssertEqual(left.first?.isUncounted, true)
        }
    }

    /// Two phones turned the same charge to «Solo», each from its own last payment: both were
    /// paid, so both stay, and only one repeats.
    func testAPaymentFromWalletIsNeverDeletedAsATwin() throws {
        for (date, raw) in [(at(8, 24), "$219.00"), (at(8, 25), "$219.50")] {
            let paid = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: date)
            paid.rawAmount = raw
            paid.repeatsMonthly = true
            paid.repeatsThrough = paid.date
            paid.fixedID = "netflix"
            context.insert(paid)
        }
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(8, 30))
        XCTAssertEqual(try all().compactMap(\.rawAmount).sorted(), ["$219.00", "$219.50"], "Se borró un pago hecho")
        XCTAssertEqual(try all().filter { $0.repeatsMonthly == true }.map(\.date), [at(8, 24)])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(9, 30)), 1, "Se anota una vez, no dos")
        XCTAssertEqual(try all().compactMap(\.rawAmount).count, 2)
    }

    /// Netflix on the 5th is stopped on Nov 10, and that day another Netflix charge of the same
    /// amount (Oct 20) is marked as fixed. The old one's copy of Nov 5 was taken for the new
    /// one's charge of Nov 20, which was then never logged (2026-11-11).
    func testTheCopiesOfAStoppedOneDoNotStandInForAnother() throws {
        let old = Expense(amount: 299, currencyMarker: "MXN", merchant: "Netflix", date: at(10, 5))
        old.repeatsMonthly = true
        old.repeatsThrough = old.date
        context.insert(old)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 10)), 1, "El del 5 de noviembre")
        RecurringExpenses.stopRepeating(old)

        let new = Expense(amount: 299, currencyMarker: "MXN", merchant: "Netflix", date: at(10, 20))
        context.insert(new)
        new.repeatsMonthly = true
        new.repeatDay = 20
        new.repeatsThrough = RecurringExpenses.repeatsThrough(for: new.date, rule: .monthly, day: 20, wasRepeating: false,
                                                              current: nil, now: at(11, 10), calendar: calendar)
        try context.save()

        let later = at(11, 20).addingTimeInterval(3600)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: later), 1, "El cobro del 20 de noviembre se anota")
        let ofTheNewOne = try all().filter { $0.isRepeat == true && $0.fixedOf == new.fixedID }
        XCTAssertEqual(ofTheNewOne.map(\.date), [at(11, 20)])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: later), 0)
        XCTAssertEqual(try all().count, 4, "Los dos de octubre, el 5 y el 20 de noviembre")
    }

    /// The stopped one itself (now a copy of itself) doesn't stand in for another either.
    func testAStoppedOneDoesNotStandInForAnother() throws {
        let old = Expense(amount: 8_000, currencyMarker: "MXN", merchant: "Renta", date: at(11, 5))
        old.repeatsMonthly = true
        old.repeatsThrough = old.date
        context.insert(old)
        try RecurringExpenses.logDue(in: context, now: at(11, 6))
        RecurringExpenses.stopRepeating(old)

        let new = Expense(amount: 8_000, currencyMarker: "MXN", merchant: "Renta", date: at(10, 20))
        new.repeatsMonthly = true
        new.repeatsThrough = new.date
        context.insert(new)
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 21)), 1)
        XCTAssertEqual(try all().filter { $0.fixedOf == new.fixedID }.map(\.date), [at(11, 20)])
    }

    /// Stopping one of two fixed expenses that look the same leaves the other logging as before.
    func testStoppingOneOfTwoAlikeLeavesTheOtherLogging() throws {
        var schools: [Expense] = []
        for _ in 0..<2 {
            let school = Expense(amount: 5_000, currencyMarker: "MXN", merchant: "Colegio", date: at(8, 5))
            school.repeatsMonthly = true
            school.repeatsThrough = school.date
            context.insert(school)
            schools.append(school)
        }
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(9, 30)), 2)
        RecurringExpenses.stopRepeating(schools[0])
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 1, "Octubre, solo del que sigue")
        XCTAssertEqual(try all().filter { $0.fixedOf == schools[1].fixedID }.map(\.date), [at(9, 5), at(10, 5)])
    }

    /// A copy of a series that isn't here stands in for nothing: another one with the same name and amount
    /// skipped its own charge (2026-12-25). Better twice than lost.
    func testACopyOfASeriesThatIsNotHereDoesNotTakeAnothersPlace() throws {
        _ = addNetflix()
        let orphan = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(9, 24))
        orphan.isRepeat = true
        orphan.fixedOf = "el-id-que-perdio"
        orphan.fixedID = "copia"
        context.insert(orphan)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 2, "Septiembre y octubre")
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.date), [at(9, 24), at(9, 24), at(10, 24)])
    }

    /// A plan two devices started is one fixed expense: the same id, one copy a month.
    func testAPlanStartedTwiceLogsOnce() throws {
        let plan = FixedPlan(merchant: "Gym", amount: "500", currency: "MXN", category: nil, rule: nil, firstDate: at(8, 10))
        context.insert(RecurringExpenses.original(from: plan))
        context.insert(RecurringExpenses.original(from: plan))
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(9, 30)), 1)
    }

    /// «Renta, día 31» planned in a 30-day month keeps repeating on the 31st.
    func testThePlannedDayIsKept() {
        let plan = FixedPlan(merchant: "Renta", amount: "9000", currency: "MXN", category: nil, rule: nil,
                             firstDate: at(11, 30), day: 31)
        XCTAssertEqual(RecurringExpenses.original(from: plan).repeatDay, 31)
    }

    // MARK: Borrado o cambiado de día en el otro iPhone

    /// El otro iPhone lo borró; este, que no lo sabía, no lo repone ni se queda con el suyo.
    func testAChargeDeletedOnTheOtherPhoneDoesNotComeBack() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let copy = try XCTUnwrap(all().last)
        RecurringExpenses.answer(RecurringExpenses.chargeID(copy), row: "la-del-otro", gone: true)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().map(\.date), [at(8, 24), at(9, 24)])
        // Todavía sin anotar aquí: tampoco lo anota.
        try all().first?.repeatsThrough = at(9, 24)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 30)), 1, "El del mes siguiente sí")
    }

    /// Lo corregido aquí, o lo que llegó de Wallet, nunca se borra por lo que dijo el otro.
    func testWhatWasCorrectedHereStays() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let copy = try XCTUnwrap(all().last)
        copy.amount = 249
        RecurringExpenses.answer(RecurringExpenses.chargeID(copy), row: "la-del-otro", gone: true)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().last?.amount, 249)
    }

    /// Lo quitado llega antes que el cambio de la propia copia (la movió, o la borró y deshizo): no se
    /// borra aquí, porque ese borrado viajaría a los dos.
    func testTheVeryOneThatWasMovedIsNeverDeletedHere() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let copy = try XCTUnwrap(all().last)
        XCTAssertNotNil(copy.fixedID)
        RecurringExpenses.answer(RecurringExpenses.chargeID(copy), row: copy.fixedID, gone: true)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().count, 3)
    }

    func testUndoingTheDeletionKeepsIt() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let charge = try RecurringExpenses.chargeID(XCTUnwrap(all().last))
        RecurringExpenses.answer(charge, row: "la-del-otro", gone: true)
        RecurringExpenses.answer(charge, row: "la-del-otro", gone: false)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().count, 3)
    }

    // MARK: Revisión independiente de «Datos a salvo» (25 dic)

    private func copy(of netflix: Expense, _ date: Date, _ amount: Decimal, id: String) -> Expense {
        let copy = Expense(amount: amount, currencyMarker: "MXN", merchant: "Netflix", date: date, category: "Suscripciones")
        (copy.isRepeat, copy.fixedOf, copy.fixedID) = (true, netflix.fixedID, id)
        context.insert(copy)
        return copy
    }

    /// Subió de precio aquí; el otro iPhone, que no lo sabía, anotó el de antes.
    func testTheOldPriceDoesNotComeBackFromTheOtherPhone() throws {
        for old in ["a", "b"] {
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough, netflix.amount) = ("netflix", at(10, 24), 249)
            netflix.amount = 219
            let was = RecurringExpenses.words(netflix)
            netflix.amount = 249
            RecurringExpenses.answer(original: netflix, gone: false, was: was)
            // También el primer mes, sin ningún cobro anterior con el precio de antes.
            if old == "a" { _ = copy(of: netflix, at(9, 24), 219, id: "sep") }
            for id in ["b", "a"] { _ = copy(of: netflix, at(10, 24), id == old ? 219 : 249, id: id) }
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(10, 30))
            let left = try all().filter { $0.date == at(10, 24) }
            XCTAssertEqual(left.map(\.fixedID), ["a"])
            XCTAssertEqual(left.first?.amount, 249, "Volvió el precio de antes con la copia «\(old)»")
        }
    }

    /// Corregido a mano dos meses seguidos: el segundo no es «el precio de antes», ni al juntarse con
    /// el del otro iPhone ni si allá se quitó.
    func testTheSameCorrectionTwoMonthsInARowStays() throws {
        for corrected in ["a", "b"] {
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(10, 24))
            _ = copy(of: netflix, at(9, 24), 249, id: "sep")
            for id in ["b", "a"] { _ = copy(of: netflix, at(10, 24), id == corrected ? 249 : 219, id: id) }
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(10, 30))
            XCTAssertEqual(try all().map(\.amount), [219, 249, 249], "Se perdió la corrección de «\(corrected)»")
        }
        let last = try XCTUnwrap(all().last)
        RecurringExpenses.answer(RecurringExpenses.chargeID(last), row: "la-del-otro", gone: true)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().count, 3, "Se borró lo corregido a mano")
    }

    /// La misma fila, que iCloud devolvió con la fecha redondeada mientras se restauraba: no es otra.
    /// La que cada iPhone anotó por su lado sí, aunque la diferencia sea de décimas de milésima.
    func testTheSameRowRoundedByICloudIsNotATwin() throws {
        for (apart, left) in [(0.000_000_2, 3), (0.000_1, 2)] {
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
            _ = copy(of: netflix, at(9, 24), 219, id: "a")
            _ = copy(of: netflix, at(9, 24).addingTimeInterval(apart), 219, id: "a")
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            XCTAssertEqual(try all().count, left, "A \(apart) s")
        }
    }

    /// Igual con el original: si se tomara por gemelo, se borraría el restaurado y luego llegaría el
    /// borrado del viejo, y se perdería la serie completa.
    func testARestoredOriginalRoundedByICloudIsNotATwin() throws {
        for (apart, left) in [(0.000_000_2, 2), (0.000_1, 1)] {
            try all().forEach(context.delete)
            for more in [0, apart] {
                let one = addNetflix()
                (one.fixedID, one.date) = ("netflix", one.date.addingTimeInterval(more))
                one.repeatsThrough = at(9, 1)
            }
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(9, 2))
            XCTAssertEqual(try all().count, left, "A \(apart) s")
        }
    }

    /// Con tres copias, lo corregido que pasó a la que se queda no lo cambia la tercera.
    func testTheCorrectionStaysWithThreeCopies() throws {
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        netflix.amount = 249
        let was = RecurringExpenses.words(netflix)
        netflix.amount = 219
        RecurringExpenses.answer(original: netflix, gone: false, was: was)
        _ = copy(of: netflix, at(9, 24), 219, id: "a")
        let mine = copy(of: netflix, at(9, 24), 249, id: "b")
        RecurringExpenses.answer(corrected: mine, was: RecurringExpenses.words(netflix))
        _ = copy(of: netflix, at(9, 24), 219, id: "c")
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().map(\.amount), [219, 249])
    }

    /// Subió por error a 249 y regresó a 219; después, solo octubre se corrigió a 249. Es una corrección,
    /// aunque 249 haya sido «el precio de antes».
    func testACorrectionThatSaysAnEarlierPriceStays() throws {
        for corrected in ["a", "b"] {
            try all().forEach(context.delete)
            UserDefaults.standard.removeObject(forKey: AnsweredCharges.key)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(10, 24))
            for price in [249, 219] as [Decimal] {
                let was = RecurringExpenses.words(netflix)
                netflix.amount = price
                RecurringExpenses.answer(original: netflix, gone: false, was: was)
            }
            let twins = ["b", "a"].map { copy(of: netflix, at(10, 24), 219, id: $0) }
            let mine = try XCTUnwrap(twins.first { $0.fixedID == corrected }), was = RecurringExpenses.words(mine)
            mine.amount = 249
            RecurringExpenses.answer(corrected: mine, was: was)
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(10, 30))
            XCTAssertEqual(try all().map(\.amount), [219, 249], "Se perdió la corrección de «\(corrected)»")
            // Y si después llega que el otro iPhone quitó el suyo, tampoco se borra.
            RecurringExpenses.answer(RecurringExpenses.chargeID(try XCTUnwrap(all().last)), row: "la-del-otro", gone: true)
            try RecurringExpenses.logDue(in: context, now: at(10, 30))
            XCTAssertEqual(try all().count, 2, "Se borró lo corregido a mano")
        }
    }

    /// Cambiado al mismo momento de otro cobro, o de uno ya quitado: los dos siguen.
    func testAChargeMovedOntoAnotherStays() throws {
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let moved = try all()[1]
        moved.date = RecurringExpenses.freeDate(at(10, 24), for: moved, in: context)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().count, 3, "Se borró uno al ponerlo en el día del otro")
        let other = try XCTUnwrap(all().first { $0.isRepeat == true && $0 !== moved })
        RecurringExpenses.Deletion(other, in: context).settle()
        context.delete(other)
        try context.save()
        XCTAssertNotEqual(RecurringExpenses.freeDate(at(10, 24), for: moved, in: context), at(10, 24))
        XCTAssertEqual(RecurringExpenses.freeDate(at(10, 25), for: moved, in: context), at(10, 25))
        XCTAssertEqual(RecurringExpenses.freeDate(at(10, 24), for: netflix, in: context), at(10, 24))
    }

    /// El que se cambió de día ya no existe (el otro iPhone se quedó con el suyo): este es el único.
    func testAMovedChargeIsNotLostWhenTheMovedOneIsGone() throws {
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        let last = try XCTUnwrap(all().last)
        RecurringExpenses.answer(RecurringExpenses.chargeID(last), row: "la-del-otro", gone: true, moved: true)
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().count, 3, "Se borró el único cobro que quedaba")
        // Ya llegó el cambiado de día: ahora sí sobra el de aquí.
        _ = try copy(of: XCTUnwrap(all().first), at(10, 27), 219, id: "la-del-otro")
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().map(\.date), [at(8, 24), at(9, 24), at(10, 27)])
    }

    private func planned() -> FixedPlan {
        FixedPlan(merchant: "Gym", amount: "500", currency: "MXN", category: nil, rule: nil, firstDate: at(8, 10))
    }

    /// Los dos iPhone empezaron el mismo cobro y el primero se corrigió en uno: la corrección se queda.
    func testTheCorrectedFirstChargeOfAPlanStays() throws {
        let plan = planned()
        for correctsTheLater in [true, false] {
            try all().forEach(context.delete)
            let twins = [RecurringExpenses.original(from: plan), RecurringExpenses.original(from: plan)].sorted { $0.date < $1.date }
            twins.forEach(context.insert)
            let corrected = twins[correctsTheLater ? 1 : 0]
            corrected.amount = 650
            RecurringExpenses.answer(original: corrected, gone: false)
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(8, 20))
            XCTAssertEqual(try all().map(\.amount), [650])
        }
    }

    /// Y si se borró en uno, el otro no lo repone, ni vuelve a empezar la serie.
    func testTheDeletedFirstChargeOfAPlanDoesNotComeBack() throws {
        let plan = planned(), deleted = RecurringExpenses.original(from: plan)
        context.insert(deleted)
        let taken = RecurringExpenses.Deletion(deleted, in: context)
        context.delete(deleted)
        try context.save()
        taken.settle()
        context.insert(RecurringExpenses.original(from: plan))
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
        XCTAssertEqual(try all().count, 0)
        FixedPlan.save([plan])
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 0)
        XCTAssertEqual(try all().count, 0)
    }

    /// Con «Deshacer», el mismo regresa y se queda.
    func testTheFirstChargeOfAPlanPutBackStays() throws {
        let first = RecurringExpenses.original(from: planned())
        context.insert(first)
        try context.save()
        RecurringExpenses.Deletion(first, in: context).settle()
        try RecurringExpenses.logDue(in: context, now: at(8, 20))
        XCTAssertEqual(try all().count, 1)
    }

    /// Uno que ya no se repite: lo que los dos iPhone anotaron igual queda una vez; lo distinto, los dos.
    func testTheTwinsOfAStoppedOneAreLeftOnce() throws {
        let netflix = addNetflix()
        netflix.fixedID = "netflix"
        for id in ["b", "a"] { _ = copy(of: netflix, at(9, 24), 219, id: id) }
        for id in ["d", "c"] { _ = copy(of: netflix, at(10, 24), id == "c" ? 300 : 400, id: id) }
        RecurringExpenses.stopRepeating(netflix)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(10, 30))
        XCTAssertEqual(try all().compactMap(\.fixedID).sorted(), ["a", "c", "d", "netflix"])
    }

    /// Al restaurar, la misma fila puede estar dos veces un momento: ninguna borra a la otra.
    func testTheSameRowTwiceIsNotATwin() throws {
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        for _ in 0..<2 { _ = copy(of: netflix, at(9, 24), 219, id: "a") }
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().count, 3)
    }

    /// Cada iPhone anotó el suyo y se borra uno a mano: el otro es el cobro y se queda.
    func testDeletingOneOfTwoAlikeKeepsTheOther() throws {
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let copy = try XCTUnwrap(all().last)
        XCTAssertNotNil(RecurringExpenses.onlyChargeID(copy, in: context))
        let twin = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: copy.date, category: "Suscripciones")
        twin.isRepeat = true
        twin.fixedOf = netflix.fixedID
        context.insert(twin)
        XCTAssertNil(RecurringExpenses.onlyChargeID(twin, in: context))
    }

    /// iCloud redondea la fracción de segundo distinto en cada iPhone: aun así, los dos conservan el mismo.
    func testBothPhonesKeepTheSameOneWhateverTheRounding() throws {
        let day = at(9, 24).addingTimeInterval(0.4)
        for (first, second) in [(day, day.addingTimeInterval(0.000_000_12)), (day.addingTimeInterval(0.000_000_12), day)] {
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 25))
            _ = copy(of: netflix, first, 219, id: "a")
            _ = copy(of: netflix, second, 219, id: "b")
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.fixedID), ["a"])
        }
    }

    /// Cambié uno de día y llega el que anotó el otro iPhone, que conserva el suyo: se queda ese, en el día nuevo.
    func testTheMovedOneIsTheOneBothPhonesKeep() throws {
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix-mudado", at(9, 25))
        let mine = copy(of: netflix, at(9, 24), 219, id: "b")
        let was = RecurringExpenses.chargeID(mine)
        mine.date = at(9, 27)
        mine.card = "Banco azul"
        try context.save()
        RecurringExpenses.answer(was, row: "b", gone: true, moved: true)
        _ = copy(of: netflix, at(9, 24), 219, id: "a")
        try context.save()
        for _ in 0..<2 {
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            let charges = try all().filter { $0.isRepeat == true }
            XCTAssertEqual(charges.map(\.fixedID), ["a"])
            XCTAssertEqual(charges.map(\.date), [at(9, 27)])
            XCTAssertEqual(charges.map(\.card), ["Banco azul"])
        }
        // Con el id mayor, el del otro iPhone es el que se va, allá y aquí.
        _ = copy(of: netflix, at(9, 24), 219, id: "c")
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().filter { $0.isRepeat == true }.map(\.fixedID), ["a"])
    }

    /// De dos iguales se borra la que el otro iPhone también quita, y queda lo que decía la que no toqué.
    func testDeletingTheKeptOneOfTwoDeletesTheOther() throws {
        let netflix = addNetflix()
        netflix.fixedID = "netflix"
        let kept = copy(of: netflix, at(9, 24), 219, id: "a"), other = copy(of: netflix, at(9, 24), 300, id: "b")
        try context.save()
        let one = RecurringExpenses.Deletion(kept, in: context)
        XCTAssertTrue(one.expense === other)
        XCTAssertEqual([kept.amount, other.amount], [300, 219])
        context.rollback()
        XCTAssertTrue(RecurringExpenses.Deletion(other, in: context).expense === other)
        // También el primero de un plan que empezaron los dos: la serie sigue.
        let twin = Expense(amount: 219, currencyMarker: "MXN", merchant: "Netflix", date: at(8, 24).addingTimeInterval(0.000_3))
        (twin.repeatsMonthly, twin.fixedID, twin.repeatsThrough) = (true, "netflix", at(9, 24))
        context.insert(twin)
        XCTAssertTrue(RecurringExpenses.Deletion(netflix, in: context).expense === twin)
        XCTAssertEqual(netflix.repeatsThrough, at(9, 24))
    }

    /// Al restaurar un respaldo anterior al último cobro, el que se vuelve a anotar es el del mismo día y le gana
    /// al viejo: en el otro iPhone, que aún lo tiene, queda uno, el nuevo (`ChargeName.again`).
    func testAChargeWrittenAgainAfterABackupIsTheSameOne() throws {
        defer { UserDefaults.standard.removeObject(forKey: RecurringExpenses.retiredKey) }
        let netflix = addNetflix()
        netflix.fixedID = "netflix"
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let before = try XCTUnwrap(all().last), id = before.fixedID
        RecurringExpenses.noteRestored(try all(), by: [netflix])
        context.delete(before)
        netflix.repeatsThrough = at(8, 24)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let again = try XCTUnwrap(ChargeName(all().last?.fixedID)), first = try XCTUnwrap(ChargeName(id))
        XCTAssertEqual(again.day, first.day)
        XCTAssertLessThan(again.id, first.id)
        // Allá: el viejo y el nuevo juntos, hasta que el viejo se va solo.
        _ = copy(of: netflix, at(9, 24), 219, id: id ?? "")
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().map(\.fixedID), ["netflix", again.id])
    }

    /// Dos pagos distintos del mismo monto, a un mes: los dos se quedan y solo uno se repite.
    func testTwoPaymentsAMonthApartRepeatOnce() throws {
        for date in [at(8, 24), at(9, 24)] {
            let paid = addNetflix()
            (paid.fixedID, paid.date, paid.repeatsThrough, paid.rawAmount) = ("netflix", date, date, "$219.00")
        }
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().count, 2)
        XCTAssertEqual(try all().filter { $0.repeatsMonthly == true }.map(\.date), [at(8, 24)])
    }

    /// Dos originales de una serie en días distintos: uno es el de antes del respaldo y se va solo.
    func testOriginalsOnDifferentDaysAreBothKept() throws {
        for day in [21, 24] {
            let one = addNetflix()
            (one.fixedID, one.date, one.repeatsThrough) = ("netflix", at(8, day), at(9, 24))
        }
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().map(\.date), [at(8, 21), at(8, 24)])
    }

    // MARK: Lo que se quita por repetido se puede recuperar (25 dic)

    /// Lo que este iPhone recuerda de otras pruebas, o de antes, no cuenta en éstas.
    private func forgetWhatWasSaid() {
        for key in [AnsweredCharges.key, SetAside.key, RecurringExpenses.retiredKey] { UserDefaults.standard.removeObject(forKey: key) }
    }

    private func hours(_ count: Double, after date: Date) -> Date { date.addingTimeInterval(count * 3600) }

    /// Cada iPhone anotó el suyo; aquí se quitó uno, y luego el otro se fue: regresa el de aquí, pasado un día.
    func testTheOneTakenAwayComesBackIfNoneIsLeft() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let stays = copy(of: netflix, at(9, 24), 219, id: "a")
        _ = copy(of: netflix, at(9, 24), 219, id: "b")
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().compactMap(\.fixedID), ["netflix", "a"])
        context.delete(stays)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().count, 1, "Puede ser que lo borraran allá: se espera un día")
        try RecurringExpenses.logDue(in: context, now: hours(25, after: at(9, 30)))
        XCTAssertEqual(try all().compactMap(\.fixedID), ["netflix", "b"])
        // Borrado a mano ahora, no regresa nunca.
        let back = try XCTUnwrap(all().last), taken = RecurringExpenses.Deletion(back, in: context)
        context.delete(back)
        try context.save()
        taken.settle()
        for day in [1, 2, 3, 20] { try RecurringExpenses.logDue(in: context, now: hours(Double(24 * day), after: at(10, 1))) }
        XCTAssertEqual(try all().map(\.date), [at(8, 24)])
    }

    /// Si lo borraron a mano en el otro, no regresa; tampoco si el aviso llega cuando ya había regresado.
    func testTheOneDeletedByHandOnTheOtherPhoneStaysDeleted() throws {
        for isLate in [false, true] {
            forgetWhatWasSaid()
            defer { forgetWhatWasSaid() }
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
            let stays = copy(of: netflix, at(9, 24), 219, id: "a")
            _ = copy(of: netflix, at(9, 24), 219, id: "b")
            try context.save()
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            let charge = RecurringExpenses.chargeID(stays)
            context.delete(stays)
            try context.save()
            if !isLate { RecurringExpenses.answer(charge, row: "a", gone: true) }
            for hour in [0.0, 25, 50] { try RecurringExpenses.logDue(in: context, now: hours(hour, after: at(9, 30))) }
            XCTAssertEqual(try all().count, isLate ? 2 : 1)
            RecurringExpenses.answer(charge, row: "a", gone: true)
            for hour in [75.0, 100, 125] { try RecurringExpenses.logDue(in: context, now: hours(hour, after: at(9, 30))) }
            XCTAssertEqual(try all().count, 1)
        }
    }

    /// Lo escrito a mano gana sobre el precio nuevo de la serie, sin importar qué llegó primero.
    func testWhatWasWrittenByHandRulesOverTheSeriesPrice() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let mine = copy(of: netflix, at(9, 24), 219, id: "a"), said = RecurringExpenses.words(mine)
        mine.amount = 712
        try context.save()
        RecurringExpenses.answer(corrected: mine, was: said)
        // El otro iPhone sube el precio de la serie, y lo pone también en ésta.
        (netflix.amount, mine.amount) = (249, 249)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().map(\.amount), [249, 712])
    }

    /// Se borró el primero de la serie: los que cada iPhone anotó de los demás cobros quedan una vez.
    func testTheTwinsOfADeletedSeriesAreLeftOnce() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        netflix.fixedID = "netflix"
        for id in ["b", "a"] { _ = copy(of: netflix, at(9, 24), 219, id: id) }
        context.delete(netflix)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().compactMap(\.fixedID), ["a"])
    }

    /// «Dejar de repetir» en uno para también el del otro, que empezó la misma serie por su lado.
    func testStoppingItOnOnePhoneStopsTheOthers() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let plan = planned(), twins = [RecurringExpenses.original(from: plan), RecurringExpenses.original(from: plan)]
        RecurringExpenses.stopRepeating(twins[0])
        RecurringExpenses.answer(stopped: twins[0])
        context.insert(twins[1])
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 30)), 0)
        context.insert(twins[0])
        try context.save()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(11, 30)), 0)
        XCTAssertEqual(try all().count, 1)
        XCTAssertNil(try all().first?.repeatsMonthly)
    }

    /// Restaurar deja en su lugar lo que ya está aquí, con lo que dice el respaldo, y quita lo demás.
    func testRestoringKeepsTheRowsThatAreAlreadyHere() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        netflix.fixedID = "netflix"
        let coffee = Expense(amount: 50, currencyMarker: "MXN", merchant: "Café", date: at(8, 25))
        let later = Expense(amount: 90, currencyMarker: "MXN", merchant: "Taxi", date: at(8, 26))
        [coffee, later].forEach(context.insert)
        try context.save()
        let new = [try Expense(backup: netflix.backedUp), try Expense(backup: coffee.backedUp)]
        netflix.amount = 300
        RecurringExpenses.replace(try all(), with: new, in: context)
        try context.save()
        let left = try all()
        XCTAssertEqual(left.map(\.amount), [219, 50])
        XCTAssertTrue(left[0] === netflix && left[1] === coffee)
    }

    /// Cambiado al día en que toca el siguiente, todavía sin anotar: el siguiente se anota igual.
    func testMovingOneToTheDayOfTheNextDoesNotSkipIt() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        _ = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let moved = try XCTUnwrap(all().last), before = moved.date
        moved.date = RecurringExpenses.freeDate(at(10, 24), for: moved, in: context)
        XCTAssertTrue(calendar.isDate(moved.date, inSameDayAs: at(10, 24)))
        try context.save()
        RecurringExpenses.answer(moved: moved, from: before)
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 1)
        XCTAssertEqual(try all().filter { calendar.isDate($0.date, inSameDayAs: at(10, 24)) }.count, 2)
        // De regreso a su día, es el suyo otra vez.
        let back = RecurringExpenses.freeDate(before, for: moved, in: context)
        XCTAssertEqual(back, before)
    }

    /// Dos correcciones a mano seguidas y el cobro pasó a otro renglón: manda la última.
    func testTheLastOfTwoCorrectionsRules() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let mine = copy(of: netflix, at(9, 24), 219, id: "a")
        for amount in [628, 186] as [Decimal] {
            let said = RecurringExpenses.words(mine)
            mine.amount = amount
            RecurringExpenses.answer(corrected: mine, was: said)
        }
        mine.amount = 628
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().last?.amount, 186)
    }

    /// Cambiado dos veces, o borrado en el día del siguiente: el siguiente se anota igual.
    func testMovingOneThroughTheDayOfTheNextDoesNotSkipIt() throws {
        for isDeleted in [false, true] {
            forgetWhatWasSaid()
            defer { forgetWhatWasSaid() }
            try all().forEach(context.delete)
            _ = addNetflix()
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            let one = try XCTUnwrap(all().last)
            // A mano, a otra hora del día en que toca el siguiente.
            for day in [at(10, 24).addingTimeInterval(3_600), at(10, 26)] {
                let before = one.date
                one.date = RecurringExpenses.freeDate(day, for: one, in: context)
                try context.save()
                RecurringExpenses.answer(moved: one, from: before)
                if isDeleted { break }
            }
            if isDeleted {
                let taken = RecurringExpenses.Deletion(one, in: context)
                context.delete(taken.expense)
                try context.save()
                taken.settle()
            }
            XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(10, 30)), 1)
            XCTAssertTrue(try all().contains { $0.date == at(10, 24) })
            XCTAssertFalse(try all().contains { $0.date == at(9, 24) })
        }
    }

    /// Al día del primero tampoco: al dejar de repetir serían el mismo.
    func testMovingOneToTheDayOfTheFirstKeepsBoth() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        let one = try XCTUnwrap(all().last)
        one.date = RecurringExpenses.freeDate(at(8, 24), for: one, in: context)
        RecurringExpenses.stopRepeating(netflix)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().count, 2)
    }

    /// Cambiado de día dos veces: solo se anota el día en que tocaba, no la parada de en medio.
    func testOnlyTheDayItWasDueIsNoted() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let mine = copy(of: netflix, at(9, 24), 219, id: "a")
        try context.save()
        for day in [at(9, 26), at(9, 28)] {
            let before = mine.date
            mine.date = day
            RecurringExpenses.answer(moved: mine, from: before)
        }
        let said = PairedSave.read(AnsweredCharges.key, from: .standard)
        XCTAssertEqual(AnsweredCharges.moved(said), [AnsweredCharges.id(of: "netflix", date: at(9, 24))])
    }

    /// Se borra el que se cambió de día. Con el del otro iPhone en el día en que tocaba, no se borra ese cobro;
    /// sin él, sí, y es el del día en que tocaba. Con «Deshacer» queda como estaba.
    func testDeletingAMovedOneIsOfTheDayItWasDue() throws {
        for hasTheOthers in [true, false] {
            forgetWhatWasSaid()
            defer { forgetWhatWasSaid() }
            try all().forEach(context.delete)
            let netflix = addNetflix()
            (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
            let mine = copy(of: netflix, at(9, 24), 219, id: "b")
            mine.date = at(9, 27)
            RecurringExpenses.answer(moved: mine, from: at(9, 24))
            if hasTheOthers { _ = copy(of: netflix, at(9, 24), 219, id: "a") }
            try context.save()
            let taken = RecurringExpenses.Deletion(mine, in: context), date = mine.date
            context.delete(taken.expense)
            try context.save()
            taken.settle()
            let due = AnsweredCharges.id(of: "netflix", date: at(9, 24))
            XCTAssertEqual(Set(AnsweredCharges.gone(PairedSave.read(AnsweredCharges.key, from: .standard)).keys), hasTheOthers ? [] : [due])
            guard !hasTheOthers else { continue }
            let back = copy(of: netflix, date, 219, id: "b")
            RecurringExpenses.answer(putBack: back)
            try context.save()
            XCTAssertEqual(AnsweredCharges.moved(PairedSave.read(AnsweredCharges.key, from: .standard)), [due])
            try RecurringExpenses.logDue(in: context, now: at(9, 30))
            XCTAssertEqual(try all().map(\.date), [at(8, 24), date])
        }
    }

    /// «Deshacer» no es corregir a mano: lo corregido en el otro del mismo cobro se queda.
    func testPuttingOneBackDoesNotWinOverACorrection() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let plan = planned(), twins = [RecurringExpenses.original(from: plan), RecurringExpenses.original(from: plan)]
        twins.forEach(context.insert)
        let said = RecurringExpenses.words(twins[0])
        twins[0].amount = 650
        RecurringExpenses.answer(original: twins[0], gone: false, was: said)
        RecurringExpenses.answer(putBack: twins[1])
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(8, 20))
        XCTAssertEqual(try all().map(\.amount), [650])
    }

    /// El otro iPhone ya lo había cambiado de día, y su aviso no ha llegado: esa parada no es un día en que tocaba.
    func testAStopOnTheWayIsNotADayItWasDue() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let mine = copy(of: netflix, at(9, 27), 219, id: "a")
        try context.save()
        mine.date = at(9, 29)
        RecurringExpenses.answer(moved: mine, from: at(9, 27))
        XCTAssertTrue(AnsweredCharges.moved(PairedSave.read(AnsweredCharges.key, from: .standard)).isEmpty)
    }

    /// Dos series iguales («Colegio» el 5 y el 20) y se borra la primera: la otra no se salta su cobro.
    func testDeletingOneOfTwoAlikeLeavesTheOtherLogging() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        var schools: [Expense] = []
        for (id, day) in [("a", 5), ("b", 20)] {
            let school = Expense(amount: 5_000, currencyMarker: "MXN", merchant: "Colegio", date: at(8, day))
            (school.repeatsMonthly, school.repeatsThrough, school.repeatDay, school.fixedID) = (true, school.date, day, id)
            context.insert(school)
            schools.append(school)
        }
        try RecurringExpenses.logDue(in: context, now: at(9, 10))
        let taken = RecurringExpenses.Deletion(schools[0], in: context)
        context.delete(taken.expense)
        try context.save()
        taken.settle()
        XCTAssertEqual(try RecurringExpenses.logDue(in: context, now: at(9, 21)), 1)
        XCTAssertEqual(try all().map(\.date), [at(8, 20), at(9, 5), at(9, 20)])
    }

    /// El primero se cambia al día de otro ya anotado, y luego se deja de repetir: los dos se quedan.
    func testMovingTheFirstOneOverAnotherAndStoppingKeepsBoth() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        netflix.date = RecurringExpenses.freeDate(at(9, 24), for: netflix, in: context)
        RecurringExpenses.stopRepeating(netflix)
        try context.save()
        try RecurringExpenses.logDue(in: context, now: at(9, 30))
        XCTAssertEqual(try all().count, 2)
    }

    /// Uno corregido que ahora es el primero de la serie («Cuando llegue mi pago» y de regreso) no sale otra vez.
    func testOneThatIsNowTheFirstIsNotBroughtBack() throws {
        forgetWhatWasSaid()
        defer { forgetWhatWasSaid() }
        let netflix = addNetflix()
        (netflix.fixedID, netflix.repeatsThrough) = ("netflix", at(9, 24))
        let mine = copy(of: netflix, at(9, 24), 250, id: "a")
        RecurringExpenses.keep(changed: mine, from: mine.date)
        context.delete(netflix)
        (mine.isRepeat, mine.fixedOf, mine.fixedID, mine.repeatsMonthly, mine.repeatsThrough) = (nil, nil, "netflix", true, mine.date)
        try context.save()
        for day in [25, 27, 29] { try RecurringExpenses.logDue(in: context, now: at(9, day)) }
        XCTAssertEqual(try all().count, 1)
    }
}
