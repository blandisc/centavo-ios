import CentavoCore
import Foundation
import SwiftData

/// «Se repite» on an expense (RE1, 2026-12-24): one switch and one question over the two ways a
/// charge is kept. «Solo» is a fixed expense, in the store; «Cuando llegue mi pago» is a
/// subscription, in the settings, with the expense joined to it. Going from one to the other never
/// counts a charge twice, nor loses what was already written down.
@MainActor
enum RepeatSwitch {
    /// What an expense is to what repeats, as its sheet opens.
    enum State: Equatable {
        case off
        /// It is the charge a fixed expense started from, and it still repeats.
        case alone
        /// It paid the charge of `due` of a subscription that goes on.
        case waiting(UUID, due: Date)
        /// The same, of one that is no longer charged.
        case ended(UUID, due: Date)

        var how: HowNoted? {
            switch self {
            case .off, .ended: nil
            case .alone: .alone
            case .waiting: .payment
            }
        }
    }

    /// What the sheet says on «Guardar».
    struct Choice: Equatable {
        /// `nil`: it doesn't repeat.
        var how: HowNoted?
        var rule = RepeatRule.monthly
        /// Its older payments join too (`earlier(of:rule:in:)`).
        var takesEarlier = false
    }

    // MARK: Reading it

    /// Being a subscription's payment comes first: an expense the app wrote down before it changed
    /// to wait for the payment is both.
    static func state(of expense: Expense, in context: ModelContext, subscriptions: [Subscription] = SubscriptionBook.saved,
                      primary: String = CurrencyPreference.current, now: Date = AppClock.now) -> State {
        if expense.amount > 0, let (id, due) = charge(paidBy: expense, in: context, subscriptions: subscriptions,
                                                      primary: primary, now: now) {
            let isOver = subscriptions.first { $0.id == id }?.isCancelled(now: now) == true
            // Over there, and repeating by itself: that is what it is.
            if isOver, expense.repeatsMonthly == true { return .alone }
            return isOver ? .ended(id, due: due) : .waiting(id, due: due)
        }
        return expense.repeatsMonthly == true ? .alone : .off
    }

    /// The id of what repeats from this expense, once it is saved: what is said of the charge is kept by it.
    static func chargeID(of expense: Expense, in context: ModelContext) -> String? {
        switch state(of: expense, in: context) {
        case .waiting(let id, _): id.uuidString
        case .alone: expense.fixedID
        // Its next day is one still to start.
        case .off, .ended: expense.fixedOf.flatMap { of in FixedPlan.saved.contains { $0.id.uuidString == of } ? of : nil }
        }
    }

    /// The charge an expense paid, told from everything around it as the calendar does.
    private static func charge(paidBy expense: Expense, in context: ModelContext, subscriptions: [Subscription],
                               primary: String, now: Date) -> (UUID, Date)? {
        guard !subscriptions.isEmpty else { return nil }
        let near = around(expense.date, months: 2, in: context)
        guard let index = near.rows.firstIndex(where: { $0 === expense }) else { return nil }
        let charges = SubscriptionCharges.resolve(subscriptions, payments: SubscriptionBook.payments(near.rows, primary: primary),
                                                  covering: near.window, in: near.window, now: now)
        return charges.first { $0.payment?.index == index }.map { ($0.subscription, $0.due) }
    }

    private static func around(_ date: Date, months: Int, in context: ModelContext) -> (rows: [Expense], window: DateInterval) {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .month, value: -months, to: date) ?? date
        let end = calendar.date(byAdding: .month, value: months, to: date) ?? date
        return (rows(from: start, to: end, in: context), DateInterval(start: start, end: end))
    }

    private static func rows(from start: Date, to end: Date, in context: ModelContext) -> [Expense] {
        (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= start && $0.date < end },
                                                     sortBy: [SortDescriptor(\.date)]))) ?? []
    }

    /// Its older payments, offered to join: none is taken without asking. `sent`: the shop's name
    /// before it was changed here, which is the one the older ones have.
    static func earlier(of expense: Expense, rule: RepeatRule, sent: String? = nil, in context: ModelContext,
                        primary: String = CurrencyPreference.current) -> [Subscription.Earlier] {
        let own = SubscriptionBook.payment(expense, index: -1, primary: primary)
        let payment = SubscriptionPayment(index: -1, date: own.date, amount: own.amount, currency: own.currency,
                                          merchant: sent ?? own.merchant)
        return earlier(than: payment, rule: rule, besides: expense, in: context, primary: primary)
    }

    /// The same of one still being typed.
    static func earlier(than payment: SubscriptionPayment, rule: RepeatRule, besides expense: Expense? = nil,
                        in context: ModelContext,
                        primary: String = CurrencyPreference.current) -> [Subscription.Earlier] {
        let rows = rows(from: .distantPast, to: payment.date, in: context).filter { $0 !== expense }
        return Subscription.earlier(than: payment, rule: rule, among: SubscriptionBook.payments(rows, primary: primary))
    }

    /// Something that repeats is already called `name`, of either kind: two would be set apart twice.
    static func isTaken(_ name: String, in context: ModelContext, besides expense: Expense? = nil, subscription: UUID? = nil,
                        plan: UUID? = nil, now: Date = AppClock.now) -> Bool {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return false }
        let running = SubscriptionBook.saved.filter { $0.id != subscription && !$0.isCancelled(now: now) }
        if running.contains(where: { $0.recognizes(wanted) }) { return true }
        let originals = ((try? context.fetch(HomeModel.originals)) ?? []).filter { $0 !== expense && $0.repeatsMonthly == true }
        let names = originals.flatMap { [$0.shownName, $0.merchant] } + FixedPlan.saved.filter { $0.id != plan }.map(\.merchant)
        return names.contains { UserCatalog.same($0, wanted) }
    }

    // MARK: Changing it

    /// What goes in the settings along with the store, and only through `PairedSave`: a save that
    /// failed must not leave a subscription for an expense that never was.
    typealias Settling = @MainActor () -> Void

    /// Puts `choice` on an expense whose other fields are already the new ones, and says what is left
    /// for after the store is saved.
    ///
    /// - `sent`: the shop as it came, when it was renamed here: its next payment comes with it.
    /// - `countsChanged`: «No cuenta» was touched here. Otherwise correcting one payment never
    ///   changes whether the rest are set apart.
    static func apply(_ choice: Choice, to expense: Expense, from state: State, dateUnchanged: Bool, sent: String? = nil,
                      countsChanged: Bool = false,
                      in context: ModelContext, primary: String = CurrencyPreference.current,
                      now: Date = AppClock.now) -> Settling {
        // A refund is nobody's payment: the only way it repeats is on its own.
        let how = expense.amount > 0 ? choice.how : choice.how.map { _ in .alone }
        switch (state, how) {
        case (.off, nil):
            return {}
        case (.off, .alone), (.alone, .alone), (.alone, nil):
            let begins = state == .off ? ChargeWays.id(from: expense, in: context) : nil
            ExpenseEditorView.setRepeats(expense, repeats: how != nil, rule: choice.rule, date: expense.date,
                                         dateUnchanged: dateUnchanged, now: now)
            guard how != nil || state == .alone else { return {} }
            // Its own from the start: what is said about it is remembered by it.
            if let begins { expense.fixedID = begins }
            let id = expense.fixedID
            if state == .alone, how != nil { return { SubscriptionBook.describe(id, like: expense, now: now) } }
            return { SubscriptionBook.choose(how == nil ? .none : .alone, for: id, like: expense, now: now) }
        case (.off, .payment):
            // Before it is saved: one being written now takes an id of its own.
            let id = ChargeWays.id(from: expense, in: context)
            return { wait(for: expense, as: id, rule: choice.rule, takesEarlier: choice.takesEarlier, sent: sent, in: context,
                          primary: primary, now: now) }
        case (.alone, .payment):
            let made = waiting(from: expense, rule: choice.rule, dateUnchanged: dateUnchanged, in: context, primary: primary, now: now)
            RecurringExpenses.stopRepeating(expense)
            return { SubscriptionBook.add(made) }
        case (.waiting(let id, let due), _) where expense.amount <= 0:
            // It turned into a refund: that charge is without its payment again.
            return { SubscriptionBook.change(id) { $0.clearMark(due) } }
        case (.waiting(let id, let due), .payment):
            return { follow(expense, in: id, due: due, rule: choice.rule, sent: sent, dateUnchanged: dateUnchanged,
                            countsChanged: countsChanged, in: context, primary: primary, now: now) }
        case (.waiting(let id, let due), .alone), (.ended(let id, let due), .alone):
            return writeAlone(id, touched: expense, due: due, rule: choice.rule, in: context, primary: primary, now: now)
        case (.waiting(let id, let due), nil):
            return {
                keepJoined(expense, in: id, due: due, sent: sent, dateUnchanged: dateUnchanged, primary: primary)
                cancel(id, in: context, primary: primary, now: now)
            }
        case (.ended(let id, let due), nil):
            return { keepJoined(expense, in: id, due: due, sent: sent, dateUnchanged: dateUnchanged, primary: primary) }
        case (.ended(let id, let due), .payment):
            return {
                SubscriptionBook.change(id) { $0.resume(now: now) }
                follow(expense, in: id, due: due, rule: choice.rule, sent: sent, dateUnchanged: dateUnchanged,
                       countsChanged: countsChanged, in: context, primary: primary, now: now)
            }
        }
    }

    /// «Ya no se cobra», with what was paid ahead still joined.
    static func cancel(_ id: UUID, in context: ModelContext, primary: String = CurrencyPreference.current, now: Date = AppClock.now) {
        let paid = charges(of: id, in: context, primary: primary, now: now).charges
        SubscriptionBook.change(id) { $0.cancel(now: now, paid: paid) }
    }

    /// Every charge of one subscription up to the end of this month, with the expenses they point at.
    private static func charges(of id: UUID, in context: ModelContext, primary: String,
                                now: Date) -> (rows: [Expense], charges: [SubscriptionCharge]) {
        let all = SubscriptionBook.saved
        guard let one = all.first(where: { $0.id == id }) else { return ([], []) }
        let calendar = Calendar.current
        let first = one.terms.map(\.first).min() ?? now
        let start = calendar.date(byAdding: .month, value: -1, to: min(first, now)) ?? first
        let end = calendar.date(byAdding: .month, value: 1, to: MonthNavigator.bounds(of: now).end) ?? now
        let rows = rows(from: start, to: end, in: context)
        let window = DateInterval(start: start, end: end)
        let charges = SubscriptionCharges.resolve(all, payments: SubscriptionBook.payments(rows, primary: primary),
                                                  covering: window, in: window, now: now)
        return (rows, charges.filter { $0.subscription == id })
    }

    /// An expense starts one that waits for its next payment.
    private static func wait(for expense: Expense, as id: String, rule: RepeatRule, takesEarlier: Bool, sent: String?, in context: ModelContext,
                             primary: String, now: Date) {
        let earlier = takesEarlier ? earlier(of: expense, rule: rule, sent: sent, in: context, primary: primary) : []
        let start = Calendar.current.date(byAdding: .month, value: -1, to: earlier.first?.due ?? expense.date) ?? expense.date
        let near = rows(from: start, to: max(now, expense.date).addingTimeInterval(1), in: context)
        let all = SubscriptionBook.saved
        let look = SubscriptionWords.look(for: expense.shownName, among: all)
        var made = Subscription.marking(SubscriptionBook.payment(expense, primary: primary), name: expense.shownName, icon: look.icon,
                                        color: look.color, rule: rule, counts: !expense.isUncounted, earlier: earlier,
                                        payments: SubscriptionBook.payments(near, primary: primary), now: now)
        if let sent { made.remember(sent) }
        // The same on two iPhones that turn it on without a network.
        if let id = UUID(uuidString: id) { made.id = id }
        SubscriptionBook.add(made)
    }

    /// How many of what the app wrote down go along as history when it starts to wait: a year of
    /// months. The rest stay as they are among the expenses.
    private static let history = 12

    /// A fixed expense as one that waits: what it wrote down stays as its paid charges.
    private static func waiting(from original: Expense, rule: RepeatRule, dateUnchanged: Bool, in context: ModelContext,
                                primary: String, now: Date) -> Subscription {
        let keepsDay = dateUnchanged && original.rule == rule
        let day = rule.kind == .months ? (keepsDay ? original.repeatDay : nil)
            ?? Calendar.current.component(.day, from: original.date) : nil
        func due(_ row: Expense) -> Date { Subscription.dueDay(near: RecurringExpenses.named(row)?.due ?? row.date, rule: rule, anchor: original.date, day: day) }
        let id = original.fixedID
        let copies = id == nil ? [] : (try? context.fetch(FetchDescriptor<Expense>(
            predicate: #Predicate { $0.isRepeat == true && $0.fixedOf == id }, sortBy: [SortDescriptor(\.date)]))) ?? []
        let written = ([original] + copies.filter { !$0.isDeleted }).sorted { $0.date < $1.date }.suffix(history)
        let latest = written.last ?? original
        var taken = Set([Subscription.dueKey(due(latest))])
        // Another rule: only the last one is a charge of it.
        let earlier = original.rule == rule ? written.dropLast().compactMap { row -> Subscription.Earlier? in
            let due = due(row)
            guard row.amount > 0, taken.insert(Subscription.dueKey(due)).inserted else { return nil }
            return .init(due: due, payment: SubscriptionBook.payment(row, primary: primary))
        } : []
        let look = SubscriptionWords.look(for: original.shownName, among: SubscriptionBook.saved)
        var made = Subscription.marking(SubscriptionBook.payment(latest, primary: primary), name: original.shownName, icon: look.icon,
                                        color: look.color, rule: rule, due: due(latest), day: day, counts: !original.isUncounted,
                                        earlier: earlier, payments: SubscriptionBook.payments(Array(written), primary: primary),
                                        handled: original.repeatsThrough, now: now)
        // The fixed expense's own id, always: it is the same charge, noted another way (`Subscription.way`).
        if let id, let same = UUID(uuidString: id) { made.id = same } else { ReminderBook.carry(from: id, to: made.id.uuidString) }
        // What each charge costs from now on is the original's, whatever its copies cost then.
        made.terms[0].amount = "\(original.amount)"
        made.terms[0].estimated = false
        return made
    }

    /// One still to start, as one that waits: `paid` was its charge of the day of `copy`, and the next
    /// comes when the plan was to start, at what was paid if that is another price.
    private static func waiting(from plan: FixedPlan, copy: Expense, paid: SubscriptionPayment, now: Date) -> Subscription {
        let look = SubscriptionWords.look(for: plan.merchant, among: SubscriptionBook.saved)
        let calendar = Calendar.current, rule = plan.repeatRule
        let due = Subscription.noon(of: copy.date), first = Subscription.noon(of: plan.firstDate)
        func terms(_ amount: Decimal, _ first: Date, day: Int?) -> Subscription.Terms {
            .init(from: calendar.startOfDay(for: first), amount: amount, currency: plan.currency, rule: rule, first: first,
                  day: rule.kind == .months ? day ?? calendar.component(.day, from: first) : nil)
        }
        var made = Subscription(name: plan.merchant, icon: look.icon, color: look.color, terms: terms(copy.amount, due, day: nil))
        made.id = plan.id
        made.counts = plan.counts
        made.join(paid, to: due)
        made.change(to: terms(paid.amount == copy.amount ? plan.value : paid.amount, first, day: plan.day), lastPaid: due, now: now)
        return made
    }

    /// The expense that paid a charge was changed: it still did, under its new name, day or amount.
    /// Moved here to another time altogether, it is told again from scratch.
    private static func keepJoined(_ expense: Expense, in id: UUID, due: Date, sent: String?, dateUnchanged: Bool,
                                   primary: String) {
        let payment = SubscriptionBook.payment(expense, primary: primary)
        let rule = SubscriptionBook.saved.first { $0.id == id }?.current.repeatRule ?? .monthly
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: payment.date)).day ?? 0
        SubscriptionBook.change(id) { one in
            if dateUnchanged || abs(days) <= SubscriptionCharges.span(of: rule) { one.join(payment, to: due) } else { one.clearMark(due) }
            if let sent { one.remember(sent) }
        }
    }

    /// Still waiting: the payment stays joined, and another rule counts from the last charge paid.
    private static func follow(_ expense: Expense, in id: UUID, due: Date, rule: RepeatRule, sent: String?, dateUnchanged: Bool,
                               countsChanged: Bool, in context: ModelContext, primary: String, now: Date) {
        keepJoined(expense, in: id, due: due, sent: sent, dateUnchanged: dateUnchanged, primary: primary)
        // Of the last one paid: leaving an old month out says nothing of the ones to come.
        if countsChanged, charges(of: id, in: context, primary: primary, now: now).charges.last(where: \.isPaid)?.due == due {
            SubscriptionBook.change(id) { $0.counts = expense.isUncounted ? false : nil }
        }
        guard let one = SubscriptionBook.saved.first(where: { $0.id == id }), one.current.repeatRule != rule else { return }
        let last = charges(of: id, in: context, primary: primary, now: now).charges.last(where: \.isPaid)?.due ?? due
        var terms = Subscription.Terms(from: Calendar.current.startOfDay(for: last), amount: one.current.value,
                                       currency: one.current.currency, estimated: one.current.estimated, rule: rule, first: last,
                                       day: rule.kind == .months ? one.current.day ?? Calendar.current.component(.day, from: last) : nil)
        terms.fromDay = one.current.fromDay
        SubscriptionBook.change(id) { $0.change(to: terms, lastPaid: last, now: now) }
    }

    /// One that waited is written down by the app from now on: its last payment is the one it repeats,
    /// and the rest stay as that one's charges, so what the month has left doesn't move.
    ///
    /// With no payment yet, or one that can't stand for the rest (it cost something else than it does
    /// now, or it was paid in another month than its own), it is a plan for its next day. This
    /// month's charge that came and has no payment is written down: it was set apart. With another
    /// rule it is a plan too, counted from the last charge paid: what came by the old one is no
    /// longer a charge, as when it goes on waiting (`follow`).
    ///
    /// The store is left for the caller to save; what is returned comes after. `due`: the charge
    /// `touched` paid.
    static func writeAlone(_ id: UUID, touched: Expense? = nil, due: Date? = nil, rule: RepeatRule? = nil, in context: ModelContext,
                           primary: String = CurrencyPreference.current, now: Date = AppClock.now) -> Settling {
        guard let one = SubscriptionBook.saved.first(where: { $0.id == id }) else { return {} }
        let terms = one.current
        let rule = rule ?? terms.repeatRule
        let found = charges(of: id, in: context, primary: primary, now: now)
        var paid = found.charges.compactMap { charge in charge.payment.map { (due: charge.due, row: found.rows[$0.index]) } }
        // The one on screen, changed and not saved yet, may no longer be told apart by itself.
        if let touched, !paid.contains(where: { $0.row === touched }) {
            // Its day corrected, it is still the payment of the same charge.
            let near = due.map { abs($0.timeIntervalSince(touched.date)) <= Double(SubscriptionCharges.span(of: terms.repeatRule) + 1) * 86_400 }
            paid.append((near == true ? due ?? touched.date : touched.date, touched))
        }
        paid.sort { $0.row.date < $1.row.date }
        let isSameRule = rule == terms.repeatRule
        var missing = one.isCancelled(now: now) || !isSameRule ? nil : unpaid(found.charges, of: one, after: paid.last?.due, now: now)
        // Its own id, not a new one: changed on two devices without a network, they are one.
        let newID = one.id.uuidString
        let isSamePrice = terms.estimated || paid.last?.row === touched || paid.last?.row.amount == terms.value
        // One still to come was said not to: only a plan can start after it.
        let skipsNext = skipped(one).contains { $0 >= Subscription.dueKey(now) }
        guard let last = paid.last, isSamePrice, isSameRule, !skipsNext, stands(last.row.date, for: last.due, rule: rule) else {
            // What was paid keeps counting as the charges they were, of something that no longer goes on.
            var written = paid.map(\.row)
            if skipsNext, let first = missing {
                // From the one that came, the plan would write the one that won't too.
                written += found.charges.filter { $0.due >= first && Calendar.current.startOfDay(for: $0.due) <= now }
                    .map { writeDown(one, amount: $0.amount, currency: $0.currency, on: $0.due, in: context, now: now) }
                missing = nil
            }
            let settles = missing
            keepApart(written)
            for row in written { leave(row, asChargeOf: newID, isLast: row === written.last) }
            let amount = isSamePrice ? paid.last?.row.amount : nil
            return {
                startPlan(from: one, rule: rule, amount: amount ?? terms.value, paid: paid.map(\.due), missing: settles, now: now)
                if settles != nil { logDue(in: context, now: now) }
            }
        }
        let original = last.row
        keepApart(paid.map(\.row))
        let settles = missing
        // Copies of a fixed expense it was before follow it here, or they would stand in for others.
        for old in Set(paid.compactMap(\.row.fixedOf)) {
            let of: String? = old
            for copy in (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))) ?? [] {
                copy.fixedOf = newID
                if copy.fixedID == old { copy.fixedID = RecurringExpenses.noLongerFirst(of: newID) }
            }
        }
        for (_, row) in paid where row !== original {
            // The other iPhone's own of the first one may still repeat here: two of them, and each took the other for its copy.
            if row.repeatsMonthly == true {
                RecurringExpenses.stopRepeating(row)
                row.fixedID = RecurringExpenses.noLongerFirst(of: newID)
            }
            row.isRepeat = true
            row.fixedOf = newID
            if row.fixedID == nil { row.fixedID = UUID().uuidString }
        }
        // Each iPhone wrote its own down at the same second, and as the first one it no longer says which is which:
        // with its own hair of a second both keep the same (2026-12-25).
        if ChargeName(original.fixedID) != nil, !original.cameFromWallet, original.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) == 0 {
            original.date.addTimeInterval(Double.random(in: RecurringExpenses.tieBreakRange))
        }
        original.isRepeat = nil
        original.fixedOf = nil
        original.fixedID = newID
        original.repeatsMonthly = true
        original.repeatRule = rule.stored
        let day = rule.kind == .months ? terms.day ?? Calendar.current.component(.day, from: last.due) : nil
        original.repeatDay = day
        // A charge paid ahead of its day is not written down again when it comes.
        let lived = RecurringSchedule.lastCharge(rule: rule, anchor: original.date, day: day, through: now)
        // The whole day of the last one paid: paid ahead in the evening, its own came hours after noon.
        let calendar = Calendar.current
        let lastDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last.due))?.addingTimeInterval(-1) ?? last.due
        // By months, a month reached is a month done whatever the day (`RecurringSchedule.dates`).
        original.repeatsThrough = missing
            .map { RecurringSchedule.before(rule.kind == .months ? MonthNavigator.bounds(of: $0).start : calendar.startOfDay(for: $0)) }
            ?? max(lived, lastDay, original.date)
        return {
            SubscriptionBook.choose(.alone, for: newID, like: original, now: now)
            if settles != nil { logDue(in: context, now: now) }
        }
    }

    /// «Solo» chosen in the charge's own sheet, along with what else was changed there: the app writes
    /// it down from `next`, the day the sheet says, with its new name and price. What was paid stays
    /// as it is; what this month had already set apart and never came is written down as it was
    /// expected, unless it now comes by another rule. Throws with nothing changed.
    static func turnAlone(_ id: UUID, from next: Date, in context: ModelContext, primary: String = CurrencyPreference.current,
                          now: Date = AppClock.now, edit: (inout Subscription) -> Void) throws {
        guard let old = SubscriptionBook.saved.first(where: { $0.id == id }) else { return }
        var new = old
        edit(&new)
        let calendar = Calendar.current
        let terms = new.current, rule = terms.repeatRule
        let found = charges(of: id, in: context, primary: primary, now: now)
        let paid = found.charges.compactMap { charge in charge.payment.map { (due: charge.due, row: found.rows[$0.index]) } }
            .sorted { $0.row.date < $1.row.date }
        let newID = old.id.uuidString
        var written = paid.map(\.row)
        if !old.isCancelled(now: now), rule == old.current.repeatRule {
            let month = MonthNavigator.bounds(of: now).start, last = paid.last?.due ?? .distantPast
            let missing = found.charges.filter {
                ($0.state == .ask([]) || $0.state == .next) && $0.due >= month && $0.due > last
                    && calendar.startOfDay(for: $0.due) <= now && Subscription.dueKey($0.due) < Subscription.dueKey(next)
            }
            written += missing.map { writeDown(old, amount: $0.amount, currency: $0.currency, on: $0.due, in: context, now: now) }
        }
        // The day on the sheet, unless that one was already paid or said not to come. With one of those
        // among the days that already came, the plan starts after it, or it would be written again.
        // One with a payment like it, still to answer, was already spent.
        let likely = found.charges.filter { $0.isAsk && !$0.isPending && $0.due <= now }
        let settled = Set((paid.map(\.due) + likely.map(\.due)).map { Subscription.dueKey($0) }).union(skipped(old))
        func isSettled(_ day: Date) -> Bool { settled.contains(Subscription.dueKey(day)) }
        let day = rule.kind == .months ? terms.day ?? calendar.component(.day, from: next) : nil
        let horizon = calendar.date(byAdding: .year, value: 3, to: max(next, now)) ?? next
        let days = [next] + RecurringSchedule.dates(rule: rule, anchor: next, day: day, after: next, through: horizon)
        let lastSettled = days.lastIndex { calendar.startOfDay(for: $0) <= now && isSettled($0) }
        let before = days[..<(lastSettled ?? 0)].filter { !isSettled($0) }
        written += before.map { writeDown(new, amount: terms.value, currency: terms.currency, on: $0, in: context, now: now) }
        let start = days[(lastSettled ?? 0)...].first { !isSettled($0) } ?? next
        keepApart(written)
        for row in written { leave(row, asChargeOf: newID, isLast: row === written.last) }
        let plan = FixedPlan(id: old.id, merchant: String(new.name.prefix(ExpenseRecorder.maxMerchantLength)), amount: terms.amount,
                             currency: terms.currency, category: SubscriptionBook.category, rule: rule.stored,
                             firstDate: morning(of: start), day: day, counts: new.counts)
        do {
            try PairedSave.save(context, after: written.last) {
                FixedPlan.save(FixedPlan.saved.filter { $0.id != plan.id } + [plan])
                SubscriptionBook.put(new, .alone, now: now)
            }
        } catch {
            context.rollback()
            throw error
        }
        _ = try? RecurringExpenses.logDue(in: context, now: now)
    }

    /// A charge that came and wasn't paid, as an expense of its own. Its hair of a second tells it from
    /// the one another phone wrote, so both keep the same (`RecurringExpenses.tieBreakRange`).
    private static func writeDown(_ one: Subscription, amount: Decimal, currency: String, on day: Date,
                                  in context: ModelContext, now: Date) -> Expense {
        let date = min(morning(of: day), now).addingTimeInterval(Double.random(in: RecurringExpenses.tieBreakRange))
        let row = Expense(amount: amount, currencyMarker: currency, merchant: String(one.name.prefix(ExpenseRecorder.maxMerchantLength)),
                          date: date, category: SubscriptionBook.category)
        if one.counts == false { row.markUncounted(.reimbursed) }
        row.fixedID = ChargeName(due: morning(of: day), own: UUID().uuidString, calendar: .current).id
        context.insert(row)
        return row
    }

    /// Two real payments written by hand with the same time: as charges of one thing, `logDue` would
    /// take them for the same charge from two phones and delete one.
    private static func keepApart(_ rows: [Expense]) {
        var taken = Set<Int>()
        for row in rows {
            while !taken.insert(Int(row.date.timeIntervalSinceReferenceDate.rounded(.down))).inserted { row.date.addTimeInterval(1) }
        }
    }

    /// What was paid keeps counting as the charge it was, of something that is now written down some
    /// other way. The last one carries its id (`FixedCopies.stoppedIDs`).
    private static func leave(_ row: Expense, asChargeOf id: String, isLast: Bool) {
        row.isRepeat = true
        row.repeatsMonthly = nil
        row.fixedOf = id
        // One that says the day it was due on goes on saying it.
        row.fixedID = isLast ? id : ChargeName(row.fixedID)?.id ?? UUID().uuidString
    }

    /// The one a series that stopped is known by: the same on every iPhone, or each would choose its own.
    private static func firstOne(_ rows: [Expense]) -> Expense? {
        rows.min { ($0.date, $0.fixedID ?? "") < ($1.date, $1.fixedID ?? "") }
    }

    /// «Esta vez no se cobró», by day.
    private static func skipped(_ one: Subscription) -> Set<String> {
        Set(one.marks.filter { $0.value.skipped == true }.keys)
    }

    /// When the app writes a charge down.
    private static func morning(of day: Date) -> Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    /// Once both are saved: writing it down saves the store.
    private static func logDue(in context: ModelContext, now: Date) {
        if let draft = PairedSave.draft { draft.logsDue = now } else { _ = try? RecurringExpenses.logDue(in: context, now: now) }
    }

    /// The first charge of this month that already came, with no payment and nothing like one, once
    /// every one after it is the same: the app writes them down from there on.
    private static func unpaid(_ charges: [SubscriptionCharge], of one: Subscription, after last: Date?, now: Date) -> Date? {
        let calendar = Calendar.current
        let month = MonthNavigator.bounds(of: now)
        let come = charges.filter {
            $0.due >= month.start && calendar.startOfDay(for: $0.due) <= now && $0.due > (last ?? .distantPast)
        }
        guard let first = come.reversed().prefix(while: { $0.state == .ask([]) || $0.state == .next }).last?.due else { return nil }
        let today = Subscription.dueKey(now)
        // «No se cobró» said of a later one: writing from the first would write that one too.
        let skippedLater = one.marks.contains { $0.value.skipped == true && $0.key > Subscription.dueKey(first) && $0.key <= today }
        return skippedLater ? nil : first
    }

    /// Whether the days of `rule` can be counted from the day it was paid: paid in January, a charge
    /// of December the 31st would come again that January, or skip it.
    private static func stands(_ date: Date, for due: Date, rule: RepeatRule) -> Bool {
        switch rule {
        case .semimonthly: true
        case .weeks: Calendar.current.isDate(date, inSameDayAs: due)
        case .months: MonthNavigator.isSameMonth(date, as: due)
        }
    }

    /// Its next day not paid yet, as a fixed expense still to start. It takes its id, which its
    /// history already follows.
    private static func startPlan(from one: Subscription, rule: RepeatRule, amount: Decimal, paid: [Date],
                                  missing: Date?, now: Date) {
        let terms = one.current
        let isSameRule = rule == terms.repeatRule
        let anchor = isSameRule ? terms.first : paid.last ?? terms.first
        let day = rule.kind == .months ? terms.day ?? Calendar.current.component(.day, from: anchor) : nil
        let done = Set(paid.map { Subscription.dueKey($0) }).union(skipped(one))
        let next = RecurringSchedule.upcoming(done.count + 1, rule: rule, anchor: anchor, day: day, now: now)
        let starts = [missing].compactMap { $0 } + [anchor].filter { $0 > now } + next
        if let first = starts.first(where: { !done.contains(Subscription.dueKey($0)) }) {
            let plan = FixedPlan(id: one.id, merchant: one.name, amount: "\(amount)", currency: terms.currency,
                                 category: SubscriptionBook.category, rule: rule.stored, firstDate: morning(of: first),
                                 day: day, counts: one.counts)
            FixedPlan.save(FixedPlan.saved.filter { $0.id != one.id } + [plan])
            SubscriptionBook.put(one, .alone, now: now)
            return SubscriptionBook.describe(plan, now: now)
        }
        // With no day left to start on, it doesn't go on: nobody would be waiting for it.
        SubscriptionBook.put(one, .alone, now: now)
    }

    /// The one that waits which only this expense has paid: deleting it takes the charge along, or it
    /// would go on being expected with nothing left to turn it off from.
    static func onlyPaid(by expense: Expense, in context: ModelContext, primary: String = CurrencyPreference.current,
                         now: Date = AppClock.now) -> Subscription? {
        guard case .waiting(let id, _) = state(of: expense, in: context, primary: primary, now: now) else { return nil }
        guard charges(of: id, in: context, primary: primary, now: now).charges.filter(\.isPaid).count == 1 else { return nil }
        return SubscriptionBook.saved.first { $0.id == id }
    }

    // MARK: The same charge, written down and paid

    /// «Es el mismo pago»: the one from Wallet stays, the one the app wrote down goes, and from now on
    /// it waits for the payment. Throws with nothing changed.
    static func keepPayment(_ payment: Expense, insteadOf copy: Expense, in context: ModelContext,
                            primary: String = CurrencyPreference.current, now: Date = AppClock.now) throws {
        let paid = SubscriptionBook.payment(payment, primary: primary)
        // What the person had put on the copy, on the one that stays.
        func inherit() {
            if payment.category == nil || payment.hasSuggestedCategory, let category = copy.category {
                payment.category = category
                payment.categorySource = copy.categorySource
            }
            if copy.isUncounted, !payment.isUncounted {
                payment.countedAmount = copy.countedAmount
                payment.uncountedReason = copy.uncountedReason
            }
        }
        // Read before anything goes, and with it the other phone's own of the same charge.
        inherit()
        RecurringExpenses.dropTwins(of: copy, in: context)
        let gone = PairedSave.Row(copy), taken = RecurringExpenses.Deletion(copy, in: context)
        func saveOrBack(_ settle: @MainActor () -> Void = {}) throws {
            do {
                // First what goes with the copy, and last that it goes on waiting: the last choice rules.
                try PairedSave.save(context, gone: gone) {
                    taken.settle()
                    settle()
                }
            } catch {
                context.rollback()
                throw error
            }
        }
        // It already waits (another of its charges was answered before): only the payment changes.
        switch state(of: copy, in: context, primary: primary, now: now) {
        case .waiting(let id, let due), .ended(let id, let due):
            context.delete(copy)
            try saveOrBack { SubscriptionBook.change(id) { $0.join(paid, to: due) } }
            return
        case .off, .alone: break
        }
        let isFirst = copy.repeatsMonthly == true
        guard let original = isFirst ? copy : RecurringExpenses.original(of: copy, in: context) else {
            // What it was a charge of may go on, still to start: from now on that waits. Else it no
            // longer repeats, and one of the two is enough.
            let plan = FixedPlan.saved.first { $0.id.uuidString == copy.fixedOf }
            let made = plan.map { waiting(from: $0, copy: copy, paid: paid, now: now) }
            let of = copy.fixedOf
            if of != nil, copy.fixedID == of {
                // Its other charges are still those of something that stopped (`FixedCopies.stoppedIDs`).
                let rest = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))
                firstOne(rest.filter { $0 !== copy })?.fixedID = of
            }
            context.delete(copy)
            try saveOrBack {
                guard let plan, let made else { return }
                FixedPlan.save(FixedPlan.saved.filter { $0.id != plan.id })
                SubscriptionBook.add(made)
            }
            return
        }
        let rule = original.rule
        let due = Subscription.dueDay(near: RecurringExpenses.named(copy)?.due ?? copy.date, rule: rule, anchor: original.date, day: original.repeatDay)
        if !isFirst { context.delete(copy) }
        var made = waiting(from: original, rule: rule, dateUnchanged: true, in: context, primary: primary, now: now)
        made.join(paid, to: due)
        if made.current.value != paid.amount, !made.current.estimated {
            var terms = made.current
            terms.amount = "\(paid.amount)"
            made.change(to: terms, lastPaid: due, now: now)
        }
        if isFirst {
            // Its copies are still those of something that stopped (`FixedCopies.stoppedIDs`).
            let id = original.fixedID
            let copies = id == nil ? [] : try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == id }))
            firstOne(copies)?.fixedID = id
            context.delete(original)
        } else {
            RecurringExpenses.stopRepeating(original)
        }
        try saveOrBack {
            SubscriptionBook.add(made)
            if !isFirst { RecurringExpenses.answer(stopped: original) }
        }
    }
}
