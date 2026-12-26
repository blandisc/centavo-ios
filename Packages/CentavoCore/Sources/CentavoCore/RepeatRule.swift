import Foundation

/// How often a fixed expense comes back. The day it comes on is the first charge's own:
/// «cada semana» from a Monday is every Monday, «cada mes» from the 5th is every 5th.
public enum RepeatRule: Equatable, Hashable, Sendable {
    /// Every `n` weeks, on the first charge's weekday.
    case weeks(Int)
    /// The 15th and the last day of every month, like a Mexican pay period.
    case semimonthly
    /// Every `n` months, on the first charge's day (the last one in a shorter month).
    case months(Int)

    public static let monthly = RepeatRule.months(1)

    /// The kinds offered, for a picker; `weeks` and `months` take their count apart.
    public enum Kind: String, CaseIterable, Sendable {
        case weeks, semimonthly, months
    }

    public var kind: Kind {
        switch self {
        case .weeks: .weeks
        case .semimonthly: .semimonthly
        case .months: .months
        }
    }

    /// 1 for «every», 2 for «every other»…; always 1 for the 15th-and-last.
    public var count: Int {
        switch self {
        case .weeks(let n), .months(let n): n
        case .semimonthly: 1
        }
    }

    public init(kind: Kind, count: Int) {
        let n = min(max(count, 1), 12)
        switch kind {
        case .weeks: self = .weeks(n)
        case .semimonthly: self = .semimonthly
        case .months: self = .months(n)
        }
    }

    /// As saved on the expense. Monthly is `nil`: every fixed expense from before this existed
    /// was monthly, and stays so without touching it.
    public var stored: String? {
        switch self {
        case .months(1): nil
        case .weeks(let n): "semanas:\(n)"
        case .semimonthly: "quincena"
        case .months(let n): "meses:\(n)"
        }
    }

    /// Anything unreadable is the old meaning: monthly.
    public init(stored: String?) {
        let parts = (stored ?? "").split(separator: ":").map(String.init)
        let n = parts.count == 2 ? Int(parts[1]) ?? 1 : 1
        switch parts.first {
        case "semanas": self = .weeks(min(max(n, 1), 12))
        case "quincena": self = .semimonthly
        case "meses": self = .months(min(max(n, 1), 12))
        default: self = .monthly
        }
    }

    /// «cada lunes», «cada 2 semanas, en lunes», «cada quincena (15 y último)», «cada mes, el
    /// día 5», «cada 2 meses, el día 5», «cada mes, el último día» (the 31st).
    public func describe(anchor: Date, day: Int? = nil, calendar: Calendar = .current) -> String {
        switch self {
        case .weeks(let n):
            let weekday = Self.weekday((calendar.component(.weekday, from: anchor) - 1) % 7)
            if n == 1 {
                return String(localized: "cada \(weekday)", bundle: .main,
                              comment: "Cómo se repite un gasto fijo; el día de la semana («cada lunes»)")
            }
            return String(localized: "cada \(n) semanas, en \(weekday)", bundle: .main,
                          comment: "Cómo se repite un gasto fijo; cada cuántas semanas y el día («cada 2 semanas, en lunes»)")
        case .semimonthly:
            return String(localized: "cada quincena (15 y último)", bundle: .main,
                          comment: "Cómo se repite un gasto fijo: los días 15 y último de cada mes")
        case .months(let n):
            let onDay = day ?? calendar.component(.day, from: anchor)
            if n == 12 { return Self.describeYearly(anchor: anchor, day: onDay, calendar: calendar) }
            // The 31st is the last day of every month: a shorter one charges on its own last
            // day (`dueDates`), so it is named that way, not «el día 31» (2026-11-19).
            if onDay >= Self.lastDayOfMonth { return Self.describeLastDay(every: n) }
            if n == 1 {
                return String(localized: "cada mes, el día \(onDay)", bundle: .main,
                              comment: "Cómo se repite un gasto fijo; el día del mes («cada mes, el día 5»)")
            }
            return String(localized: "cada \(n) meses, el día \(onDay)", bundle: .main,
                          comment: "Cómo se repite un gasto fijo; cada cuántos meses y el día del mes")
        }
    }

    /// The day of the month that is always the last one, because shorter months clamp to theirs.
    public static let lastDayOfMonth = 31

    /// «cada mes, el último día», «cada 2 meses, el último día del mes».
    static func describeLastDay(every n: Int) -> String {
        if n == 1 {
            return String(localized: "cada mes, el último día", bundle: .main,
                          comment: "Cómo se repite un gasto fijo el día 31, que en los meses más cortos es su último día")
        }
        return String(localized: "cada \(n) meses, el último día del mes", bundle: .main,
                      comment: "Cómo se repite un gasto fijo cada cuántos meses el día 31, que en los meses más cortos es su último día")
    }

    /// «cada 24 de diciembre»: once a year, the date says it all («cada 12 meses, el día 24» made
    /// the person work out the month).
    static func describeYearly(anchor: Date, day: Int, calendar: Calendar) -> String {
        let format = Date.FormatStyle(locale: .current, calendar: calendar, timeZone: calendar.timeZone)
        // Asked for the 31st in a shorter month: its last day, whichever it is that year.
        if let days = calendar.range(of: .day, in: .month, for: anchor)?.count, day > days {
            return String(localized: "cada año, el último día de \(anchor.formatted(format.month(.wide)))", bundle: .main,
                          comment: "Cómo se repite un gasto fijo una vez al año, el último día de un mes («febrero»)")
        }
        return String(localized: "cada \(anchor.formatted(format.day().month(.wide)))", bundle: .main,
                      comment: "Cómo se repite un gasto fijo; el día de la semana («cada lunes») o la fecha («cada 24 de diciembre»)")
    }

    /// The day of the week inside «cada lunes»: 0 is Sunday, as `Calendar` counts from 1.
    static func weekday(_ index: Int) -> String {
        switch index {
        case 0: String(localized: "domingo", bundle: .main, comment: "Día de la semana dentro de «cada domingo»")
        case 1: String(localized: "lunes", bundle: .main, comment: "Día de la semana dentro de «cada lunes»")
        case 2: String(localized: "martes", bundle: .main, comment: "Día de la semana dentro de «cada martes»")
        case 3: String(localized: "miércoles", bundle: .main, comment: "Día de la semana dentro de «cada miércoles»")
        case 4: String(localized: "jueves", bundle: .main, comment: "Día de la semana dentro de «cada jueves»")
        case 5: String(localized: "viernes", bundle: .main, comment: "Día de la semana dentro de «cada viernes»")
        default: String(localized: "sábado", bundle: .main, comment: "Día de la semana dentro de «cada sábado»")
        }
    }
}

extension RecurringSchedule {
    /// The charges of `rule` after `after` and no later than `through`, oldest first.
    ///
    /// Monthly keeps exactly the behavior it always had (`dueDates`). The others count from
    /// the first charge (`anchor`) and keep its time of day.
    public static func dates(rule: RepeatRule, anchor: Date, day: Int? = nil, after: Date,
                             through: Date, calendar: Calendar = .current) -> [Date] {
        charges(rule: rule, anchor: anchor, day: day, after: after, through: through, calendar: calendar)
            .filter { !readsADayEarly(after, for: $0, anchor: anchor, calendar: calendar) }
    }

    /// Whether `last` is the very charge `due`, written down farther east: one of the 1st at 00:30 in
    /// Mexico City reads as the 30th at 22:30 from Los Angeles, and the 1st came again (2026-12-25).
    /// Only a charge the app wrote: on the minute, at the anchor's minute, a day before to the hour,
    /// and late in its day, where a trip west leaves it. Anything else is a charge still to come, and
    /// taking one for the other would lose it: a morning one may come twice after a trip, which is
    /// seen and deleted. A day changed by hand leaves its last charge a second off (`setRepeats`).
    private static func readsADayEarly(_ last: Date, for due: Date, anchor: Date, calendar: Calendar) -> Bool {
        guard last != anchor, abs(due.timeIntervalSince(last) - 24 * 60 * 60) <= 60 * 60 else { return false }
        let time = calendar.dateComponents([.hour, .minute, .second], from: last)
        return time.second == 0 && time.minute == calendar.component(.minute, from: anchor) && (time.hour ?? 0) >= 12
    }

    private static func charges(rule: RepeatRule, anchor: Date, day: Int?, after: Date,
                                through: Date, calendar: Calendar) -> [Date] {
        // A charge already logged reads an hour or two later after a daylight-saving or time-zone
        // change, and was logged a second time.
        let logged = after.addingTimeInterval(sameChargeWindow)
        switch rule {
        case .months(1):
            return dueDates(anchor: anchor, day: day, after: after, now: through, calendar: calendar)
        case .months(let n):
            return everyFewMonths(n, anchor: anchor, day: day, after: after, through: through, calendar: calendar)
                .filter { $0 > logged }
        case .weeks(let n):
            return everyFewWeeks(n, anchor: anchor, after: after, through: through, calendar: calendar)
                .filter { $0 > logged }
        case .semimonthly:
            return semimonthly(anchor: anchor, after: after, through: through, calendar: calendar)
                .filter { $0 > logged }
        }
    }

    public static let sameChargeWindow: TimeInterval = 3 * 60 * 60

    /// What to say was logged so that everything from `day` on still comes, also a charge of the
    /// first hours of that day, which `sameChargeWindow` would take for one already logged.
    public static func before(_ day: Date) -> Date { day.addingTimeInterval(-sameChargeWindow - 1) }

    /// A cap so a clock set decades ahead cannot flood the store.
    static let maxDates = 120

    private static func everyFewWeeks(_ n: Int, anchor: Date, after: Date, through: Date,
                                      calendar: Calendar) -> [Date] {
        let period = 7 * n
        // Skip straight to around `after` instead of walking from the first charge.
        let elapsed = calendar.dateComponents([.day], from: anchor, to: after).day ?? 0
        var step = max(0, elapsed / period - 1)
        var dates: [Date] = []
        while dates.count < maxDates, let date = calendar.date(byAdding: .day, value: step * period, to: anchor) {
            if date > through { break }
            if date > after { dates.append(date) }
            step += 1
        }
        return dates
    }

    private static func everyFewMonths(_ n: Int, anchor: Date, day: Int?, after: Date, through: Date,
                                       calendar: Calendar) -> [Date] {
        let day = day ?? calendar.component(.day, from: anchor)
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        guard let start = chargeMonth(of: anchor, day: day, calendar: calendar) else { return [] }
        let elapsed = calendar.dateComponents([.month], from: start, to: after).month ?? 0
        var step = max(0, elapsed / n - 1)
        var dates: [Date] = []
        while dates.count < maxDates, let month = calendar.date(byAdding: .month, value: step * n, to: start) {
            let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = min(day, length)
            parts.hour = time.hour
            parts.minute = time.minute
            guard let date = calendar.date(from: parts) else { break }
            if date > through { break }
            if date > after { dates.append(date) }
            step += 1
        }
        return dates
    }

    /// The month the anchor is the charge of. From another time zone, December 31 at 22:00 reads as
    /// January 1, and the next one of a yearly charge came on January 30 (2026-12-25).
    private static func chargeMonth(of anchor: Date, day: Int, calendar: Calendar) -> Date? {
        guard let own = calendar.dateInterval(of: .month, for: anchor)?.start else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        func distance(_ month: Date) -> TimeInterval {
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = min(day, calendar.range(of: .day, in: .month, for: month)?.count ?? 28)
            parts.hour = time.hour
            parts.minute = time.minute
            return calendar.date(from: parts).map { abs($0.timeIntervalSince(anchor)) } ?? .infinity
        }
        let near = [-1, 1].compactMap { calendar.date(byAdding: .month, value: $0, to: own) }.first { distance($0) <= 26 * 60 * 60 }
        return distance(own) <= 26 * 60 * 60 ? own : near ?? own
    }

    private static func semimonthly(anchor: Date, after: Date, through: Date, calendar: Calendar) -> [Date] {
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        guard var month = calendar.dateInterval(of: .month, for: max(after, anchor))?.start else { return [] }
        var dates: [Date] = []
        while dates.count < maxDates, month <= through {
            let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
            for day in [15, length] {
                var parts = calendar.dateComponents([.year, .month], from: month)
                parts.day = day
                parts.hour = time.hour
                parts.minute = time.minute
                if let date = calendar.date(from: parts), date > after, date > anchor, date <= through {
                    dates.append(date)
                }
            }
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return dates
    }
}

extension RecurringSchedule {
    /// The charges still to come this month, after `now`: what «Hoy puedes gastar» sets apart.
    /// Built from the same `dates` the copies are logged by, so what is set apart is exactly
    /// what will arrive.
    public static func comingThisMonth(rule: RepeatRule, anchor: Date, day: Int? = nil, after: Date,
                                       now: Date, calendar: Calendar = .current) -> [Date] {
        guard let end = calendar.dateInterval(of: .month, for: now)?.end else { return [] }
        return dates(rule: rule, anchor: anchor, day: day, after: after,
                     through: end.addingTimeInterval(-1), calendar: calendar).filter { $0 > now }
    }

    /// The next charge after `now`, for «próximo: lun 26 oct».
    public static func next(rule: RepeatRule, anchor: Date, day: Int? = nil, after: Date,
                            now: Date, calendar: Calendar = .current) -> Date? {
        guard let horizon = calendar.date(byAdding: .month, value: 13, to: now) else { return nil }
        // Not from `now`: a monthly counts from the month after `after`'s, so from the 18th it
        // skipped this month's 25th and 30th still to come, and «Próximo» said next month while
        // «Por venir» held this one (2026-11-18). From a month back at most (never before what
        // was already logged), keeping only what is still to come.
        let monthBack = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        return dates(rule: rule, anchor: anchor, day: day, after: max(after, monthBack), through: horizon,
                     calendar: calendar).first { $0 > now }
    }
}
