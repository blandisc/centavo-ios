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
    public var untilDay: SavedDay?
    /// What the person said of one charge, by its day (`dueKey`).
    public var marks: [String: Mark]
    /// When it was last changed, and last cancelled or resumed: between two phones the newest of
    /// each stays (`SubscriptionMerge`).
    public var changed: Date?
    public var settled: Date?
    /// Deleted: kept, never shown, so the other phone doesn't bring it back.
    public var deleted: Bool?
    /// `false`: marked from an expense that doesn't count (work pays it back), so nothing is set
    /// apart for it. `nil` is the usual one.
    public var counts: Bool?
    /// Which of its ways the person chose, and when (2026-12-25, `docs/una-decision-por-cobro.md`). Both ways read it
    /// from here: kept apart, one on the expense and one in this list, each picked its own winner between two phones,
    /// and a charge ended with none or with both. `nil`: from before this, `deleted` says it.
    public var way: Way?
    public var chosen: Date?

    public enum Way: String, Codable, Hashable, Sendable {
        /// It waits for its payment.
        case payment
        /// The app writes it down on its day.
        case alone
        /// It no longer repeats.
        case none
    }

    public struct Terms: Codable, Hashable, Sendable {
        /// The day these terms begin to rule.
        public var fromDay: SavedDay
        /// As text, so the cents stay exact.
        public var amount: String
        /// ISO code.
        public var currency: String
        /// The amount changes from one charge to the next (the light bill): it is shown with «≈».
        public var estimated: Bool
        public var rule: String?
        /// The first charge.
        public var firstDay: SavedDay
        /// The day of the month asked for, when `first` had to fall earlier («31» in a 30-day month).
        public var day: Int?

        public init(from: Date, amount: Decimal, currency: String, estimated: Bool = false,
                    rule: RepeatRule = .monthly, first: Date, day: Int? = nil, calendar: Calendar = .current) {
            fromDay = SavedDay(from, calendar: calendar)
            self.amount = "\(amount)"
            self.currency = currency
            self.estimated = estimated
            self.rule = rule.stored
            firstDay = SavedDay(first, calendar: calendar)
            self.day = day
        }

        public var value: Decimal { Decimal(string: amount, locale: Locale(identifier: "en_US_POSIX")) ?? 0 }
        public var repeatRule: RepeatRule { RepeatRule(stored: rule) }
        /// The first charge, at noon.
        public var first: Date { firstDay.noon() ?? .distantPast }

        /// Same price, same days: `from` aside.
        public func isSame(as other: Terms) -> Bool {
            var twin = other
            twin.fromDay = fromDay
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
            // One of the two may have been edited since: the shop or the amount, not both.
            let sameShop = payment.merchant == merchant, sameAmount = "\(payment.amount)" == amount
            if abs(payment.date.timeIntervalSince(date)) < 1, sameShop || sameAmount { return true }
            return sameShop && sameAmount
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
        untilDay = nil
        marks = [:]
    }

    /// One written by a newer version (a repetition this one doesn't know) or damaged (no price)
    /// doesn't read: `LenientList` keeps it as it was, instead of saving it changed.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        merchants = try values.decode([String].self, forKey: .merchants)
        icon = try values.decode(String.self, forKey: .icon)
        color = try values.decode(Int.self, forKey: .color)
        terms = try values.decode([Terms].self, forKey: .terms)
        untilDay = try values.decodeIfPresent(SavedDay.self, forKey: .untilDay)
        marks = try values.decode([String: Mark].self, forKey: .marks)
        changed = try values.decodeIfPresent(Date.self, forKey: .changed)
        settled = try values.decodeIfPresent(Date.self, forKey: .settled)
        deleted = try values.decodeIfPresent(Bool.self, forKey: .deleted)
        counts = try values.decodeIfPresent(Bool.self, forKey: .counts)
        way = try values.decodeIfPresent(Way.self, forKey: .way)
        chosen = try values.decodeIfPresent(Date.self, forKey: .chosen)
        guard !terms.isEmpty, terms.allSatisfy({ $0.repeatRule.stored == $0.rule }) else {
            throw DecodingError.dataCorruptedError(forKey: .terms, in: values, debugDescription: "No terms this version knows")
        }
    }

    public var until: Date? { untilDay?.start() }

    /// Whether it waits for its payment.
    public var isWaiting: Bool { way.map { $0 == .payment } ?? (deleted != true) }

    /// With the same date, a version from before `way` keeps the text without it, and this one put it back, forever.
    /// A thousandth more and it keeps this one, which still loses to anything corrected (2026-12-25).
    static let hair: TimeInterval = 0.001

    /// What the person chose. Always after the last choice known here, whatever the clock. A version from before this
    /// reads `deleted`, which is for good there: it is never taken back, only not listened to.
    public mutating func choose(_ way: Way, now: Date) {
        self.way = way
        chosen = max(now, (chosen ?? .distantPast).addingTimeInterval(1))
        changed = (changed ?? Date(timeIntervalSinceReferenceDate: 0)).addingTimeInterval(Self.hair)
        if way != .payment { deleted = true }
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
        everyone(stored).filter(\.isWaiting)
    }

    /// The symbol and color picked for the ones that no longer wait, by id: written down by the app
    /// under that same id, they still look like themselves.
    public static func looks(_ stored: String) -> [String: (icon: String, color: Int)] {
        // One noted only for its choice (`icon` empty) keeps looking as its expense does.
        everyone(stored).filter { !$0.isWaiting && !$0.icon.isEmpty }.sorted { $0.changed ?? .distantPast < $1.changed ?? .distantPast }
            .reduce(into: [:]) { $0[$1.id.uuidString] = ($1.icon, $1.color) }
    }

    /// The ones that no longer wait too.
    public static func everyone(_ stored: String) -> [Subscription] {
        LenientList.decode(Subscription.self, from: stored).items
    }

    public static func encode(_ list: [Subscription], keepingUnreadFrom stored: String = "") -> String {
        let ids = Set(list.map(\.id))
        let gone = everyone(stored).filter { !$0.isWaiting && !ids.contains($0.id) }
        return LenientList.encode(list.filter(\.isWaiting) + (gone + list.filter { !$0.isWaiting }),
                                  keepingUnreadFrom: stored)
    }

    /// Dates what `old` went through to become this. Never before its last date, whatever the clock.
    public mutating func stamp(since old: Subscription?, now: Date) {
        // Another way is no other price nor name: told by its own date, it doesn't win over a correction.
        var twin = self
        (twin.way, twin.chosen, twin.deleted, twin.changed) = (old?.way, old?.chosen, old?.deleted, old?.changed)
        guard twin != old || (way == nil && self != old) else { return }
        let moment = max(now, (old?.changed ?? .distantPast).addingTimeInterval(1))
        changed = moment
        if let old, old.untilDay != untilDay { settled = max(now, (old.settled ?? .distantPast).addingTimeInterval(1)) }
    }

    /// Only what tells the other phone it is gone.
    public mutating func delete() {
        deleted = true
        marks = [:]
    }

    // MARK: Its days

    /// «2026-12-15»: how a charge is told apart, whatever its hour.
    public static func dueKey(_ date: Date, calendar: Calendar = .current) -> String {
        SavedDay(date, calendar: calendar).text
    }

    /// Noon: a charge is a day, not an hour, and noon is the same day after a change of time.
    public static func noon(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
    }

    /// The days it comes inside `window`, oldest first, each with the terms that ruled then. One
    /// that was paid stays, even when it was cancelled that same day or before it.
    public func dues(in window: DateInterval, calendar: Calendar = .current) -> [(date: Date, terms: Terms)] {
        var list: [(date: Date, terms: Terms)] = []
        for (index, term) in terms.enumerated() {
            guard let first = term.firstDay.noon(in: calendar) else { continue }
            let from = term.fromDay.start(in: calendar)
            let ends = index + 1 < terms.count ? terms[index + 1].fromDay.start(in: calendar) : .distantFuture
            let stop = untilDay?.start(in: calendar) ?? .distantFuture
            // A month early: the monthly rule starts on the month after the one it is given.
            let early = calendar.date(byAdding: .day, value: -32, to: window.start) ?? window.start
            let later = RecurringSchedule.dates(rule: term.repeatRule, anchor: first, day: term.day,
                                                after: max(first, early), through: window.end, calendar: calendar)
            for date in [first] + later where date >= window.start && date < window.end && date >= from && date < ends {
                let isPaid = marks[Self.dueKey(date, calendar: calendar)]?.payment != nil
                if date < stop || isPaid { list.append((date, term)) }
            }
        }
        return list.sorted { $0.date < $1.date }
    }

    /// The next day it comes, today included, within a year and a bit (a yearly one).
    public func nextDue(from now: Date, calendar: Calendar = .current) -> (date: Date, terms: Terms)? {
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .month, value: 13, to: start) else { return nil }
        let stop = untilDay?.start(in: calendar) ?? .distantFuture
        return dues(in: DateInterval(start: start, end: end), calendar: calendar)
            .first { $0.date < stop && marks[Self.dueKey($0.date, calendar: calendar)]?.skipped != true }
    }

    // MARK: Changing it

    /// New terms from `now` on. With no charge lived under the ones in force they are simply
    /// corrected; otherwise those keep ruling the charges up to `lastPaid`.
    public mutating func change(to new: Terms, lastPaid: Date?, now: Date, calendar: Calendar = .current) {
        guard !new.isSame(as: current) else { return }
        guard let lastPaid, lastPaid >= current.fromDay.start(in: calendar) else {
            var corrected = new
            // The first ones rule from their own first charge.
            corrected.fromDay = terms.count > 1 ? current.fromDay : min(new.firstDay, new.fromDay)
            terms[terms.count - 1] = corrected
            return
        }
        let today = calendar.startOfDay(for: now)
        let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastPaid)) ?? today
        var next = new
        next.fromDay = SavedDay(max(today, after), calendar: calendar)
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

    /// Nothing comes from today on. `paid`: its charges with their payment, so the ones already paid
    /// for today or later stay joined.
    public mutating func cancel(now: Date, paid: [SubscriptionCharge] = [], calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        for charge in paid where charge.due >= today {
            if let payment = charge.payment { join(payment, to: charge.due, calendar: calendar) }
        }
        untilDay = SavedDay(now, calendar: calendar)
        // Said after the other iPhone chose «Solo», it is what was said last (2026-12-26).
        choose(.payment, now: now)
    }

    /// It comes again from today on; what fell while it was cancelled was never charged.
    public mutating func resume(now: Date, calendar: Calendar = .current) {
        guard let stopped = untilDay?.start(in: calendar) else { return }
        untilDay = nil
        choose(.payment, now: now)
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
    /// Written down by the app, or the one it copies. It is a subscription's only when it was said
    /// so (`Mark`): never recognized by itself, or it would hide a charge still to come.
    public let isFixed: Bool
    /// The id of what it is a charge of, if the app wrote it down or keeps it as one.
    public let series: String?
    /// That one is a charge of its own, going on or stopped: what it wrote never pays another's, however alike.
    public let isKept: Bool

    public init(index: Int, date: Date, amount: Decimal, currency: String, merchant: String, isSubscription: Bool = false,
                isFixed: Bool = false, series: String? = nil, isKept: Bool = false) {
        self.index = index
        self.date = date
        self.amount = amount
        self.currency = currency
        self.merchant = merchant
        self.isSubscription = isSubscription
        self.isFixed = isFixed
        self.series = series
        self.isKept = isKept
    }
}
