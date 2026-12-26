import Foundation

/// One charge of a subscription: its day, and whether its payment is there.
public struct SubscriptionCharge: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// Its payment is among the expenses. `nil`: joined to one outside what was looked at.
        case paid(SubscriptionPayment?)
        /// Still to come, today included.
        case next
        /// Its day passed, or a payment that is almost it came: the person says (CF1). The
        /// likeliest payment first; empty when there is none like it.
        case ask([SubscriptionPayment])
    }

    public let subscription: UUID
    /// The day it was meant to come.
    public let due: Date
    public let state: State
    /// What was paid; what is expected while it isn't.
    public let amount: Decimal
    public let currency: String
    /// The amount is a guess: an estimated one that hasn't been paid.
    public let isEstimated: Bool
    /// Counts toward the budget (`Subscription.counts`).
    public let isCounted: Bool

    /// Where the calendar shows it: the day it was paid, else the day it's due.
    public var date: Date {
        if case .paid(let payment?) = state { return payment.date }
        return due
    }

    public var isPaid: Bool { if case .paid = state { return true } else { return false } }
    public var isNext: Bool { state == .next }
    public var isAsk: Bool { if case .ask = state { return true } else { return false } }
    public var payment: SubscriptionPayment? { if case .paid(let payment) = state { return payment } else { return nil } }

    /// Whether its money is still to leave: to come, or past its day with no payment like it. One
    /// with a likely payment was already spent, and set apart it would count twice.
    public var isPending: Bool {
        switch state {
        case .paid: false
        case .next: true
        case .ask(let likely): likely.isEmpty
        }
    }
}

public enum SubscriptionCharges {
    /// How far from its day a payment may come and still be asked about.
    public static let reach = 10

    /// Beyond what iCloud rounds, and within what tells two alike (`ChargeWays.moment`).
    private static let exact: TimeInterval = 0.000_6

    /// Two moments of one second, each with its own fraction, are of two expenses: with only the twin here, the charge
    /// took it for its own (2026-12-26). On the whole second nothing says so.
    private static func areTwo(_ one: Date, _ other: Date) -> Bool {
        let apart = abs(one.timeIntervalSince(other))
        func isWhole(_ date: Date) -> Bool {
            let moment = date.timeIntervalSinceReferenceDate
            return abs(moment - moment.rounded()) < exact
        }
        return apart >= exact && apart < 1 && !isWhole(one) && !isWhole(other)
    }

    /// The charges due inside `window`, by day. `payments` are the expenses inside `covering`: a
    /// charge joined to a payment outside it is taken at its word, not as deleted.
    ///
    /// Each payment is one charge only. First the ones the person joined, then the ones that came
    /// just as expected (same merchant, same amount, same day), and only then the likely ones.
    public static func resolve(_ subscriptions: [Subscription], payments: [SubscriptionPayment],
                               covering: DateInterval, in window: DateInterval, now: Date,
                               calendar: Calendar = .current) -> [SubscriptionCharge] {
        struct Due {
            let subscription: Subscription
            let date: Date
            let terms: Subscription.Terms
            let mark: Subscription.Mark?
            var state: SubscriptionCharge.State?
        }
        var dues: [Due] = []
        for subscription in subscriptions {
            for (date, terms) in subscription.dues(in: window, calendar: calendar) {
                let mark = subscription.marks[Subscription.dueKey(date, calendar: calendar)]
                if mark?.skipped == true { continue }
                dues.append(Due(subscription: subscription, date: date, terms: terms, mark: mark))
            }
        }
        dues.sort { ($0.date, $0.subscription.id.uuidString) < ($1.date, $1.subscription.id.uuidString) }
        let joinable = payments.filter { $0.amount > 0 }
        let charges = joinable.filter { !$0.isFixed }
        var used = Set<Int>()

        // Each its very own first: of two alike, the first one found was the other's, and what was asked of one was
        // done to both, or to the other when only that one was here (2026-12-26). What the app writes down comes at the
        // same second for both, and there only its series tells. Then the ones changed since.
        // One from before may be known by another id than what the app wrote for it: only then does it look among
        // another's, and never with some of its own here.
        let written = Set(joinable.compactMap(\.series))
        // The day first: comparing the amounts of years of expenses for each charge froze «Cobros» (2026-12-26).
        let alike = dues.map { due -> [SubscriptionPayment] in
            guard let said = due.mark?.payment else { return [] }
            return joinable.filter {
                abs($0.date.timeIntervalSince(said.date)) < 2 * 86_400 && said.isSame(as: $0, calendar: calendar) && !areTwo(said.date, $0.date)
            }
        }
        for (isOwn, isExact) in [(true, true), (true, false), (false, true), (false, false)] {
            for index in dues.indices where dues[index].state == nil {
                guard let said = dues[index].mark?.payment else { continue }
                let id = dues[index].subscription.id.uuidString
                func apart(_ payment: SubscriptionPayment) -> TimeInterval { abs(payment.date.timeIntervalSince(said.date)) }
                let near = alike[index].filter {
                    !used.contains($0.index)
                        && ($0.series == id || !isOwn && ($0.series == nil || !$0.isKept && !written.contains(id))) && (!isExact || apart($0) < exact)
                }
                // One of another series, only with no other, and never of one known by itself: with its own deleted, the
                // charge took its twin's, and that one lost it.
                func rank(_ payment: SubscriptionPayment) -> (Int, Int, TimeInterval) {
                    (payment.series == nil ? 0 : 1, payment.isFixed ? 1 : 0, apart(payment))
                }
                if let payment = near.min(by: { rank($0) < rank($1) }) {
                    used.insert(payment.index)
                    dues[index].state = .paid(payment)
                } else if !isOwn, !isExact, !covering.contains(said.date) {
                    dues[index].state = .paid(nil)
                }
            }
        }
        func rejected(_ due: Due, _ payment: SubscriptionPayment) -> Bool {
            due.mark?.payment.map { areTwo($0.date, payment.date) } == true
                || (due.mark?.rejected ?? []).contains { $0.isSame(as: payment, calendar: calendar) }
        }
        for index in dues.indices where dues[index].state == nil {
            let due = dues[index]
            guard let payment = charges.first(where: {
                !used.contains($0.index) && calendar.isDate($0.date, inSameDayAs: due.date)
                    && $0.currency == due.terms.currency && (due.terms.estimated || $0.amount == due.terms.value)
                    && due.subscription.recognizes($0.merchant) && !rejected(due, $0)
            }) else { continue }
            used.insert(payment.index)
            dues[index].state = .paid(payment)
        }
        let today = calendar.startOfDay(for: now)
        return dues.map { due in
            let state = due.state ?? {
                let likely = likely(for: due.subscription, due.date, due.terms, calendar: calendar,
                                    among: charges.filter { !used.contains($0.index) && !rejected(due, $0) })
                if due.date < today { return .ask(likely) }
                // Not past its day yet: only one that carries its name, or that very day its amount
                // under another one. Not asked, it was spent and set apart at once until tomorrow.
                let early = likely.filter {
                    due.subscription.recognizes($0.merchant) || calendar.isDate($0.date, inSameDayAs: due.date)
                }
                return early.isEmpty ? .next : .ask(early)
            }()
            var amount = due.terms.value
            var paid = false
            var paidCurrency: String?
            if case .paid(let payment) = state {
                paid = true
                paidCurrency = payment?.currency
                amount = payment?.amount ?? due.mark?.payment.flatMap { Decimal(string: $0.amount) } ?? amount
            }
            return SubscriptionCharge(subscription: due.subscription.id, due: due.date, state: state, amount: amount,
                                      currency: paidCurrency ?? due.terms.currency, isEstimated: due.terms.estimated && !paid,
                                      isCounted: due.subscription.counts != false)
        }
    }

    /// The payments it may have been: its merchant another day or for another amount, or its
    /// amount under another name. Never one that names another subscription's shop for sure: that
    /// one was already taken.
    private static func likely(for subscription: Subscription, _ due: Date, _ terms: Subscription.Terms,
                               calendar: Calendar, among payments: [SubscriptionPayment]) -> [SubscriptionPayment] {
        let span = span(of: terms.repeatRule)
        func distance(_ payment: SubscriptionPayment) -> Int {
            let from = calendar.startOfDay(for: due), to = calendar.startOfDay(for: payment.date)
            return abs(calendar.dateComponents([.day], from: from, to: to).day ?? .max)
        }
        let near = payments.filter { payment in
            guard distance(payment) <= span else { return false }
            if subscription.recognizes(payment.merchant) { return true }
            return !terms.estimated && payment.currency == terms.currency && payment.amount == terms.value
        }
        func rank(_ payment: SubscriptionPayment) -> (Int, Int, Date) {
            let named = subscription.recognizes(payment.merchant) ? 0 : 1
            let priced = payment.amount == terms.value ? 0 : 1
            return (named + priced, distance(payment), payment.date)
        }
        return near.sorted { rank($0) < rank($1) }
    }

    /// How many days from its day a payment of this rule may be: half of what goes from one charge
    /// to the next, so a weekly one doesn't take last week's.
    public static func span(of rule: RepeatRule) -> Int {
        switch rule {
        case .weeks(let count): min(max(count * 7 / 2, 1), reach)
        case .semimonthly: 6
        case .months: reach
        }
    }

    /// What is still to leave in `currency`, to set apart from the budget.
    public static func pending(_ charges: [SubscriptionCharge], in currency: String) -> Decimal {
        charges.filter { $0.isPending && $0.isCounted && $0.currency == currency }.reduce(Decimal(0)) { $0 + $1.amount }
    }
}

/// What a list of charges adds up to, each currency on its own (MO1): the app doesn't ask for
/// exchange rates, so it never makes a figure up.
public struct ChargeTotal: Equatable, Sendable {
    public let currency: String
    public let amount: Decimal
    public let isEstimated: Bool

    /// The main currency first, then the rest by their code.
    public static func of(_ parts: [(currency: String, amount: Decimal, isEstimated: Bool)], main: String) -> [ChargeTotal] {
        Dictionary(grouping: parts, by: \.currency)
            .map { code, list in
                ChargeTotal(currency: code, amount: list.reduce(Decimal(0)) { $0 + $1.amount },
                            isEstimated: list.contains { $0.isEstimated })
            }
            .sorted { ($0.currency == main ? 0 : 1, $0.currency) < ($1.currency == main ? 0 : 1, $1.currency) }
    }
}
