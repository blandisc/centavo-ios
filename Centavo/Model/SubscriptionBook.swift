import CentavoCore
import Foundation
import SwiftData

/// The subscriptions, kept in the synced settings and never in the expenses' store (SU2,
/// 2026-12-24): a version of the app that doesn't know them opens the same expenses, untouched.
enum SubscriptionBook {
    /// Where they are saved: the settings, or the demo's own drawer while it is open.
    // `UserDefaults` is safe from any thread; its type just doesn't say so.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        #if DEBUG
        if DemoData.isRequested { return DemoData.settings }
        #endif
        return .standard
    }()

    static var stored: String { PairedSave.read(Subscription.key, from: defaults) }
    static var saved: [Subscription] { Subscription.decode(stored) }

    /// What was saved and didn't read as a list, kept before writing over it.
    static let unreadableKey = Subscription.key + ".ilegible"

    static func save(_ list: [Subscription]) {
        if !LenientList.isList(stored) { defaults.set(stored, forKey: unreadableKey) }
        write(Subscription.encode(list, keepingUnreadFrom: stored), to: Subscription.key)
    }

    static func add(_ subscription: Subscription) {
        put(subscription, .payment)
    }

    /// One and the way the person chose for it, in place of what there was under its id: a charge keeps its id
    /// whichever way it goes (`Subscription.way`), with what was said of each of its days.
    static func put(_ one: Subscription, _ way: Subscription.Way, now: Date = AppClock.now) {
        let all = Subscription.everyone(stored), old = all.first { $0.id == one.id }
        var new = one
        if let old {
            new.marks = old.marks.merging(one.marks) { _, its in its }
            (new.way, new.chosen, new.deleted, new.settled, new.changed) = (old.way, old.chosen, old.deleted, old.settled, old.changed)
        }
        new.choose(way, now: now)
        new.stamp(since: old, now: now)
        // It waits from now on, whatever day the other iPhone stopped it before.
        if way == .payment { new.settled = max(new.settled ?? .distantPast, new.chosen ?? now) }
        save(all.filter { $0.id != one.id } + [new])
        // A version that knows of no way goes by «it stopped»: said of before, it turned this one off every day.
        if way == .alone { RecurringExpenses.withdrawStop(one.id.uuidString) }
    }

    /// The same of one that may have nothing here yet: written down by the app since always, its expense says what it is.
    static func choose(_ way: Subscription.Way, for id: String?, like expense: Expense, now: Date = AppClock.now) {
        guard let id = id.flatMap(UUID.init(uuidString:)) else { return }
        if var one = Subscription.everyone(stored).first(where: { $0.id == id }) {
            // Written down by itself, it goes by its expense: its price there is the last one.
            if way == .alone { (one.terms, one.name, one.counts) = ([terms(of: expense)], expense.shownName, expense.isUncounted ? false : nil) }
            return put(one, way, now: now)
        }
        var one = Subscription(id: id, name: expense.shownName, merchants: [expense.merchant], icon: "", color: 0, terms: terms(of: expense))
        one.counts = expense.isUncounted ? false : nil
        put(one, way, now: now)
    }

    /// The same of one still to start.
    static func choose(_ way: Subscription.Way, for plan: FixedPlan, now: Date = AppClock.now) {
        let terms = terms(of: plan)
        var one = Subscription.everyone(stored).first { $0.id == plan.id }
        if way == .alone {
            one?.terms = [terms]
            one?.name = plan.merchant
        }
        var new = one ?? Subscription(id: plan.id, name: plan.merchant, icon: "", color: 0, terms: terms)
        new.counts = plan.counts
        put(new, way, now: now)
    }

    /// One the app writes down, corrected: its price, days and name as they are now, for the day its expense goes
    /// missing. It chooses nothing: correcting it here took back what was chosen for it on the other iPhone (2026-12-26).
    static func describe(_ id: String?, like expense: Expense, now: Date = AppClock.now) {
        describe(id.flatMap(UUID.init(uuidString:)), name: expense.shownName, terms: terms(of: expense),
                 counts: expense.isUncounted ? false : nil, now: now)
    }

    static func describe(_ plan: FixedPlan, now: Date = AppClock.now) {
        describe(plan.id, name: plan.merchant, terms: terms(of: plan), counts: plan.counts, now: now)
    }

    private static func describe(_ id: UUID?, name: String, terms: Subscription.Terms, counts: Bool?, now: Date) {
        let all = Subscription.everyone(stored)
        guard let old = all.first(where: { $0.id == id }), old.way == .alone else { return }
        var new = old
        (new.name, new.terms, new.counts) = (name, [terms], counts)
        guard new != old else { return }
        new.stamp(since: old, now: now)
        save(all.filter { $0.id != old.id } + [new])
    }

    private static func terms(of plan: FixedPlan) -> Subscription.Terms {
        Subscription.Terms(from: Calendar.current.startOfDay(for: plan.firstDate), amount: plan.value, currency: plan.currency,
                           rule: plan.repeatRule, first: plan.firstDate, day: plan.day)
    }

    private static func terms(of one: Expense) -> Subscription.Terms {
        let rule = one.rule, primary = CurrencyPreference.current
        return Subscription.Terms(from: Calendar.current.startOfDay(for: one.date), amount: one.amount,
                                  currency: CurrencyResolver.isoCode(for: one.currencyMarker, primary: primary) ?? primary,
                                  rule: rule, first: one.date,
                                  day: rule.kind == .months ? one.repeatDay ?? Calendar.current.component(.day, from: one.date) : nil)
    }

    /// Back after «Deshacer», the same one.
    static func restore(_ subscription: Subscription) { put(subscription, .payment) }

    static func remove(_ id: UUID) {
        guard let one = saved.first(where: { $0.id == id }) else { return }
        put(one, .none)
    }

    /// The way last chosen of each charge, by its id.
    static var ways: [String: Subscription.Way] {
        Subscription.everyone(stored).reduce(into: [:]) { all, one in if let way = one.way { all[one.id.uuidString] = way } }
    }

    static func change(_ id: UUID, _ edit: (inout Subscription) -> Void) {
        save(saved.map { one in
            guard one.id == id else { return one }
            var changed = one
            edit(&changed)
            changed.stamp(since: one, now: AppClock.now)
            return changed
        })
    }

    /// This phone's list and iCloud's as one: what each still has to write, `nil` when it already
    /// says the same, so two phones never answer each other forever.
    static func join(mine: String, remote: String) -> (local: String?, cloud: String?) {
        // From a version that keeps them some other way: this phone's stays as it is.
        guard LenientList.isList(remote) else { return (nil, nil) }
        guard LenientList.isList(mine) else { return (remote, nil) }
        let both = SubscriptionMerge.merge(mine, remote)
        return (both == SubscriptionMerge.canonical(mine) ? nil : both, both == SubscriptionMerge.canonical(remote) ? nil : both)
    }

    // MARK: The repeated payments that are not one

    static func dismissed(_ stored: String) -> Set<String> {
        Set(LenientList.decode(String.self, from: stored).items)
    }

    static func dismiss(_ id: String) {
        let old = defaults.string(forKey: Subscription.dismissedKey) ?? ""
        let ids = dismissed(old).union([id])
        write(LenientList.encode(ids.sorted(), keepingUnreadFrom: old), to: Subscription.dismissedKey)
    }

    private static func write(_ text: String, to key: String) {
        PairedSave.write(text, to: key, in: defaults)
    }

    // MARK: Its payments

    /// The expenses as payments. The ones the app wrote down come marked: they pay a subscription's
    /// charge only when it was said so. Left out altogether, one that was both stayed unpaid and was
    /// set apart a second time (2026-12-24).
    static func payments(_ rows: [Expense], primary: String) -> [SubscriptionPayment] {
        // Its expense may get here before what was chosen for it.
        let repeating = (try? rows.first?.modelContext?.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true }))) ?? []
        let known = Set(ways.keys).union(repeating.compactMap(\.fixedID))
        return rows.enumerated().map { payment($1, index: $0, primary: primary, known: known) }
    }

    static func payment(_ row: Expense, index: Int = 0, primary: String, known: Set<String> = []) -> SubscriptionPayment {
        let series = row.fixedOf ?? row.fixedID
        return SubscriptionPayment(index: index, date: row.date, amount: row.amount,
                            currency: CurrencyResolver.isoCode(for: row.currencyMarker, primary: primary) ?? primary,
                            merchant: row.merchant, isSubscription: UserCatalog.same(row.category ?? "", category),
                            isFixed: row.isFixed, series: series, isKept: series.map(known.contains) == true)
    }

    /// The app's own category, as stored.
    static let category = "Suscripciones"

    /// For the budget: which of `rows` paid a subscription this `month`, and what is still to come
    /// in `primary`. Both are treated like the fixed expenses, which they are in all but name.
    ///
    /// With `context` it also looks a month to each side, as the calendar does: a charge of the 1st
    /// paid on the 31st was set apart again, and one of the 25th paid on the 1st hid the next one.
    static func budgetPart(_ subscriptions: [Subscription], rows: [Expense], primary: String, month: Date,
                           now: Date, in context: ModelContext?) -> (paid: Set<PersistentIdentifier>, reserved: Decimal) {
        guard !subscriptions.isEmpty else { return ([], 0) }
        let bounds = MonthNavigator.bounds(of: month)
        var window = DateInterval(start: bounds.start, end: bounds.end)
        var near = rows
        let calendar = Calendar.current
        if let context, let start = calendar.date(byAdding: .month, value: -1, to: bounds.start),
           let end = calendar.date(byAdding: .month, value: 1, to: bounds.end) {
            let around = FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= start && $0.date < end },
                                                  sortBy: [SortDescriptor(\.date)])
            if let found = try? context.fetch(around) {
                near = found
                window = DateInterval(start: start, end: end)
            }
        }
        func isInMonth(_ date: Date) -> Bool { date >= bounds.start && date < bounds.end }
        let charges = SubscriptionCharges.resolve(subscriptions, payments: payments(near, primary: primary),
                                                  covering: window, in: window, now: now)
        let paid = Set(charges.compactMap(\.payment).filter { isInMonth($0.date) }.map { near[$0.index].persistentModelID })
        let isCurrent = MonthNavigator.isSameMonth(month, as: now)
        return (paid, isCurrent ? SubscriptionCharges.pending(charges.filter { isInMonth($0.due) }, in: primary) : 0)
    }
}

/// One charge as the calendar and its lists draw it: a subscription's or a fixed expense's.
struct ChargeItem: Identifiable, Hashable {
    enum Source: Hashable {
        case subscription(UUID, due: Date)
        /// Written down by the app: the expense it is, or the one it repeats.
        case expense(PersistentIdentifier)
        /// One still to start.
        case plan(UUID)
    }
    enum Status: Hashable { case paid, next, ask }

    let id: String
    let source: Source
    let name: String
    let icon: String
    /// A place in the palette; `nil`, no category.
    let color: Int?
    let date: Date
    let amount: Decimal
    let currency: String
    let isEstimated: Bool
    let status: Status
    /// Its money is still to leave (`SubscriptionCharge.isPending`).
    let isPending: Bool
    let ruleText: String

    var day: Int { Calendar.current.component(.day, from: date) }
}

/// A charge the app wrote down and that also came from Wallet, with the two expenses it is about.
struct DoubledItem: Identifiable, Hashable {
    let found: DoubledCharge
    let name: String
    let copy: PersistentIdentifier
    let payment: PersistentIdentifier
    var id: String { found.id }
}

/// The charges of the month on screen.
struct MonthCharges: Equatable {
    var items: [ChargeItem] = []
    /// What looks like a subscription among the expenses, the dearest first.
    var repeated: [RepeatedPayment] = []
    /// What the app wrote down and also came from Wallet, to ask whether it is the same.
    var doubled: [DoubledItem] = []
    /// There is some subscription, running or not.
    var hasSubscriptions = false

    static let none = MonthCharges()

    var byDay: [Int: [ChargeItem]] { Dictionary(grouping: items, by: \.day) }
    var next: [ChargeItem] { items.filter { $0.status == .next } }
    var asks: [ChargeItem] { items.filter { $0.status == .ask } }
    var paid: [ChargeItem] { items.filter { $0.status == .paid } }

    static func totals(_ items: [ChargeItem], main: String) -> [ChargeTotal] {
        ChargeTotal.of(items.map { ($0.currency, $0.amount, $0.isEstimated) }, main: main)
    }

    /// `rows`: the expenses from a month before the one on screen (six, on this month) to a month
    /// after it.
    static func make(viewed: Date, now: Date, subscriptions: [Subscription], dismissed: Set<String>,
                     rows: [Expense], covering: DateInterval, originals: [Expense], plans: [FixedPlan],
                     primary: String, catalog: CategoryCatalog) -> MonthCharges {
        let bounds = MonthNavigator.bounds(of: viewed)
        let window = DateInterval(start: bounds.start, end: bounds.end)
        let payments = SubscriptionBook.payments(rows, primary: primary)
        // A month either side: a payment that already paid the neighbour's charge isn't this one's.
        let calendar = Calendar.current
        let wide = DateInterval(start: calendar.date(byAdding: .month, value: -1, to: window.start) ?? window.start,
                                end: calendar.date(byAdding: .month, value: 1, to: window.end) ?? window.end)
        let byID = Dictionary(subscriptions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let charges = SubscriptionCharges.resolve(subscriptions, payments: payments, covering: covering, in: wide, now: now)
        let joined = Set(charges.compactMap { $0.payment?.index })
        var items = charges
            .filter { $0.date >= window.start && $0.date < window.end }
            .compactMap { charge -> ChargeItem? in byID[charge.subscription].map { item(charge, of: $0) } }
        // One charge, one row: what the app wrote down and pays a subscription is already there.
        let written = rows.indices.filter { !joined.contains($0) }.map { rows[$0] }
        items += fixed(written, window: window, now: now, originals: originals, plans: plans, primary: primary, catalog: catalog)
        items.sort { ($0.date, $1.amount, $0.id) < ($1.date, $0.amount, $1.id) }
        guard MonthNavigator.isSameMonth(viewed, as: now) else {
            return MonthCharges(items: items, hasSubscriptions: !subscriptions.isEmpty)
        }
        // One the app already writes down is not offered again as something that repeats.
        let known = (originals.map(\.shownName) + originals.map(\.merchant) + plans.map(\.merchant)).map(UserCatalog.fold)
        let repeated = RepeatedPayment.find(in: payments, subscriptions: subscriptions, dismissed: dismissed, now: now)
            .filter { !known.contains(UserCatalog.fold($0.name)) }
        func row(_ index: Int) -> DoubledCharge.Row {
            .init(index: index, date: rows[index].date, amount: rows[index].amount, currency: payments[index].currency,
                  merchant: rows[index].merchant)
        }
        let recent = calendar.date(byAdding: .day, value: -31, to: now) ?? now
        let around = rows.indices.filter { rows[$0].date >= recent }
        // Also the first one, and the ones of a charge that already waits: each may be paid twice.
        let copies = around.compactMap { index -> (row: DoubledCharge.Row, of: String)? in
            guard rows[index].isFixed, !rows[index].cameFromWallet, let of = rows[index].fixedOf ?? rows[index].fixedID else { return nil }
            return (row(index), of)
        }
        let wallet = around.filter { !joined.contains($0) && !rows[$0].isFixed && rows[$0].cameFromWallet }.map(row)
        let doubled = copies.isEmpty ? [] : DoubledCharge.find(copies: copies, payments: wallet, dismissed: dismissed).map {
            DoubledItem(found: $0, name: rows[$0.copy.index].shownName, copy: rows[$0.copy.index].persistentModelID,
                        payment: rows[$0.payment.index].persistentModelID)
        }
        return MonthCharges(items: items, repeated: repeated, doubled: doubled, hasSubscriptions: !subscriptions.isEmpty)
    }

    static func item(_ charge: SubscriptionCharge, of subscription: Subscription) -> ChargeItem {
        let terms = subscription.current
        let status: ChargeItem.Status = charge.isPaid ? .paid : charge.isAsk ? .ask : .next
        return ChargeItem(id: subscription.id.uuidString + Subscription.dueKey(charge.due),
                          source: .subscription(subscription.id, due: charge.due), name: subscription.name,
                          icon: subscription.icon, color: subscription.color, date: charge.date, amount: charge.amount,
                          currency: charge.currency, isEstimated: charge.isEstimated, status: status,
                          isPending: charge.isPending, ruleText: SubscriptionWords.rule(terms.repeatRule))
    }

    /// The fixed expenses of the month: the ones written down, and the ones to come.
    private static func fixed(_ rows: [Expense], window: DateInterval, now: Date, originals: [Expense],
                              plans: [FixedPlan], primary: String, catalog: CategoryCatalog) -> [ChargeItem] {
        let looks = Subscription.looks(SubscriptionBook.stored)
        func make(_ id: String, _ source: ChargeItem.Source, _ name: String, of: String?, _ category: String?, _ date: Date, _ amount: Decimal, _ marker: String?,
                  _ rule: String, paid: Bool) -> ChargeItem {
            let category = category ?? ""
            // In another category since, that one says more than what it wore while it waited.
            let look = category == SubscriptionBook.category ? of.flatMap { looks[$0] } : nil
            return ChargeItem(id: id, source: source, name: name,
                              icon: look?.icon ?? (category.isEmpty ? SubscriptionWords.icon(for: name) : catalog.icon(for: category)),
                              color: look?.color ?? (category.isEmpty ? nil : catalog.colors.index(category, kind: .category)), date: date,
                              amount: amount, currency: CurrencyResolver.isoCode(for: marker, primary: primary) ?? primary,
                              isEstimated: false, status: paid ? .paid : .next, isPending: !paid, ruleText: rule)
        }
        var items = rows.filter { $0.isFixed && $0.amount > 0 && $0.date >= window.start && $0.date < window.end }.map { row in
            make("fijo-\(row.persistentModelID)", .expense(row.persistentModelID), row.shownName, of: row.fixedOf ?? row.fixedID, row.category, row.date, row.amount, row.currencyMarker,
                 String(localized: "Se anota solo"), paid: true)
        }
        guard window.end > now else { return items }
        let through = window.end.addingTimeInterval(-1)
        for original in originals where original.repeatsMonthly == true {
            let dates = RecurringSchedule.dates(rule: original.rule, anchor: original.date, day: original.repeatDay,
                                                after: original.repeatsThrough ?? original.date, through: through)
            for date in dates where date >= window.start && date > now {
                items.append(make("fijo-\(original.persistentModelID)-\(Subscription.dueKey(date))",
                                  .expense(original.persistentModelID), original.shownName, of: original.fixedID, original.category, date, original.amount, original.currencyMarker,
                                  SubscriptionWords.rule(original.rule), paid: false))
            }
        }
        for plan in plans {
            let dates = [plan.firstDate] + RecurringSchedule.dates(rule: plan.repeatRule, anchor: plan.firstDate, day: plan.day,
                                                                   after: plan.firstDate, through: through)
            for date in dates where date >= window.start && date <= through && date > now {
                items.append(make("fijo-\(plan.id)-\(Subscription.dueKey(date))", .plan(plan.id),
                                  MerchantName.readable(plan.merchant) ?? plan.merchant, of: plan.id.uuidString, plan.category, date, plan.value,
                                  plan.currency, SubscriptionWords.rule(plan.repeatRule), paid: false))
            }
        }
        return items
    }
}

/// How the subscriptions are said, the same everywhere.
enum SubscriptionWords {
    /// «Cada mes», «Cada 2 meses», «Cada año».
    static func rule(_ rule: RepeatRule) -> String {
        switch rule {
        case .weeks(1): String(localized: "Cada semana")
        case .weeks(let count): String(localized: "Cada \(count) semanas")
        case .semimonthly: String(localized: "Cada quincena")
        case .months(1): String(localized: "Cada mes")
        case .months(12): String(localized: "Cada año")
        case .months(let count): String(localized: "Cada \(count) meses")
        }
    }

    /// «15 dic», inside a sentence; «3 ene 2027» when it is another year's.
    static func shortDay(_ date: Date, now: Date = AppClock.now) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current).sayingYear(of: date, now: now))
            .replacingOccurrences(of: ".", with: "")
    }

    /// «20 oct 2027», always with it.
    static func yearDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale.current)).replacingOccurrences(of: ".", with: "")
    }

    /// Without it, under a title that already says the year.
    private static func bareDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current)) // ds-allow: the year is said beside it
            .replacingOccurrences(of: ".", with: "")
    }

    /// The two charges after the one that is shown: «26 feb y 26 mar». Two of the same other year say
    /// it once, at the end: «26 feb y 26 mar 2027».
    static func following(_ rule: RepeatRule, anchor: Date, day: Int?, after date: Date, now: Date = AppClock.now,
                          calendar: Calendar = .current) -> String {
        let next = RecurringSchedule.upcoming(2, rule: rule, anchor: anchor, day: day, now: date, calendar: calendar)
        let isYearly = ChargeReminders.isYearly(rule)
        let texts = next.enumerated().map { index, one in
            let isSaidLater = index + 1 < next.count && calendar.isDate(one, equalTo: next[index + 1], toGranularity: .year)
            let text = isYearly ? yearDay(one) : isSaidLater ? bareDay(one) : shortDay(one, now: now)
            return unbroken(text)
        }
        return texts.formatted(.list(type: .and).locale(Locale.current))
    }

    /// A date or an hour stays in one piece: «20 / oct 2029» was left in two lines.
    static func unbroken(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// «Hoy», «Mañana», «28 dic»: in a list, without the weekday, or next to a long amount the line
    /// broke in two in some rows and not in others.
    /// `underItsMonth`: the title of the list already says the month and its year.
    static func listDay(_ date: Date, now: Date = AppClock.now, underItsMonth: Bool = false) -> String {
        let isNear = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now),
                                                     to: Calendar.current.startOfDay(for: date)).day.map { (0...1).contains($0) }
        return isNear == true ? day(date, now: now) : underItsMonth ? bareDay(date) : shortDay(date, now: now)
    }

    /// «Hoy», «Mañana», «vie 28 dic».
    static func day(_ date: Date, now: Date = AppClock.now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Hoy") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "Mañana")
        }
        let text = weekday(date, now: now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The same inside a sentence: «hoy», «mañana», «sáb 2 ene», each language with its own capitals.
    static func dayInSentence(_ date: Date, now: Date = AppClock.now, calendar: Calendar = .current) -> String {
        let said = day(date, now: now, calendar: calendar), full = weekday(date, now: now)
        return said.lowercased() == full.lowercased() ? full : said.lowercased()
    }

    private static func weekday(_ date: Date, now: Date) -> String {
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale.current).sayingYear(of: date, now: now)
        let text = date.formatted(style).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: " de ", with: " ")
        // With the year, Spanish puts a comma after the weekday: «dom, 3 ene 2027».
        return Locale.current.language.languageCode == .spanish ? text.replacingOccurrences(of: ",", with: "") : text
    }

    /// «$499», «$2,399.50», «≈$640», «USD 16.00»: cents only when there are any, as a price is said.
    static func price(_ amount: Decimal, currency: String, main: String, isEstimated: Bool = false) -> String {
        var whole = Decimal()
        var value = amount
        NSDecimalRound(&whole, &value, 0, .plain)
        let style = currencyStyle(currency, main: main)
        let text = whole == amount && currency == main ? amount.formatted(style.precision(.fractionLength(0)))
            : amount.formatted(style)
        return isEstimated ? "≈" + text : text
    }

    /// «$1,890 + USD 18.99»: each currency on its own (MO1).
    static func totals(_ totals: [ChargeTotal], main: String) -> String {
        totals.map { price($0.amount, currency: $0.currency, main: main, isEstimated: $0.isEstimated) }.joined(separator: " + ")
    }

    /// The symbol and the color a new one starts with, from what its name says; the person changes
    /// both. A color no other one has.
    static func look(for name: String, among others: [Subscription]) -> (icon: String, color: Int) {
        let icon = icon(for: name)
        let used = others.map(\.color)
        let free = Theme.categories.indices.min { left, right in
            let uses = (used.filter { $0 == left }.count, used.filter { $0 == right }.count)
            return uses.0 == uses.1 ? left < right : uses.0 < uses.1
        }
        return (icon, free ?? 0)
    }

    /// What its name says it is; an unknown one gets the plain tag, as an expense with no category does.
    static func icon(for name: String) -> String {
        let words = UserCatalog.fold(name)
        return hints.first { hint in hint.words.contains { words.contains($0) } }?.icon ?? "tag"
    }

    private static let hints: [(icon: String, words: [String])] = [
        ("music.note", ["music", "spotify", "deezer", "tidal"]),
        ("play.rectangle", ["netflix", "disney", "hbo", "streaming", "video", "cine", "youtube"]),
        ("cloud", ["cloud", "nube", "drive", "dropbox", "google one"]),
        ("wifi", ["internet", "wifi", "telmex", "izzi", "totalplay", "megacable"]),
        ("iphone", ["celular", "telcel", "at&t", "movistar", "telefono"]),
        ("bolt", ["luz", "cfe", "electric"]),
        ("drop", ["agua"]),
        ("dumbbell", ["gym", "gimnasio", "fitness", "smart fit"]),
        ("gamecontroller", ["xbox", "playstation", "nintendo", "game", "juego"]),
        ("book", ["kindle", "book", "libro", "audible", "lectura"]),
        ("newspaper", ["news", "times", "periodico", "diario", "revista"]),
        ("globe", ["dominio", "domain", "hosting", "web"]),
        ("mic", ["podcast", "voz", "voces"]),
        ("pencil.and.outline", ["adobe", "figma", "canva", "diseno", "notion"]),
        ("house", ["renta", "mantenimiento"]),
        ("cross.case", ["seguro", "insurance"]),
    ]

    static let icons = ["tag", "play.rectangle", "music.note", "cloud", "wifi", "iphone", "newspaper", "globe", "mic",
                        "pencil.and.outline"]
        + UserCatalog.categoryIcons.filter { !["tag", "play.rectangle", "music.note", "wifi", "iphone"].contains($0) }
}
