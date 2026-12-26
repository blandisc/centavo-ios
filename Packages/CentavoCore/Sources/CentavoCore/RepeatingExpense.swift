import Foundation

/// How the next charges of what repeats get written down (RE1, 2026-12-24): the one question asked,
/// instead of having to know whether it is «fixed» or «a subscription».
public enum HowNoted: String, Codable, Hashable, Sendable, CaseIterable {
    /// «Cuando llegue mi pago»: the app waits for the payment and recognizes it (`Subscription`).
    case payment
    /// «Solo»: the app writes the expense down on its day (a fixed expense).
    case alone
}

extension Subscription {
    /// What a payment already written down becomes when it is said to repeat.
    ///
    /// - `due`: the charge it paid, when it isn't the one of its own day.
    /// - `day`: the day of the month asked for, when it isn't the payment's own («31»).
    /// - `earlier`: older payments to join too: the ones `earlier(than:…)` found, only once the
    ///   person said so, or the ones the app itself wrote down, to keep them as its history.
    /// - `payments`: every payment around, to tell which past charges have one.
    /// - `handled`: up to here its charges were already dealt with some other way.
    ///
    /// A past charge with no payment like it is never asked about, except a recent one: marked from
    /// an expense of March, it asked for each month since.
    ///
    /// `id`: of what already repeats, or its own payments look like another's.
    public static func marking(_ payment: SubscriptionPayment, as id: UUID? = nil, name: String, icon: String, color: Int,
                               rule: RepeatRule, due: Date? = nil, day: Int? = nil, counts: Bool = true,
                               earlier: [Earlier] = [],
                               payments: [SubscriptionPayment] = [], handled: Date? = nil, now: Date,
                               calendar: Calendar = .current) -> Subscription {
        let own = due ?? dueDay(of: payment.date, rule: rule, calendar: calendar)
        let first = earlier.map(\.due).min() ?? own
        let asked = rule.kind == .months ? (day ?? calendar.component(.day, from: payment.date)) : nil
        let terms = Terms(from: calendar.startOfDay(for: first), amount: payment.amount, currency: payment.currency,
                          estimated: changesOften(earlier.map(\.payment.amount) + [payment.amount]), rule: rule,
                          first: first, day: asked, calendar: calendar)
        var made = Subscription(name: name, icon: icon, color: color, terms: terms)
        if let id { made.id = id }
        made.counts = counts ? nil : false
        made.join(payment, to: own, calendar: calendar)
        for one in earlier { made.join(one.payment, to: one.due, calendar: calendar) }

        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(now, first))) ?? now
        let lived = DateInterval(start: calendar.startOfDay(for: first), end: end)
        let recent = calendar.date(byAdding: .day, value: -SubscriptionCharges.reach, to: calendar.startOfDay(for: now)) ?? now
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        for charge in SubscriptionCharges.resolve([made], payments: payments, covering: everything, in: lived, now: now,
                                                  calendar: calendar)
        where charge.state == .ask([]) {
            // By day: what was dealt with was at 9:00, and a charge is a noon.
            let day = calendar.startOfDay(for: charge.due)
            if day < recent || handled.map({ day <= $0 }) == true { made.skip(charge.due, calendar: calendar) }
        }
        return made
    }

    /// An older payment and the charge it was.
    public struct Earlier: Hashable, Sendable {
        public let due: Date
        public let payment: SubscriptionPayment

        public init(due: Date, payment: SubscriptionPayment) {
            self.due = due
            self.payment = payment
        }
    }

    /// The payments before `payment` that look like the same charge, one per time it came, oldest
    /// first. It walks back and stops at the first time there is none, or more than one and no way
    /// to tell which: a shop paid at every other day is not a charge that repeats.
    public static func earlier(than payment: SubscriptionPayment, rule: RepeatRule, day: Int? = nil,
                               among payments: [SubscriptionPayment], calendar: Calendar = .current) -> [Earlier] {
        let shop = merchantKey(payment.merchant)
        let own = dueDay(of: payment.date, rule: rule, calendar: calendar)
        var left = payments.filter {
            $0.amount > 0 && !$0.isFixed && $0.currency == payment.currency && $0.date < payment.date
                && $0.index != payment.index && merchantKey($0.merchant) == shop
        }
        let span = SubscriptionCharges.span(of: rule)
        func distance(_ date: Date, _ due: Date) -> Int {
            abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: date)).day ?? .max)
        }
        var found: [Earlier] = []
        for step in 1...maxEarlier {
            guard let due = dueDay(steps: step, before: own, rule: rule, day: day, calendar: calendar) else { break }
            let near = left.filter { distance($0.date, due) <= span }
            let same = near.filter { $0.amount == payment.amount }
            let pick = same.min { distance($0.date, due) < distance($1.date, due) } ?? (near.count == 1 ? near.first : nil)
            guard let pick else { break }
            found.append(Earlier(due: due, payment: pick))
            left.removeAll { $0.date >= pick.date }
        }
        return found.reversed()
    }

    /// Three years of a monthly one: nobody reads further back.
    static let maxEarlier = 36

    /// The day a payment's charge falls on: its own, or for a quincena the closest payday.
    public static func dueDay(of date: Date, rule: RepeatRule, calendar: Calendar = .current) -> Date {
        guard rule.kind == .semimonthly else { return noon(of: date, calendar: calendar) }
        let days = [-1, 0].flatMap { paydays(monthsFrom: date, $0, calendar: calendar) }
        return days.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) } ?? noon(of: date, calendar: calendar)
    }

    /// The charge closest to `date` of what repeats from `anchor`: an expense whose day was changed
    /// still paid the one that was due.
    public static func dueDay(near date: Date, rule: RepeatRule, anchor: Date, day: Int? = nil,
                              calendar: Calendar = .current) -> Date {
        let from = noon(of: anchor, calendar: calendar)
        var near: [Date] = []
        switch rule {
        case .semimonthly:
            return dueDay(of: date, rule: rule, calendar: calendar)
        case .weeks(let count):
            let every = 7 * max(count, 1)
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: date)).day ?? 0
            near = (-1...1).compactMap { calendar.date(byAdding: .day, value: (days / every + $0) * every, to: from) }
        case .months(let count):
            guard let start = calendar.dateInterval(of: .month, for: from)?.start,
                  let month = calendar.dateInterval(of: .month, for: date)?.start else { break }
            let every = max(count, 1), wanted = day ?? calendar.component(.day, from: from)
            let months = calendar.dateComponents([.month], from: start, to: month).month ?? 0
            near = (-1...1).compactMap { step in
                guard let one = calendar.date(byAdding: .month, value: (months / every + step) * every, to: start),
                      let length = calendar.range(of: .day, in: .month, for: one)?.count else { return nil }
                return calendar.date(byAdding: .day, value: min(wanted, length) - 1, to: one).map { noon(of: $0, calendar: calendar) }
            }
        }
        let own = noon(of: date, calendar: calendar)
        return near.min { abs($0.timeIntervalSince(own)) < abs($1.timeIntervalSince(own)) } ?? own
    }

    /// The charge that came `steps` times before the one of `due`.
    private static func dueDay(steps: Int, before due: Date, rule: RepeatRule, day: Int?, calendar: Calendar) -> Date? {
        switch rule {
        case .weeks(let count):
            return calendar.date(byAdding: .day, value: -7 * count * steps, to: due)
        case .months(let count):
            guard let start = calendar.dateInterval(of: .month, for: due)?.start,
                  let month = calendar.date(byAdding: .month, value: -count * steps, to: start),
                  let length = calendar.range(of: .day, in: .month, for: month)?.count else { return nil }
            let wanted = min(day ?? calendar.component(.day, from: due), length)
            return calendar.date(byAdding: .day, value: wanted - 1, to: month).map { noon(of: $0, calendar: calendar) }
        case .semimonthly:
            let back = (0...(steps / 2 + 1)).reversed().flatMap { paydays(monthsFrom: due, -$0, calendar: calendar) }
            let before = back.filter { $0 < calendar.startOfDay(for: due) }
            return before.count >= steps ? before[before.count - steps] : nil
        }
    }

    /// The 15th and the last day of a month, at noon.
    private static func paydays(monthsFrom date: Date, _ offset: Int, calendar: Calendar) -> [Date] {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let month = calendar.date(byAdding: .month, value: offset, to: start),
              let length = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        return [15, length].compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
            .map { noon(of: $0, calendar: calendar) }
    }

    /// The light bill moves each time; a price that went up once is still a price.
    private static func changesOften(_ amounts: [Decimal]) -> Bool {
        zip(amounts, amounts.dropFirst()).filter { $0 != $1 }.count > 1
    }
}

/// A charge the app wrote down by itself and its real payment, both among the expenses (RE1,
/// 2026-12-24): «La renta se anotó sola y además llegó de Wallet».
public struct DoubledCharge: Hashable, Identifiable, Sendable {
    /// One row, as far as this needs to know it.
    public struct Row: Hashable, Sendable {
        public let index: Int
        public let date: Date
        public let amount: Decimal
        public let currency: String
        public let merchant: String

        public init(index: Int, date: Date, amount: Decimal, currency: String, merchant: String) {
            self.index = index
            self.date = date
            self.amount = amount
            self.currency = currency
            self.merchant = merchant
        }
    }

    /// The one the app wrote down, and the id of the fixed expense it copies.
    public let copy: Row
    public let of: String
    /// The one that came from Wallet.
    public let payment: Row

    /// What «Son dos pagos» remembers: this shop and this charge, so it isn't asked each month.
    public var id: String { "doble|\(of)|\(Subscription.merchantKey(payment.merchant))" }

    /// Days between both: the bank may charge before or after the day said.
    static let reach = 5
    /// With another name only the exact amount tells, and closer.
    static let reachUnnamed = 3
    /// How much the amount may differ under the same name (the light bill).
    static let drift: Decimal = 0.2

    /// The newest first, each payment and each copy once, and one per charge that repeats: the next
    /// is asked once this one is answered.
    public static func find(copies: [(row: Row, of: String)], payments: [Row], dismissed: Set<String>,
                            calendar: Calendar = .current) -> [DoubledCharge] {
        var used = Set<Int>()
        var found: [DoubledCharge] = []
        for copy in copies.sorted(by: { ($0.row.date, $0.row.index) > ($1.row.date, $1.row.index) }) where copy.row.amount > 0 {
            func days(_ payment: Row) -> Int {
                abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: copy.row.date),
                                            to: calendar.startOfDay(for: payment.date)).day ?? .max)
            }
            let likely = payments.filter { payment in
                guard !used.contains(payment.index), payment.currency == copy.row.currency, payment.amount > 0 else { return false }
                if Subscription.merchantKey(payment.merchant) == Subscription.merchantKey(copy.row.merchant) {
                    return days(payment) <= reach && abs(payment.amount - copy.row.amount) <= copy.row.amount * drift
                }
                return days(payment) <= reachUnnamed && payment.amount == copy.row.amount
            }
            guard let closest = likely.min(by: { (days($0), $0.index) < (days($1), $1.index) }) else { continue }
            let one = DoubledCharge(copy: copy.row, of: copy.of, payment: closest)
            guard !dismissed.contains(one.id), !found.contains(where: { $0.id == one.id }) else { continue }
            used.insert(closest.index)
            found.append(one)
        }
        return found
    }
}

extension RecurringSchedule {
    /// The next `count` charges after `now` of something that repeats from `anchor`: what the
    /// expense sheet draws. `after`: the last one already dealt with, when it isn't the last to come.
    public static func upcoming(_ count: Int, rule: RepeatRule, anchor: Date, day: Int? = nil, after: Date? = nil,
                                now: Date, calendar: Calendar = .current) -> [Date] {
        let last = lastCharge(rule: rule, anchor: anchor, day: day, through: now, calendar: calendar)
        let from = max(last, after ?? last)
        // Far enough for the slowest rule there is, every 12 months.
        guard let horizon = calendar.date(byAdding: .month, value: 12 * count + 1, to: max(from, now)) else { return [] }
        return Array(dates(rule: rule, anchor: anchor, day: day, after: from, through: horizon, calendar: calendar)
            .filter { $0 > now }.prefix(count))
    }
}
