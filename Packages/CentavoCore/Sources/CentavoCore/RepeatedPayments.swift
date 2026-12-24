import Foundation

/// Payments already written down that look like a subscription: the same merchant, once a month.
/// Only offered; nothing is joined until the person says so (DU1).
public struct RepeatedPayment: Hashable, Identifiable, Sendable {
    /// Merchant and amount: what «No se repite» remembers.
    public let id: String
    public let name: String
    /// The last one's.
    public let amount: Decimal
    public let currency: String
    /// Not the same amount every time.
    public let isEstimated: Bool
    /// Oldest first.
    public let payments: [SubscriptionPayment]

    /// Between one and the next of a monthly charge: February, a weekend or a late notice.
    static let gap = 26...35
    /// The last one may be this old and still be alive.
    static let alive = 40
    /// How much a changing amount (priced in dollars) may move from its last one.
    static let drift: Decimal = 0.2

    /// The ones to offer, the most expensive first. `payments` leaves out what is already a charge
    /// of a subscription or of a fixed expense.
    public static func find(in payments: [SubscriptionPayment], subscriptions: [Subscription],
                            dismissed: Set<String>, now: Date, calendar: Calendar = .current) -> [RepeatedPayment] {
        let shops = Dictionary(grouping: payments.filter { $0.amount > 0 && !$0.isFixed && $0.date <= now }) {
            Subscription.merchantKey($0.merchant) + "|" + $0.currency
        }
        var found: [RepeatedPayment] = []
        for (shop, all) in shops {
            guard let sample = all.first, sample.merchant != "Sin comercio" else { continue }
            var left = all.sorted { $0.date < $1.date }
            for (amount, same) in Dictionary(grouping: left, by: \.amount) {
                let run = same.sorted { $0.date < $1.date }
                guard isMonthly(run, now: now, calendar: calendar) else { continue }
                left.removeAll { $0.amount == amount }
                found.append(make(run, id: "\(shop)|\(amount)", isEstimated: false))
            }
            // The price moves a little each month: only for what is already filed as a subscription.
            if let last = left.last, left.allSatisfy(\.isSubscription), isMonthly(left, now: now, calendar: calendar),
               left.allSatisfy({ abs($0.amount - last.amount) <= last.amount * drift }) {
                found.append(make(left, id: "\(shop)|≈", isEstimated: true))
            }
        }
        return found.filter { one in
            !dismissed.contains(one.id) && !subscriptions.contains { subscription in
                subscription.recognizes(one.payments[0].merchant) && subscription.current.currency == one.currency
                    && (one.isEstimated || subscription.current.estimated || subscription.current.value == one.amount)
            }
        }
        .sorted { ($1.amount, $0.id) < ($0.amount, $1.id) }
    }

    /// Three in a row, or two of what is filed as a subscription, a month apart and still coming.
    private static func isMonthly(_ run: [SubscriptionPayment], now: Date, calendar: Calendar) -> Bool {
        guard let last = run.last, run.count >= (run.allSatisfy(\.isSubscription) ? 2 : 3) else { return false }
        func days(_ from: Date, _ to: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
        }
        return days(last.date, now) <= alive && zip(run, run.dropFirst()).allSatisfy { gap.contains(days($0.date, $1.date)) }
    }

    private static func make(_ run: [SubscriptionPayment], id: String, isEstimated: Bool) -> RepeatedPayment {
        let last = run[run.count - 1]
        return RepeatedPayment(id: id, name: MerchantName.readable(last.merchant) ?? last.merchant, amount: last.amount,
                               currency: last.currency, isEstimated: isEstimated, payments: run)
    }

    /// The day it usually comes: the most repeated one, the latest on a tie.
    public func usualDay(calendar: Calendar = .current) -> Int {
        let days = payments.map { calendar.component(.day, from: $0.date) }
        var best = days.last ?? 1
        for day in days.reversed() where days.filter({ $0 == day }).count > days.filter({ $0 == best }).count { best = day }
        return best
    }

    /// The subscription it becomes, its payments already joined, one to each month.
    public func subscription(name: String? = nil, icon: String, color: Int,
                             calendar: Calendar = .current) -> Subscription {
        let day = usualDay(calendar: calendar)
        let opening = payments[0].date
        // The month whose usual day is the closest to the first payment.
        let months = [-1, 0, 1].compactMap { offset -> Date? in
            guard let month = calendar.date(byAdding: .month, value: offset, to: MonthNavigator.bounds(of: opening, calendar: calendar).start),
                  let length = calendar.range(of: .day, in: .month, for: month)?.count,
                  let date = calendar.date(byAdding: .day, value: min(day, length) - 1, to: month) else { return nil }
            return Subscription.noon(of: date, calendar: calendar)
        }
        let first = months.min { abs($0.timeIntervalSince(opening)) < abs($1.timeIntervalSince(opening)) }
            ?? Subscription.noon(of: opening, calendar: calendar)
        let terms = Subscription.Terms(from: calendar.startOfDay(for: first), amount: amount, currency: currency,
                                       estimated: isEstimated, first: first, day: day, calendar: calendar)
        var made = Subscription(name: name ?? self.name, icon: icon, color: color, terms: terms)
        let end = calendar.date(byAdding: .day, value: 20, to: payments[payments.count - 1].date) ?? opening
        var days = made.dues(in: DateInterval(start: calendar.startOfDay(for: first), end: max(end, first)), calendar: calendar).map(\.date)
        for payment in payments {
            guard let nearest = days.min(by: { abs($0.timeIntervalSince(payment.date)) < abs($1.timeIntervalSince(payment.date)) })
            else { break }
            made.join(payment, to: nearest, calendar: calendar)
            days.removeAll { $0 == nearest }
        }
        return made
    }
}
