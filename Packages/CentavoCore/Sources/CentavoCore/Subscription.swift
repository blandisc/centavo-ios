import Foundation

/// A subscription or a charge that comes back (SU2, 2026-12-24): what it costs, when it comes and
/// which payments it was. It never writes an expense by itself, unlike a fixed expense: it is paid
/// only when its payment is among the expenses (CF1).
///
/// Kept as JSON text in the synced settings, like `FixedPlan`, and not in the expenses' store: a
/// version of the app that doesn't know them opens the same expenses, untouched.
public struct Subscription: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// The merchants its payments came under, as the expenses keep them.
    public var merchants: [String]
    /// An SF Symbol and a place in the app's palette (IC1).
    public var icon: String
    public var color: Int
    /// What it costs and when it comes, oldest first. A change starts a new one, so the charges
    /// already lived keep the price and the day they had.
    public var terms: [Terms]
    /// Cancelled: nothing comes from this day on. What was paid stays.
    public var until: Date?
    /// What the person said of one charge, by its day (`dueKey`).
    public var marks: [String: Mark]

    public struct Terms: Codable, Hashable, Sendable {
        /// The day these terms begin to rule.
        public var from: Date
        /// As text, so the cents stay exact.
        public var amount: String
        /// ISO code.
        public var currency: String
        /// The amount changes from one charge to the next (the light bill): it is shown with «≈».
        public var estimated: Bool
        public var rule: String?
        /// The first charge.
        public var first: Date
        /// The day of the month asked for, when `first` had to fall earlier («31» in a 30-day month).
        public var day: Int?

        public init(from: Date, amount: Decimal, currency: String, estimated: Bool = false,
                    rule: RepeatRule = .monthly, first: Date, day: Int? = nil) {
            self.from = from
            self.amount = "\(amount)"
            self.currency = currency
            self.estimated = estimated
            self.rule = rule.stored
            self.first = first
            self.day = day
        }

        public var value: Decimal { Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
        public var repeatRule: RepeatRule { RepeatRule(stored: rule) }

        /// Same price, same days: `from` aside.
        public func isSame(as other: Terms) -> Bool {
            var twin = other
            twin.from = from
            return self == twin
        }
    }

    /// The payment a charge was joined to, enough to find it among the expenses.
    public struct PaymentMark: Codable, Hashable, Sendable {
        public var date: Date
        public var amount: String
        public var merchant: String

        public init(_ payment: SubscriptionPayment) {
            date = payment.date
            amount = "\(payment.amount)"
            merchant = payment.merchant
        }

        /// The very moment, or the same merchant and amount that day (its time was edited).
        func isSame(as payment: SubscriptionPayment, calendar: Calendar) -> Bool {
            if abs(payment.date.timeIntervalSince(date)) < 1, payment.merchant == merchant { return true }
            return payment.merchant == merchant && "\(payment.amount)" == amount
                && calendar.isDate(payment.date, inSameDayAs: date)
        }
    }

    public struct Mark: Codable, Hashable, Sendable {
        /// The payment the person said it was.
        public var payment: PaymentMark?
        /// «Este mes no se cobró».
        public var skipped: Bool?
        /// Payments the person said it was not.
        public var rejected: [PaymentMark]?

        public init(payment: PaymentMark? = nil, skipped: Bool? = nil, rejected: [PaymentMark]? = nil) {
            self.payment = payment
            self.skipped = skipped
            self.rejected = rejected
        }

        var isEmpty: Bool { payment == nil && skipped != true && (rejected ?? []).isEmpty }
    }

    public init(id: UUID = UUID(), name: String, merchants: [String] = [], icon: String, color: Int, terms: Terms) {
        self.id = id
        self.name = name
        self.merchants = merchants
        self.icon = icon
        self.color = color
        self.terms = [terms]
        until = nil
        marks = [:]
    }

    /// What rules now.
    public var current: Terms {
        terms.last ?? Terms(from: .distantPast, amount: 0, currency: "MXN", first: .distantPast)
    }

    public func isCancelled(now: Date) -> Bool { until.map { $0 <= now } ?? false }

    // MARK: The saved list

    public static let key = "suscripciones"
    /// The repeated payments the person said are not a subscription (`RepeatedPayment.id`).
    public static let dismissedKey = "suscripcionesDescartadas"

    /// One at a time (`LenientList`): one that doesn't read never empties the rest.
    public static func decode(_ stored: String) -> [Subscription] {
        LenientList.decode(Subscription.self, from: stored).items.filter { !$0.terms.isEmpty }
    }

    public static func encode(_ list: [Subscription], keepingUnreadFrom stored: String = "") -> String {
        LenientList.encode(list, keepingUnreadFrom: stored)
    }

    // MARK: Its days

    /// «2026-12-15»: how a charge is told apart, whatever its hour.
    public static func dueKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Noon: a charge is a day, not an hour, and noon is the same day after a change of time.
    public static func noon(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
    }

    /// The days it comes inside `window`, oldest first, each with the terms that ruled then.
    public func dues(in window: DateInterval, calendar: Calendar = .current) -> [(date: Date, terms: Terms)] {
        var list: [(date: Date, terms: Terms)] = []
        for (index, term) in terms.enumerated() {
            let ends = [index + 1 < terms.count ? terms[index + 1].from : nil, until].compactMap { $0 }.min()
            // A month early: the monthly rule starts on the month after the one it is given.
            let early = calendar.date(byAdding: .day, value: -32, to: window.start) ?? window.start
            let later = RecurringSchedule.dates(rule: term.repeatRule, anchor: term.first, day: term.day,
                                                after: max(term.first, early), through: window.end, calendar: calendar)
            for date in [term.first] + later
            where date >= window.start && date < window.end && date >= term.from && date < (ends ?? .distantFuture) {
                list.append((date, term))
            }
        }
        return list.sorted { $0.date < $1.date }
    }

    /// The next day it comes, today included, within a year and a bit (a yearly one).
    public func nextDue(from now: Date, calendar: Calendar = .current) -> (date: Date, terms: Terms)? {
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .month, value: 13, to: start) else { return nil }
        return dues(in: DateInterval(start: start, end: end), calendar: calendar)
            .first { marks[Self.dueKey($0.date, calendar: calendar)]?.skipped != true }
    }

    // MARK: Changing it

    /// New terms from `now` on. With no charge lived under the ones in force they are simply
    /// corrected; otherwise those keep ruling the charges up to `lastPaid`.
    public mutating func change(to new: Terms, lastPaid: Date?, now: Date, calendar: Calendar = .current) {
        guard !new.isSame(as: current) else { return }
        guard let lastPaid, lastPaid >= current.from else {
            var corrected = new
            // The first ones rule from their own first charge.
            corrected.from = terms.count > 1 ? current.from : min(new.first, new.from)
            terms[terms.count - 1] = corrected
            return
        }
        let today = calendar.startOfDay(for: now)
        let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastPaid)) ?? today
        var next = new
        next.from = max(today, after)
        terms.append(next)
    }

    /// Renamed, its payments are still recognized by the name it had.
    public mutating func rename(to new: String) {
        guard new != name else { return }
        let old = name
        name = new
        // After the change: with its old name still on, it would seem already known.
        remember(old)
    }

    public mutating func remember(_ merchant: String) {
        guard !recognizes(merchant) else { return }
        merchants.append(merchant)
    }

    public func recognizes(_ merchant: String) -> Bool {
        let wanted = Self.merchantKey(merchant)
        return ([name] + merchants).contains { Self.merchantKey($0) == wanted }
    }

    static func merchantKey(_ merchant: String) -> String {
        TextFold.fold(MerchantName.readable(merchant) ?? merchant).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The charge of `due` was `payment`; a merchant new to it is known from now on.
    public mutating func join(_ payment: SubscriptionPayment, to due: Date, calendar: Calendar = .current) {
        edit(due, calendar: calendar) {
            $0.payment = PaymentMark(payment)
            $0.skipped = nil
            $0.rejected?.removeAll { $0.isSame(as: payment, calendar: calendar) }
        }
        remember(payment.merchant)
    }

    /// The charge of `due` was not `payment`.
    public mutating func separate(_ payment: SubscriptionPayment, from due: Date, calendar: Calendar = .current) {
        edit(due, calendar: calendar) {
            $0.payment = nil
            $0.rejected = ($0.rejected ?? []) + [PaymentMark(payment)]
        }
    }

    /// It didn't come that time.
    public mutating func skip(_ due: Date, calendar: Calendar = .current) {
        edit(due, calendar: calendar) { $0.skipped = true; $0.payment = nil }
    }

    /// Nothing comes from today on.
    public mutating func cancel(now: Date, calendar: Calendar = .current) {
        until = calendar.startOfDay(for: now)
    }

    /// It comes again from today on; what fell while it was cancelled was never charged.
    public mutating func resume(now: Date, calendar: Calendar = .current) {
        guard let stopped = until else { return }
        until = nil
        let today = calendar.startOfDay(for: now)
        guard stopped < today else { return }
        for due in dues(in: DateInterval(start: stopped, end: today), calendar: calendar)
        where marks[Self.dueKey(due.date, calendar: calendar)] == nil {
            skip(due.date, calendar: calendar)
        }
    }

    /// Takes back what was said of that charge.
    public mutating func clearMark(_ due: Date, calendar: Calendar = .current) {
        marks[Self.dueKey(due, calendar: calendar)] = nil
    }

    private mutating func edit(_ due: Date, calendar: Calendar, _ change: (inout Mark) -> Void) {
        let key = Self.dueKey(due, calendar: calendar)
        var mark = marks[key] ?? Mark()
        change(&mark)
        marks[key] = mark.isEmpty ? nil : mark
    }
}

/// An expense as the subscriptions see it.
public struct SubscriptionPayment: Hashable, Sendable {
    /// Its place in the list it came from, to find the expense again.
    public let index: Int
    public let date: Date
    public let amount: Decimal
    /// ISO code.
    public let currency: String
    public let merchant: String
    /// Filed under «Suscripciones».
    public let isSubscription: Bool

    public init(index: Int, date: Date, amount: Decimal, currency: String, merchant: String, isSubscription: Bool = false) {
        self.index = index
        self.date = date
        self.amount = amount
        self.currency = currency
        self.merchant = merchant
        self.isSubscription = isSubscription
    }
}
