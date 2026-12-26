import CentavoCore
import Foundation
import SwiftData

/// What the person chose for each charge (`Subscription.way`), carried out on the expenses (2026-12-25,
/// `docs/una-decision-por-cobro.md`). The expense that repeats and the plan are only a copy of the choice: iCloud
/// brings them by another road and settles them field by field, and left to themselves a charge ended with no way
/// of being noted, or with two.
enum ChargeWays {
    /// Since when this iPhone misses something the choice says there is. It belongs to this iPhone, and doesn't travel.
    static let key = "respaldo.cobrosPorLlegar"
    /// What is missing may be on its way.
    static let patience: TimeInterval = 86_400

    private static var missing: [String: Date] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
    }

    private static func note(_ all: [String: Date]) {
        guard all != missing else { return }
        guard !all.isEmpty, let data = try? JSONEncoder().encode(all) else { return UserDefaults.standard.removeObject(forKey: key) }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Makes the expenses and plans say what was chosen. It never deletes an expense, and twice is as once.
    /// Whether it changed any, for the caller to save.
    static func carryOut(in context: ModelContext, now: Date, calendar: Calendar = .current) throws -> Bool {
        let chosen = Subscription.everyone(SubscriptionBook.stored).filter { $0.way != nil }
        guard !chosen.isEmpty else { note([:]); return false }
        var originals = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true }))
        let ways = chosen.reduce(into: [String: Subscription.Way]()) { $0[$1.id.uuidString] = $1.way }
        var changed = false
        for one in originals where one.fixedID.flatMap({ ways[$0] }).map({ $0 != .alone }) == true {
            RecurringExpenses.stopRepeating(one)
            changed = true
        }
        originals.removeAll { $0.repeatsMonthly != true }
        let repeating = Set(originals.compactMap(\.fixedID))
        // A plan of one that already repeats, or that no longer does, is a second way.
        let plans = FixedPlan.saved
        let left = plans.filter { plan in
            let id = plan.id.uuidString
            return ways[id].map { $0 == .alone && !repeating.contains(id) } ?? true
        }
        let planned = Set(left.map(\.id.uuidString))
        var waits = missing.filter { $0.key.contains("|") }, new: [FixedPlan] = []
        for one in chosen where one.way == .alone {
            let id = one.id.uuidString
            guard !repeating.contains(id), !planned.contains(id) else { continue }
            let since = missing[id] ?? now
            guard now.timeIntervalSince(since) >= patience else { waits[id] = min(since, now); continue }
            if try takeUp(one, since: since, in: context, calendar: calendar) { changed = true; continue }
            // Turned into a charge on both iPhones, after correcting it on one: it goes on as the other's.
            if isAnother(one, originals: originals, plans: left) { continue }
            if let plan = plan(for: one, after: since, calendar: calendar) { new.append(plan) }
        }
        note(waits)
        if left.count != plans.count || !new.isEmpty { FixedPlan.save(left + new) }
        return changed
    }

    /// The last charge written down of one that no longer has any repeating is the one it goes on from: what came
    /// since it was missed is still to be noted, and nothing before that is noted again.
    private static func takeUp(_ one: Subscription, since: Date, in context: ModelContext, calendar: Calendar) throws -> Bool {
        let id: String? = one.id.uuidString
        let rows = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == id }))
        guard let last = rows.max(by: { ($0.date, $0.fixedID ?? "") < ($1.date, $1.fixedID ?? "") }) else { return false }
        for row in rows where row !== last && row.fixedID == id { row.fixedID = RecurringExpenses.asCharge(row, of: one.id.uuidString) }
        let rule = one.current.repeatRule
        let day = rule.kind == .months ? one.current.day ?? calendar.component(.day, from: last.date) : nil
        RecurringExpenses.noteTakenUp(last, as: one.id.uuidString)
        // As in `RepeatSwitch.writeAlone`: each iPhone's own, at the same second, is told apart by its hair.
        if !last.cameFromWallet, last.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) == 0 {
            last.date.addTimeInterval(Double.random(in: RecurringExpenses.tieBreakRange))
        }
        (last.isRepeat, last.fixedOf, last.fixedID) = (nil, nil, id)
        (last.repeatsMonthly, last.repeatRule, last.repeatDay) = (true, rule.stored, day)
        last.repeatsThrough = max(last.date, RecurringSchedule.lastCharge(rule: rule, anchor: last.date, day: day, through: since, calendar: calendar))
        return true
    }

    /// Turned on with one price here and another there, one expense left two choices, and it repeats by one of them:
    /// the other is no charge. Only when it began on that very expense, which its id tells: two of one shop and day
    /// with a price each are two charges, and one was never shown nor noted (2026-12-26, independent review).
    private static func isAnother(_ one: Subscription, originals: [Expense], plans: [FixedPlan]) -> Bool {
        let terms = one.current
        if originals.contains(where: { $0.amount != terms.value && stableID($0.date, $0.merchant, terms.value) == one.id.uuidString }) { return true }
        return plans.contains {
            $0.value != terms.value && Calendar.current.isDate($0.firstDate, inSameDayAs: terms.first) && one.recognizes($0.merchant)
        }
    }

    /// With no expense of it left, from its next day on.
    private static func plan(for one: Subscription, after since: Date, calendar: Calendar) -> FixedPlan? {
        let terms = one.current, rule = terms.repeatRule
        let day = rule.kind == .months ? terms.day ?? calendar.component(.day, from: terms.first) : nil
        let next = terms.first > since ? terms.first
            : RecurringSchedule.upcoming(1, rule: rule, anchor: terms.first, day: day, now: since).first
        guard let next, let first = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: next) else { return nil }
        return FixedPlan(id: one.id, merchant: String(one.name.prefix(ExpenseRecorder.maxMerchantLength)), amount: terms.amount,
                         currency: terms.currency, category: SubscriptionBook.category, rule: rule.stored, firstDate: first,
                         day: day, counts: one.counts)
    }

    /// The ones the app is to write down whose expense hasn't got here: they are shown all the same.
    static func onTheirWay(originals: [Expense], plans: [FixedPlan], now: Date) -> [FixedPlan] {
        let here = Set(originals.compactMap(\.fixedID) + plans.map(\.id.uuidString))
        return Subscription.everyone(SubscriptionBook.stored)
            .filter { $0.way == .alone && !here.contains($0.id.uuidString) && !isAnother($0, originals: originals, plans: plans) }
            .compactMap { plan(for: $0, after: now, calendar: .current) }
    }

    /// The ones still to start as every screen shows and sets them apart: the saved ones and those on their way.
    static func plans(besides originals: [Expense], now: Date) -> [FixedPlan] {
        let saved = FixedPlan.saved
        return saved + onTheirWay(originals: originals, plans: saved, now: now)
    }

    @MainActor static func plan(_ id: UUID, in context: ModelContext) -> FixedPlan? {
        plans(besides: (try? context.fetch(HomeModel.originals)) ?? [], now: AppClock.now).first { $0.id == id }
    }

    /// What was chosen, by the id of the charge.
    static var chosen: [String: Subscription] {
        Subscription.everyone(SubscriptionBook.stored).reduce(into: [:]) { if $1.way != nil { $0[$1.id.uuidString] = $1 } }
    }

    enum Paid { case no, here, onItsWay }

    /// Whether the charge of a day was already paid, as was said while it waited for its payment. With the payment
    /// not here, it is waited for a day, and then the charge is noted: better twice than lost.
    static func paid(_ one: Subscription?, on day: Date, in context: ModelContext, now: Date, calendar: Calendar) -> Paid {
        guard let one, let mark = one.marks[Subscription.dueKey(day, calendar: calendar)] else { return .no }
        if mark.skipped == true { return .here }
        guard let payment = mark.payment else { return .no }
        let from = payment.date.addingTimeInterval(-1), to = payment.date.addingTimeInterval(1), name = "\(one.id.uuidString)|\(Subscription.dueKey(day, calendar: calendar))"
        let isHere = ((try? context.fetchCount(FetchDescriptor<Expense>(predicate: #Predicate { $0.date > from && $0.date < to }))) ?? 0) > 0
        var all = missing
        if isHere { all[name] = nil; note(all); return .here }
        let since = all[name] ?? now
        all[name] = since
        note(all)
        return now.timeIntervalSince(since) < patience ? .onItsWay : .no
    }

    /// The id of a series that begins on an expense: the same on two iPhones that turn it on without a network.
    ///
    /// Two expenses alike in everything (two children, the same school) are two charges: with one id for both, only one
    /// was noted each month and stopping one stopped both (2026-12-26, independent review). One being written now is
    /// nobody else's, and of two of the same thousandth nothing says which one the other iPhone turned on: each takes its own.
    static func id(from expense: Expense, in context: ModelContext) -> String {
        if expense.persistentModelID.storeIdentifier == nil { return UUID().uuidString }
        // Of one that stopped, it goes on being that one.
        if let own = expense.fixedID, RecurringExpenses.isStopped(expense) || expense.fixedOf == nil, let id = UUID(uuidString: own),
           !SubscriptionBook.saved.contains(where: { $0.id == id }) { return own }
        let second = expense.date.timeIntervalSinceReferenceDate.rounded(.down)
        let amount = PairedSave.Row.text(expense.amount)
        let from = Date(timeIntervalSinceReferenceDate: second - 1), to = Date(timeIntervalSinceReferenceDate: second + 2)
        let near = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.date > from && $0.date < to }))) ?? []
        let isAlone = !near.contains {
            $0 !== expense && $0.merchant == expense.merchant && PairedSave.Row.text($0.amount) == amount
                && thousandth($0.date) == thousandth(expense.date)
        }
        let id = stableID(expense.date, expense.merchant, expense.amount)
        let same: String? = id
        let holders = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedID == same || $0.fixedOf == same }))) ?? []
        return isAlone && !holders.contains { $0 !== expense } ? id : UUID().uuidString
    }

    private static func thousandth(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate * 1_000).rounded(.down)) }

    private static func stableID(_ date: Date, _ merchant: String, _ amount: Decimal) -> String {
        StableID.uuid(of: "\(thousandth(date))|\(merchant)|\(PairedSave.Row.text(amount))").uuidString
    }

    /// The moment of an expense written by hand. One picked in the calendar is on the exact minute: written on each
    /// iPhone, two alike were told apart by nothing. In the middle of a thousandth, which iCloud's rounding never crosses.
    static func moment(_ date: Date) -> Date {
        let second = date.timeIntervalSinceReferenceDate.rounded(.down)
        guard date.timeIntervalSinceReferenceDate - second < 0.000_001 else { return date }
        return Date(timeIntervalSinceReferenceDate: second + (Double(Int.random(in: 0..<1_000)) + 0.5) / 1_000)
    }
}
