import CentavoCore
import Foundation

/// A fixed expense whose first charge has not come yet: «$500 cada lunes, desde el lunes 26».
///
/// Nothing in the store has a future date, so until that day it lives here, in the same synced
/// settings as the budget (`BudgetSync`), and is set apart from «Hoy puedes gastar» like any
/// other fixed expense. On its day `RecurringExpenses.logDue` turns it into the real first
/// charge, which then repeats like every fixed expense.
struct FixedPlan: Codable, Hashable, Identifiable {
    var id = UUID()
    var merchant: String
    /// Kept as text so the cents stay exact, like the budget.
    var amount: String
    /// The ISO code it was set up in.
    var currency: String
    var category: String?
    /// The card it is paid with, if one was chosen. Optional: plans saved before it decode.
    var card: String? = nil
    var rule: String?
    var firstDate: Date
    /// The day of the month it was asked for, when `firstDate` had to fall earlier («31» in a
    /// 30-day month). Optional: plans saved before it decode.
    var day: Int? = nil
    /// `false`: its charges are noted but «No cuenta» (paid by work). Optional: plans from before.
    var counts: Bool? = nil
    /// When it was put on the list: it tells one set up again from the one taken away before it.
    var made: Date? = nil

    var value: Decimal { Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
    var repeatRule: RepeatRule { RepeatRule(stored: rule) }

    static let key = "fijosPorEmpezar"

    /// One at a time (`LenientList`): a plan that doesn't read never empties the rest.
    static func decode(_ stored: String) -> [FixedPlan] {
        LenientList.decode(FixedPlan.self, from: stored).items
    }

    /// A plan already stored that doesn't read is written back as it was, never dropped.
    static func encode(_ list: [FixedPlan], keepingUnreadFrom stored: String = "") -> String {
        LenientList.encode(list, keepingUnreadFrom: stored)
    }

    static var saved: [FixedPlan] { decode(PairedSave.read(key, from: .standard)) }

    /// The ones that started or were deleted, and when, synced: with the list alone, one another
    /// phone hadn't heard of looked the same as one it had taken away.
    static let removedKey = "fijosQuitados"

    private struct Removal: Codable {
        let id: String
        let at: Date
    }

    static func removed(_ stored: String) -> [String: Date] {
        LenientList.decode(Removal.self, from: stored).items.reduce(into: [:]) { all, one in
            all[one.id] = max(one.at, all[one.id] ?? .distantPast)
        }
    }

    static func encode(removed: [String: Date]) -> String {
        LenientList.encode(removed.map { Removal(id: $0.key, at: $0.value) }.sorted { $0.id < $1.id })
    }

    static func joinRemoved(_ mine: String, _ theirs: String) -> String {
        encode(removed: removed(mine).merging(removed(theirs)) { max($0, $1) })
    }

    /// Taken away, and not set up again since.
    private func isGone(_ removed: [String: Date]) -> Bool {
        removed[id.uuidString].map { $0 >= made ?? .distantPast } ?? false
    }

    /// iCloud's list and this phone's as one, without what either took away: two phones that each
    /// changed theirs without a network left only one's list, or brought back one already gone.
    static func join(mine: String, remote: String, removed: [String: Date]) -> String {
        let theirs = decode(remote)
        let here = decode(mine).filter { !$0.isGone(removed) }
        var joined = theirs.filter { !$0.isGone(removed) }
        for plan in here {
            guard let same = joined.firstIndex(where: { $0.id == plan.id }) else { joined.append(plan); continue }
            if plan.made ?? .distantPast > joined[same].made ?? .distantPast { joined[same] = plan }
        }
        return joined == theirs ? remote : encode(joined, keepingUnreadFrom: remote)
    }

    /// `list` in place of `before`: what is no longer in it is noted as taken away, and what is
    /// new to it (all of it, from a backup) as set up now, later than any time it was taken.
    static func replacing(_ before: [FixedPlan], with list: [FixedPlan], removed: [String: Date], anew: Bool = false,
                          now: Date = .now) -> (list: [FixedPlan], removed: [String: Date]) {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let kept = list.map { plan in
            var plan = plan
            if let same = old[plan.id], !anew {
                plan.made = same.made
            } else {
                plan.made = max(now, removed[plan.id.uuidString]?.addingTimeInterval(1) ?? now)
            }
            return plan
        }
        let staying = Set(list.map(\.id))
        let gone = before.filter { !staying.contains($0.id) }.map { ($0.id.uuidString, max(now, $0.made ?? now)) }
        return (kept, removed.merging(gone) { max($0, $1) })
    }

    static func save(_ list: [FixedPlan]) {
        let stored = PairedSave.read(key, from: .standard)
        let before = removed(PairedSave.read(removedKey, from: .standard))
        let new = replacing(decode(stored), with: list, removed: before)
        if new.removed != before {
            // First: whoever gets the list already knows what was taken from it.
            PairedSave.write(encode(removed: new.removed), to: removedKey, in: .standard)
        }
        PairedSave.write(encode(new.list, keepingUnreadFrom: stored), to: key, in: .standard)
    }
}

/// One line of «Gastos fijos»: a fixed expense already running, or one about to start.
struct FixedItem: Identifiable {
    let id: String
    let name: String
    let amount: Decimal
    /// What each charge sets apart from the budget: nothing for one that doesn't count.
    let counted: Decimal
    let currency: String
    let ruleText: String
    /// The next charge, if any comes within a year.
    let next: Date?
    /// Charges still to come this month: what is set apart.
    let coming: [Date]
    /// The fixed expense's first charge, to edit or stop it; `nil` for one not started yet.
    let original: Expense?
    let plan: FixedPlan?
}

/// What the fixed expenses add up to, for the budget and for «Gastos fijos».
enum FixedOutlook {
    static func items(originals: [Expense], plans: [FixedPlan], now: Date = AppClock.now,
                      calendar: Calendar = .current) -> [FixedItem] {
        let running = originals.filter { $0.repeatsMonthly == true }.map { original in
            let rule = original.rule
            let after = original.repeatsThrough ?? original.date
            return FixedItem(
                id: String(describing: original.persistentModelID),
                name: original.shownName,
                amount: original.amount,
                counted: original.counted,
                currency: original.currencyMarker ?? CurrencyPreference.current,
                ruleText: rule.describe(anchor: original.date, day: original.repeatDay, calendar: calendar),
                next: RecurringSchedule.next(rule: rule, anchor: original.date, day: original.repeatDay,
                                             after: after, now: now, calendar: calendar),
                coming: RecurringSchedule.comingThisMonth(rule: rule, anchor: original.date,
                                                          day: original.repeatDay, after: after,
                                                          now: now, calendar: calendar),
                original: original, plan: nil
            )
        }
        let starting = plans.map { plan in
            let rule = plan.repeatRule
            return FixedItem(
                id: plan.id.uuidString,
                name: MerchantName.readable(plan.merchant) ?? plan.merchant,
                amount: plan.value,
                counted: plan.counts == false ? 0 : plan.value,
                currency: plan.currency,
                ruleText: rule.describe(anchor: plan.firstDate, day: plan.day, calendar: calendar),
                // With the day asked for, as `logDue` will: «el último día» from a 30th showed
                // the 30th of May, not the 31st (2026-11-19).
                next: plan.firstDate > now ? plan.firstDate
                    : RecurringSchedule.next(rule: rule, anchor: plan.firstDate, day: plan.day,
                                             after: plan.firstDate, now: now, calendar: calendar),
                coming: comingThisMonth(of: plan, now: now, calendar: calendar),
                original: nil, plan: plan
            )
        }
        return (running + starting).sorted { ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture) }
    }

    /// What is set apart from «Hoy puedes gastar»: the main currency's charges still to come
    /// this month. Other currencies are not added to it, as everywhere else.
    static func reserved(originals: [Expense], plans: [FixedPlan], primary: String, now: Date = AppClock.now,
                         calendar: Calendar = .current) -> Decimal {
        items(originals: originals, plans: plans, now: now, calendar: calendar)
            .filter { CurrencyResolver.isoCode(for: $0.currency, primary: primary) == primary }
            .reduce(Decimal(0)) { $0 + $1.counted * Decimal($1.coming.count) }
    }

    /// Its first charge is a charge too: the one that comes first.
    private static func comingThisMonth(of plan: FixedPlan, now: Date, calendar: Calendar) -> [Date] {
        guard let end = calendar.dateInterval(of: .month, for: now)?.end else { return [] }
        let first = calendar.isDate(plan.firstDate, equalTo: now, toGranularity: .month) && plan.firstDate > now
            ? [plan.firstDate] : []
        let later = RecurringSchedule.dates(rule: plan.repeatRule, anchor: plan.firstDate, day: plan.day,
                                            after: plan.firstDate, through: end.addingTimeInterval(-1),
                                            calendar: calendar)
        return first + later.filter { $0 > now }
    }
}
