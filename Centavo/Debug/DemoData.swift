import CentavoCore
#if DEBUG
import Foundation
import SwiftData

/// Sample data for the UI tests that photograph the app (see CentavoUITests).
/// Only compiled into Debug builds; it never ships.
///
/// - `-centavo-demo`: an in-memory store with a believable month.
/// - `-centavo-empty`: an in-memory store with nothing in it (the first-launch screen).
/// - `-centavo-portada`, with `-centavo-demo`: a full month for the web page and the store, with
///   payments every day and charges, its shops in the app's language.
/// - `-centavo-recuerdos`, with either: «Lo que recuerdo» starts with one corrected merchant.
enum DemoData {
    enum DemoError: Error { case brokenStore }

    /// `-centavo-broken-store`: pretend the store failed to open, to see the error screen.
    static var isBrokenStoreRequested: Bool {
        ProcessInfo.processInfo.arguments.contains("-centavo-broken-store")
    }

    /// Where the demo keeps its subscriptions: a drawer of its own, so opening it never touches the
    /// ones someone wrote down (2026-12-24).
    // `UserDefaults` is safe from any thread; its type just doesn't say so.
    nonisolated(unsafe) static let settings = UserDefaults(suiteName: "centavo.ejemplos") ?? .standard

    /// Only in the simulator: on a real iPhone there are real expenses and settings.
    static var isRequested: Bool {
        #if !targetEnvironment(simulator)
        return false
        #else
        return isAsked(ProcessInfo.processInfo.arguments)
        #endif
    }

    private static func isAsked(_ arguments: [String]) -> Bool {
        return arguments.contains("-centavo-demo") || arguments.contains("-centavo-empty")
            || arguments.contains("-centavo-demo-large")
    }

    /// What correcting one Wallet payment in the expense sheet leaves behind, written the way
    /// the app writes it (a JSON launch argument is read as a property list, not as text).
    private static func seedRemembered() {
        var renames = MerchantRenames(), rules = CategoryRules()
        MerchantRules.learn(sent: "CLIP*MX TAQ GUERO 02 CDMX", name: "Taquería El Güero", category: "Comida",
                            choseCategory: true, renames: &renames, categories: &rules)
        UserDefaults.standard.set(renames.stored, forKey: UserCatalog.merchantRenamesKey)
        UserDefaults.standard.set(rules.stored, forKey: UserCatalog.categoryRulesKey)
    }

    static func makeContainer(arguments: [String] = ProcessInfo.processInfo.arguments) throws -> ModelContainer {
        // A demo starts as clean as its in-memory store: a budget saved by an earlier run
        // would leak into this one. `-monthlyBudget 8000` still applies (launch arguments
        // win over what is saved).
        UserDefaults.standard.removeObject(forKey: BudgetStore.key)
        // Its changes too: a reused simulator carried the last run's history into the next one.
        UserDefaults.standard.removeObject(forKey: BudgetHistory.key)
        UserDefaults.standard.removeObject(forKey: CurrencyPreference.key)
        UserDefaults.standard.removeObject(forKey: "onboarded")
        UserDefaults.standard.removeObject(forKey: WalletWatch.lastArrivalKey)
        // A new expense left half typed by an earlier run would open its sheet at launch.
        ExpenseDraftStore.clear()
        for key in [UserCatalog.categoriesKey, UserCatalog.sourcesKey, UserCatalog.defaultSourceKey,
                    UserCatalog.hiddenCategoriesKey, UserCatalog.categoryRulesKey,
                    UserCatalog.deletedCategoriesKey, UserCatalog.merchantRenamesKey,
                    UserCatalog.categoryColorsKey, UserCatalog.sourceColorsKey, UserCatalog.cardRenamesKey,
                    // A charge the last run turned to «Solo» showed next to the new one that waits.
                    FixedPlan.key, FixedPlan.removedKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        for key in [Subscription.key, Subscription.dismissedKey, SubscriptionBook.unreadableKey, ReminderChoice.key] { settings.removeObject(forKey: key) }
        // After the cleaning above, so it never carries over to a run without the argument.
        if arguments.contains("-centavo-recuerdos") { seedRemembered() }
        let container = try ModelContainer(
            for: Expense.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        if arguments.contains("-centavo-demo-large") {
            try seedLarge(ModelContext(container))
            return container
        }
        guard arguments.contains("-centavo-demo") else { return container }

        let context = ModelContext(container)
        let calendar = Calendar.current
        let now = AppClock.now
        let today = calendar.component(.day, from: now)

        func at(day: Int, hour: Int = 13, monthsAgo: Int = 0) -> Date? {
            guard let month = calendar.date(byAdding: .month, value: -monthsAgo, to: now),
                  var parts = Optional(calendar.dateComponents([.year, .month], from: month))
            else { return nil }
            parts.day = day
            parts.hour = hour
            return calendar.date(from: parts)
        }

        if arguments.contains("-centavo-portada") {
            seedCover(context, at: at)
            try context.save()
            return container
        }

        // (day, amount, marker, merchant, card, category)
        let thisMonth: [(Int, Decimal, String, String, String?, String?)] = [
            (1, 215, "$", "Súper", "Banco azul", "Despensa"),
            (2, 89, "$", "Abarrotes", "Banco azul", "Despensa"),
            (4, 1234.5, "$", "Zapatería", "Banco azul", "Ropa"),
            (5, 62, "$", "Cafetería", "Banco morado", "Café"),
            (7, 540, "$", "Luz", nil, "Servicios"),
            (8, 98, "$", "Abarrotes", "Banco azul", "Despensa"),
            (9, -230, "$", "Zapatería", "Banco azul", "Ropa"),
            (11, 24.99, "USD", "Videojuegos", "Banco azul", nil),
            (12, 310, "$", "Cine", "Banco morado", "Salidas"),
        ]
        for (day, amount, marker, merchant, card, category) in thisMonth where day <= today {
            guard let date = at(day: day) else { continue }
            context.insert(Expense(amount: amount, currencyMarker: marker, merchant: merchant,
                                   card: card, date: min(date, now), category: category))
        }
        // Today's own payment, so the list always opens on something recent.
        // Captured by the Wallet automation (it keeps the raw text), so the setup guide can
        // show that capture works.
        context.insert(Expense(amount: 47.5, currencyMarker: "$", merchant: "Abarrotes",
                               card: "Banco azul", date: now.addingTimeInterval(-3_600), category: "Despensa",
                               rawAmount: "$47.50"))
        // A work trip that gets paid back: in the list, in no total («No cuenta»). Earlier
        // than the Abarrotes, so the list still opens on it; never yesterday.
        let trip = Expense(amount: 230, currencyMarker: "$", merchant: "Taxi", card: "Banco morado",
                           date: max(calendar.startOfDay(for: now), now.addingTimeInterval(-7_200)),
                           category: "Transporte")
        trip.markUncounted(.reimbursed)
        context.insert(trip)

        let lastMonth: [(Int, Decimal, String, String, String?, String?)] = [
            (3, 880, "$", "Súper", "Banco azul", "Despensa"),
            (10, 2400, "$", "Renta", nil, "Casa"),
            (17, 150, "$", "Taxi", "Banco morado", "Transporte"),
            (24, 399, "$", "Streaming", "Banco azul", "Suscripciones"),
        ]
        for (day, amount, marker, merchant, card, category) in lastMonth {
            guard let date = at(day: day, monthsAgo: 1) else { continue }
            context.insert(Expense(amount: amount, currencyMarker: marker, merchant: merchant,
                                   card: card, date: date, category: category))
        }
        // `-centavo-renta-sola`: the only charge there is, one Al día writes down by itself.
        if arguments.contains("-centavo-renta-sola"), let first = at(day: 10, monthsAgo: 1) {
            let rent = Expense(amount: 2400, currencyMarker: "$", merchant: "Renta del depa", date: first, category: "Casa")
            (rent.repeatsMonthly, rent.repeatDay, rent.fixedID, rent.repeatsThrough) = (true, 10, "renta-sola", now)
            context.insert(rent)
        }
        // `-centavo-sin-lugar`: «Cine» was left without its map, and its sheet says why (LU1).
        if arguments.contains("-centavo-sin-lugar"), let paid = at(day: 12) {
            MainActor.assumeIsolated {
                UserDefaults.standard.removeObject(forKey: PlaceNote.key)
                PlaceNote(expense: min(paid, now), reason: .denied, way: .wallet).keep()
            }
        }
        if arguments.contains("-centavo-cobros") { seedCharges(context, extreme: arguments.contains("-centavo-cobros-extremos"), yearly: arguments.contains("-centavo-cobros-anual")) { at(day: $0, hour: $1, monthsAgo: $2) } }
        try context.save()
        return container
    }

    /// `-centavo-portada`: every day of the month and of the one before, and five charges. No real brands.
    private static func seedCover(_ context: ModelContext, at: (_ day: Int, _ hour: Int, _ monthsAgo: Int) -> Date?) {
        let isEnglish = Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
        // Wallet already connected: without it, its notice covers part of the picture.
        UserDefaults.standard.set(AppClock.now.timeIntervalSinceReferenceDate, forKey: WalletWatch.lastArrivalKey)
        // (Spanish, English, category, pesos, dollars)
        let shops: [(String, String, String, Decimal, Decimal)] = [
            ("Cafetería La Esquina", "Corner Coffee", "Café", 78, 6.50),
            ("Mercado del Barrio", "Neighborhood Market", "Despensa", 642, 84.20),
            ("Taquería El Fogón", "Taco House", "Comida", 236, 31.40),
            ("Taxi", "City Taxi", "Transporte", 128, 18.75),
            ("Panadería Trigo", "Wheat Bakery", "Despensa", 96, 12.30),
            ("Cine del Parque", "Park Cinema", "Salidas", 284, 38),
            ("Farmacia Central", "Central Pharmacy", "Salud", 317, 42.90),
            ("Fonda Lupita", "Daily Diner", "Comida", 235, 24.60),
            ("Librería Sur", "South Books", "Salidas", 429, 57.80)
        ]
        let cards = isEnglish ? ["Debit", "Credit"] : ["Débito", "Crédito"]
        for ago in 0...1 {
            for day in 1...31 {
                // One or two a day, never the same two together.
                for turn in 0..<(day % 3 == 0 ? 1 : 2) {
                    // Today is an ordinary one: over its share, it looked like «Hoy puedes gastar» was wrong.
                    let isToday = ago == 0 && day == Calendar.current.component(.day, from: AppClock.now)
                    let shop = shops[isToday ? turn * 4 : (day * 2 + turn * 5 + ago) % shops.count]
                    guard let date = at(day, 9 + turn * 5, ago), date < AppClock.now,
                          Calendar.current.component(.day, from: date) == day else { continue }
                    context.insert(Expense(amount: isEnglish ? shop.4 : shop.3, currencyMarker: "$", merchant: isEnglish ? shop.1 : shop.0,
                                           card: cards[(day + turn) % 2], date: date, category: shop.2))
                }
            }
        }
        // (Spanish, English, icon, color, day, pesos, dollars)
        let charges: [(String, String, String, Int, Int, Decimal, Decimal)] = [
            ("Música", "Music", "music.note", 1, 3, 129, 11.99),
            ("Gimnasio", "Gym", "dumbbell", 7, 8, 650, 45),
            ("Internet", "Internet", "wifi", 5, 15, 499, 60),
            ("Películas", "Movies", "play.rectangle", 6, 27, 249, 15.99),
            ("Nube", "Cloud storage", "cloud", 2, 29, 49, 2.99)
        ]
        let list = charges.compactMap { spanish, english, icon, color, day, pesos, dollars -> Subscription? in
            guard let first = at(day, 12, 2) else { return nil }
            let name = isEnglish ? english : spanish, amount = isEnglish ? dollars : pesos
            for ago in 0...2 {
                guard let date = at(day, 8, ago), date < AppClock.now else { continue }
                context.insert(Expense(amount: amount, currencyMarker: "$", merchant: name, card: cards[0], date: date, category: "Suscripciones"))
            }
            return Subscription(name: name, icon: icon, color: color,
                                terms: .init(from: first, amount: amount, currency: isEnglish ? "USD" : "MXN", first: first, day: day))
        }
        settings.set(Subscription.encode(list), forKey: Subscription.key)
    }

    /// `-centavo-cobros`, with `-centavo-demo`: subscriptions of every kind (paid, to come, two the
    /// same day, dollars, estimated, one to check) and a payment that repeats without being one.
    private static func seedCharges(_ context: ModelContext, extreme: Bool, yearly: Bool, at: (_ day: Int, _ hour: Int, _ monthsAgo: Int) -> Date?) {
        // (name, icon, color, day, amount, currency, every N months, estimated)
        var all: [(String, String, Int, Int, Decimal, String, Int, Bool)] = [
            ("Gimnasio Roble", "dumbbell", 7, 1, 650, "MXN", 1, false),
            ("Ondas", "music.note", 1, 3, 129, "MXN", 1, false),
            ("Cine Norte", "play.rectangle", 6, 12, 249, "MXN", 1, false),
            ("Nube Clara", "cloud", 2, 12, 2.99, "USD", 1, false),
            ("Internet", "wifi", 5, 15, 499, "MXN", 1, false),
            ("Trazo Pro", "pencil.and.outline", 4, 26, 16, "USD", 1, false),
            ("Lecturas", "book", 3, 28, 119, "MXN", 1, false),
            ("Luz", "bolt", 0, 28, 640, "MXN", 2, true),
        ]
        // `-centavo-cobros-anual`: one from before the notices, that «Cobros» suggests.
        if extreme || yearly { all.append(("Dominio web", "globe", 5, 20, 389, "MXN", 12, false)) }
        // `-centavo-cobros-extremos`: a long name with a long amount, and four charges the same day.
        if extreme {
            all += [("Colegiatura Instituto del Valle", "graduationcap", 2, 28, 128_450.90, "MXN", 1, false),
                    ("Servidor en la nube", "cloud", 4, 28, 1_249.99, "USD", 1, true)]
            // One the app writes down alone, and that Wallet brought too this month.
            if let first = at(10, 9, 1), let copied = at(10, 9, 0), let paid = at(11, 13, 0) {
                let original = Expense(amount: 420, currencyMarker: "$", merchant: "Bodega", date: first, category: "Servicios")
                original.repeatsMonthly = true
                original.fixedID = UUID().uuidString
                original.repeatsThrough = copied
                let copy = Expense(amount: 420, currencyMarker: "$", merchant: "Bodega", date: copied, category: "Servicios")
                copy.isRepeat = true
                copy.fixedOf = original.fixedID
                for one in [original, copy] { context.insert(one) }
                context.insert(Expense(amount: 420, currencyMarker: "$", merchant: "BODEGA CENTRO", card: "Banco azul",
                                       date: paid, category: "Servicios", rawAmount: "$420.00"))
            }
        }
        let list = all.compactMap { name, icon, color, day, amount, currency, every, estimated -> Subscription? in
            guard let first = at(day, 12, 2) else { return nil }
            for ago in 0...2 where (2 - ago) % every == 0 {
                guard let date = at(day, 9, ago), date < AppClock.now, !(name == "Internet" && ago == 0) else { continue }
                context.insert(Expense(amount: amount, currencyMarker: currency == "MXN" ? "$" : currency, merchant: name,
                                       card: "Banco azul", date: date, category: "Suscripciones"))
            }
            // The same id every time: a notice sent from outside can say which one it opens.
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%06d%06d", every, day * 100 + color)) ?? UUID()
            return Subscription(id: id, name: name, icon: icon, color: color,
                                terms: .init(from: first, amount: amount, currency: currency, estimated: estimated,
                                             rule: .months(every), first: first, day: day))
        }
        // The internet came two days late and under another name.
        if let late = at(17, 10, 0) {
            context.insert(Expense(amount: 499, currencyMarker: "$", merchant: "Red del Valle", card: "Banco morado",
                                   date: late, category: "Servicios"))
        }
        for ago in 0...2 {
            guard let date = at(8, 11, ago) else { continue }
            context.insert(Expense(amount: 79, currencyMarker: "$", merchant: "Voces", card: "Banco azul", date: date,
                                   category: "Suscripciones"))
        }
        settings.set(Subscription.encode(list), forKey: Subscription.key)
    }

    /// Five thousand payments over about two years: what a few years of real use look like.
    private static func seedLarge(_ context: ModelContext) throws {
        let merchants = ["Abarrotes", "Súper", "Zapatería", "Taxi", "Cafetería", "Luz", "Streaming",
                         "Cine", "Farmacia del Ahorro", "Mercado", "Comida corrida", "Música"]
        let categories: [String?] = ["Despensa", "Ropa", "Transporte", "Café", "Servicios", nil]
        let now = AppClock.now
        for i in 0..<5_000 {
            let daysAgo = (i * 7919) % 730            // spread over ~2 years, deterministic
            let date = now.addingTimeInterval(-Double(daysAgo) * 86_400 - Double(i % 86_400) / 4)
            let amount = Decimal(((i * 104_729) % 90_000) + 500) / 100
            context.insert(Expense(
                amount: i % 37 == 0 ? -amount : amount,
                currencyMarker: i % 53 == 0 ? "USD" : "$",
                merchant: merchants[i % merchants.count],
                card: i % 3 == 0 ? "Banco azul" : "Banco morado",
                date: min(date, now),
                category: categories[i % categories.count]
            ))
        }
        try context.save()
    }

    /// `-centavo-widget-estado normal|sin-presupuesto|te-pasaste|hoy-te-pasaste|dia-1`: the
    /// widgets show the numbers of the design proposals in that state (and `date`, if set,
    /// is the moment they pretend it is).
    static var widgetSample: (snapshot: WidgetSnapshot, date: Date?)? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-centavo-widget-estado"), index + 1 < arguments.count
        else { return nil }
        let slices: [WidgetSnapshot.Slice] = [.init(name: "Comida", amount: 2_450), .init(name: "Despensa", amount: 1_980),
                                              .init(name: "Transporte", amount: 1_320),
                                              .init(name: nil, amount: 2_390, isRest: true)]
        func month(_ budget: Decimal?, spent: Decimal, today: Decimal, reserved: Decimal = 1_200,
                   at date: Date) -> WidgetSnapshot {
            // The boleto's days: what went before today spread over a believable month, then today.
            let day = Calendar.current.component(.day, from: date)
            let shape: [Decimal] = [3, 1, 0, 2, 5, 1, 0, 4, 2, 1, 6, 2, 0, 3, 1, 2, 7, 1, 2, 3, 4]
            let before = spent - today
            let weight = shape.prefix(max(day - 1, 0)).reduce(0, +)
            let days = (1..<max(day, 1)).map { weight > 0 ? before * shape[($0 - 1) % shape.count] / weight : 0 } + [today]
            return WidgetSnapshot(budget: budget, isoCode: "MXN", label: "$", takenAt: date, spent: spent,
                                  spentToday: today, reserved: reserved, slices: spent > 0 ? slices : [],
                                  days: spent > 0 ? days : [])
        }
        // A fixed Thursday, October 22nd, so the numbers read the same any day: $348 a day
        // ((12,000 − 1,200 of fixed expenses) ÷ 31).
        var calendar = Calendar.current
        calendar.timeZone = .current
        let thursday = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 12))!
        switch arguments[index + 1] {
        case "sin-presupuesto": return (month(nil, spent: 8_140, today: 84, at: thursday), thursday)
        case "te-pasaste": return (month(12_000, spent: 12_430, today: 84, reserved: 0, at: thursday), thursday)
        // 900 today on top of the 316 the days before left over: «Hoy te pasaste $236».
        case "hoy-te-pasaste": return (month(12_000, spent: 7_900, today: 900, at: thursday), thursday)
        case "dia-1":
            let first = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 10))!
            return (month(12_000, spent: 0, today: 0, at: first), first)
        // «Hoy puedes gastar $464», «Vas $200 abajo».
        default: return (month(12_000, spent: 7_200, today: 84, at: thursday), thursday)
        }
    }
}
#endif
