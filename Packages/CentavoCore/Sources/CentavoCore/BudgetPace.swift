import Foundation

/// How «Hoy puedes gastar» treats what a day leaves over or overspends (owner's choice in the
/// budget sheet, 2026-10-23).
public enum AllowanceMode: String, Codable, CaseIterable, Sendable {
    /// It goes whole to the next day: a fixed amount per day, carried over (the default).
    case carry = "acumular"
    /// It is spread over the days still to come, today included (the rule of PR #94).
    case spread = "repartir"

    /// The UserDefaults key the app keeps the choice under (synced like the budget).
    public static let key = "allowanceMode"

    /// What the setting holds when nothing was chosen, or something unknown was stored.
    public init(stored: String?) {
        self = stored.flatMap(AllowanceMode.init(rawValue:)) ?? .carry
    }
}

/// Where the month stands against a budget: what was spent, what is left, and what can go
/// today.
///
/// «Hoy puedes gastar» carries every day over whole by default (`.carry`, owner's decision,
/// 2026-10-22; `.spread` is the other choice, see `init`): the month gives a fixed amount per
/// day, `dailyBase` = (budget − the month's fixed expenses) ÷ days in the month, and today
/// can spend every day's amount so far, today included, minus what those days already spent
/// outside the fixed expenses. What a day leaves over goes whole to the
/// next one, and so does what it overspends; nothing is spread over the days still to come.
/// With $700 a day: spend $300 on the 1st and the 2nd can spend $1,100; spend $1,500 on the
/// 2nd and the 3rd can spend $300.
///
/// A budget first set halfway through the month counts from that day (`startDay`, owner,
/// 2026-11-11): the days before it give nothing and take nothing, see `init`.
public struct BudgetPace: Equatable, Sendable {
    public let budget: Decimal
    public let spent: Decimal
    /// Budget minus spent. Negative once the budget is blown.
    public let remaining: Decimal
    /// What the month could have spent by the end of `date`'s day: the fixed expenses already
    /// charged plus one `dailyBase` per day so far, today included. «Podrías llevar».
    public let expectedToDate: Decimal
    /// Spent as a share of the budget, held to 0...1 so it can size a bar.
    let spentFraction: Double
    /// How much of the month has gone by, 0...1.
    let paceFraction: Double
    /// The month's amount per day: (budget − `fixedMonth`) ÷ days in the month. Not rounded.
    public let dailyBase: Decimal
    /// Fixed expenses of the month: the ones already charged (`fixedSpent`) and the ones still
    /// to come (`reserved`). They come off the budget before it is cut into days.
    public var fixedMonth: Decimal { fixedSpent + reserved }
    /// What the days before today left over (positive) or overspent (negative) against an even
    /// month, outside the fixed expenses: «+ Sobró de otros días» in the sum. Zero on the 1st,
    /// and on `startDay`: only the days the budget counts are in it.
    public let carriedOver: Decimal
    /// The day of the month the budget counts from: 1, or the day it was first set this month
    /// when there was none on the 1st (`BudgetHistory.terms`). Never after `day`.
    public let startDay: Int
    /// The start of `startDay`, to say «Tu presupuesto cuenta desde el 14 nov.»; `nil` when it
    /// counts the whole month.
    public let countsFrom: Date?
    /// The days the budget has counted so far, today included: `day` unless it began later.
    public var countedDays: Int { day - startDay + 1 }
    /// What the days counted would give today beyond what is left of the month (fixed expenses
    /// still to come set apart), and so is not offered: only with a budget begun after the
    /// 1st, when what went before it left less than its days add up to. Zero otherwise.
    public let heldBack: Decimal
    /// «Vas $X abajo/arriba del ritmo»: how far below (positive) or above (negative) the rule
    /// what was spent is, today and charged fixed expenses included, so it always matches the
    /// bar. `nil` with `.carry`, where «Hoy puedes gastar» already is that difference to the peso
    /// and the sentence only repeated it (owner's choice, alternative C, 2026-10-25).
    public var rhythm: Decimal? { mode == .spread ? expectedToDate - spent : nil }
    /// «Llevas» in whole units, rounded to the nearest peso.
    public var spentShown: Decimal { Self.whole(spent, .plain) }
    /// The gap the screen states between «Podrías llevar» and «Llevas», in whole units:
    /// «Hoy puedes gastar» with `.carry` (rounded down, like the figure) and «Vas $X» with
    /// `.spread` (to the nearest peso).
    public var gapShown: Decimal { rhythm.map { Self.whole($0, .plain) } ?? dailyAllowance }
    /// «Podrías llevar» in whole units: `spentShown` plus `gapShown`, so the two numbers on the
    /// bar always subtract to the figure the screen states. Rounding each one on its own made
    /// $21,060 − $20,720 read $340 next to «Hoy puedes gastar $339».
    public var expectedShown: Decimal { spentShown + gapShown }
    /// What today could spend before anything was spent today. With `.carry`, `dailyBase` +
    /// `carriedOver`. Not rounded.
    public let todayShare: Decimal
    /// What can still go today, in whole units: `todayShare` minus what today spent outside the
    /// fixed expenses, rounded down (telling someone they can spend a peso more than they have
    /// is worse). Negative once today went past it: «hoy te pasaste $300».
    public let dailyAllowance: Decimal
    /// What today spent (part of `spent`), fixed expenses included.
    public let spentToday: Decimal
    /// What today spent outside the fixed expenses: what comes off `todayShare`.
    public let variableToday: Decimal
    /// Fixed expenses already charged this month (part of `spent`).
    public let fixedSpent: Decimal
    /// Fixed expenses that will come before the month ends and are not spent yet.
    public let reserved: Decimal
    /// How much of `fixedMonth` and of `reserved` is subscriptions, to call it by its name. The
    /// figures are the same either way.
    public var subscriptionsMonth: Decimal = 0
    public var subscriptionsToCome: Decimal = 0

    /// What `reserved` is for, to say it with the same words everywhere.
    public enum SetApart: Sendable { case fixed, subscriptions, both }
    public var setApartFor: SetApart {
        guard subscriptionsToCome > 0 else { return .fixed }
        return reserved > subscriptionsToCome ? .both : .subscriptions
    }

    /// `total` in whole units, split in fixed expenses and subscriptions so that both add up to it.
    public static func split(_ total: Decimal, subscriptions: Decimal) -> (fixed: Decimal, subscriptions: Decimal) {
        let all = whole(total, .bankers)
        let theirs = min(whole(subscriptions, .bankers), all)
        return total > subscriptions ? (all - theirs, theirs) : (0, all)
    }
    /// What is left once the fixed expenses still to come are set apart: «te quedan $X
    /// libres». Never below zero.
    public var free: Decimal { max(0, remaining - reserved) }
    /// Days left in the month, today included.
    public let daysLeft: Int
    /// The day of the month `date` falls on, and how many days the month has.
    public let day: Int
    public let daysInMonth: Int

    /// What each day after today can spend to close the month within the budget, with the fixed
    /// expenses still to come set apart: «Con $229 al día llegas a fin de mes». Whole units,
    /// rounded down. `nil` on the last day, or with nothing left to share.
    public var perDayToClose: Decimal? {
        guard daysLeft > 1 else { return nil }
        let each = Self.whole(free / Decimal(daysLeft - 1))
        return each > 0 ? each : nil
    }

    /// Which rule made `dailyAllowance`.
    public let mode: AllowanceMode

    public var isOverBudget: Bool { spent > budget }
    /// How far past the budget the month is, in whole units rounded up (it is worse to say
    /// «te pasaste $0» over 40 centavos): «Te pasaste $X». Zero while within it.
    var overBudgetShown: Decimal { isOverBudget ? Self.whole(spent - budget, .up) : 0 }
    /// The month's fixed expenses take the whole budget or more (second audit, 2026-11-02):
    /// by how much (zero when they take exactly all of it), or `nil`. Then there is nothing to
    /// cut into days: «Tus fijos pasan el presupuesto por $3,000», never «Hoy te pasaste».
    public var fixedOverBudget: Decimal? { fixedMonth >= budget ? fixedMonth - budget : nil }
    public var isFixedOverBudget: Bool { fixedOverBudget != nil }
    /// What was spent outside the fixed expenses this month.
    var variableSpent: Decimal { spent - fixedSpent }
    /// «Te pasaste»: with the fixed expenses within the budget, the month went past it; with
    /// them past it (`isFixedOverBudget`), only once something outside them was spent, since
    /// nothing was left for it (independent review, 2026-11-02). Charging the fixed expenses
    /// alone is never overspending: it's `fixedOverBudget`. The same rule on the screen, the
    /// widgets and Siri.
    public var isOverspent: Bool { isFixedOverBudget ? variableSpent > 0 : isOverBudget }
    /// By how much, in whole units rounded up.
    public var overspentShown: Decimal {
        guard isOverspent else { return 0 }
        return isFixedOverBudget ? Self.whole(variableSpent - max(0, budget - fixedMonth), .up) : overBudgetShown
    }
    /// `fixedOverBudget` in whole units, rounded up like any excess.
    public var fixedOverBudgetShown: Decimal? { fixedOverBudget.map { Self.whole($0, .up) } }
    /// What is set aside for the fixed expenses still to come, out of what is left: never more
    /// than what is left (Siri promised «$5,000 apartados» with $4,000 left).
    public var setAside: Decimal { min(reserved, max(0, remaining)) }
    /// What is left doesn't cover the fixed expenses still to come.
    public var isShortForFixed: Bool { reserved > max(0, remaining) }
    /// Spent more than an even month would have by today: «Deberías llevar», not «Podrías».
    public var isAheadOfPace: Bool { spent > expectedToDate }
    /// Today already spent more than it could.
    public var isOverToday: Bool { dailyAllowance < 0 }

    /// `nil` when there is no budget to measure against (unset, zero or negative).
    ///
    /// `spentToday` is the part of `spent` that went on `date`'s day. `fixedSpent` is the part
    /// of `spent` that went on fixed expenses this month, and `fixedToday` the part of that
    /// charged today. `reserved` is what the fixed expenses still to come add up to.
    ///
    /// With `.spread`, what was left when the day began (budget − spent before today − fixed
    /// expenses still to come) is shared over the days left, today included, and what today
    /// spent outside the fixed expenses comes off today's share; never below zero. Fixed
    /// expenses already charged count as spent, and `dailyBase` and `todayShare` are today's
    /// share. «Podrías llevar» is the same as with `.carry`.
    ///
    /// `startDay` is the day of the month the budget counts from, and `variableBeforeStart`
    /// what the days before it spent outside the fixed expenses (part of `spent`). With a
    /// `startDay` after the 1st (a budget first set halfway through the month):
    /// - `dailyBase` is the same, (budget − the month's fixed expenses) ÷ days in the month;
    /// - with `.carry`, today can spend one `dailyBase` per day from `startDay`, minus what
    ///   those days spent outside the fixed expenses. The days before give nothing (they are not
    ///   money left over) and what they spent takes nothing off;
    /// - but never more than what is left of the month with the fixed expenses still to come
    ///   set apart (`heldBack` is the difference);
    /// - what went before still counts in `spent`, `remaining` and «Te pasaste»;
    /// - «Podrías llevar» is what was spent before today plus what today can spend, so with
    ///   `.spread` «Vas $X del ritmo» doesn't count the days before either. `.spread`'s
    ///   `dailyAllowance` doesn't change: it already shares what is left over the days left.
    public init?(budget: Decimal?, spent: Decimal, spentToday: Decimal = 0,
                 fixedSpent: Decimal = 0, fixedToday: Decimal = 0, reserved: Decimal = 0,
                 mode: AllowanceMode = .carry, startDay: Int = 1, variableBeforeStart: Decimal = 0,
                 on date: Date, calendar: Calendar = .current) {
        guard let budget, budget > 0,
              let days = calendar.range(of: .day, in: .month, for: date)?.count,
              days > 0 else { return nil }
        let day = calendar.component(.day, from: date)
        self.budget = budget
        self.spent = spent
        self.remaining = budget - spent
        self.day = day
        self.daysInMonth = days
        self.daysLeft = days - day + 1
        let ratio = NSDecimalNumber(decimal: spent / budget).doubleValue
        self.spentFraction = min(max(ratio, 0), 1)
        self.paceFraction = Double(day) / Double(days)
        self.reserved = max(reserved, 0)
        self.fixedSpent = fixedSpent
        self.spentToday = spentToday
        self.mode = mode
        self.variableToday = spentToday - fixedToday
        // Multiplied before dividing: 1,000 ÷ 31 × 31 is 999.99… in Decimal, and the last day
        // has to get exactly what is left.
        // Never below zero: fixed expenses past the budget are their own state
        // (`fixedOverBudget`), not a day overspent before anything was spent.
        let pool = max(0, budget - fixedSpent - self.reserved)
        let fixedTakeAll = fixedSpent + self.reserved >= budget
        let length = Decimal(days)
        let variableBefore = (spent - spentToday) - (fixedSpent - fixedToday)
        // A day still to come can't be where it began: then it begins today, with nothing before.
        let start = min(max(startDay, 1), day)
        let beforeStart = start == 1 ? 0 : startDay > day ? variableBefore : variableBeforeStart
        self.startDay = start
        var from = calendar.dateComponents([.era, .year, .month], from: date)
        from.day = start
        self.countsFrom = start > 1 ? calendar.date(from: from) : nil
        // What the days counted spent before today, outside the fixed expenses.
        let variableCounted = variableBefore - beforeStart
        let counted = day - start + 1
        var throughToday = pool * Decimal(counted) / length
        var held = Decimal(0)
        if start > 1 {
            // What was left when the day began, the fixed expenses still to come set apart:
            // today is never offered more than that.
            let left = max(0, budget - (spent - variableToday) - self.reserved)
            held = max(0, throughToday - variableCounted - left)
            throughToday -= held
        }
        self.heldBack = held
        self.carriedOver = pool * Decimal(counted - 1) / length - variableCounted
        // The fixed expenses charged, what went before the budget began and its days so far.
        self.expectedToDate = Self.cents(fixedSpent + beforeStart + throughToday)
        if mode == .spread {
            // A fixed expense charged today was still to come when the day began: it comes off
            // what is shared, not off today's share.
            let share = max(0, (budget - (spent - variableToday) - self.reserved) / Decimal(days - day + 1))
            self.dailyBase = share
            self.todayShare = share
            self.dailyAllowance = fixedTakeAll ? 0 : max(0, Self.whole(share - variableToday))
            return
        }
        self.dailyBase = pool / length
        self.todayShare = throughToday - variableCounted
        // With the fixed expenses taking it all, both modes say the same: nothing for today.
        self.dailyAllowance = fixedTakeAll ? 0 : Self.whole(todayShare - variableToday)
    }

    /// The sum behind «Hoy puedes gastar», in whole units, with each line picked so the ticket
    /// adds up to the peso. Rounding every line on its own could leave it $1 off.
    public struct Sum: Equatable, Sendable {
        /// «Presupuesto − Llevas = Te quedan» (negative once the budget is blown).
        public let budget: Decimal
        public let spent: Decimal
        public let remaining: Decimal
        /// What today spent outside the fixed expenses (negative when more came back).
        public let variableToday: Decimal
        /// `.carry`: «Por día», and «Sobró de otros días» (negative: «Te pasaste otros días»),
        /// so `perDay + carriedOver − heldBack − variableToday` is `dailyAllowance`. The leftover
        /// peso goes to «Sobró», which is already a difference; on the first day counted, with
        /// no days before, to «Por día».
        public let perDay: Decimal
        public let carriedOver: Decimal
        /// «Ya no queda en el mes»: what those two add up to beyond what is left (`heldBack`).
        public let heldBack: Decimal
        /// `.spread`: «Llevas antes de hoy» and «Para hoy», so `forToday − variableToday` is
        /// `dailyAllowance` (unless today went past it: the figure never goes below zero).
        public let spentBeforeToday: Decimal
        public let forToday: Decimal
    }

    public var sum: Sum {
        let budget = Self.whole(budget, .plain)
        // Past the budget, «Te pasaste» is rounded up (never $0 over a few centavos) and
        // «Llevas» follows it, so the lines still subtract to the peso.
        let spent = isOverBudget ? budget + overBudgetShown : spentShown
        let variable = Self.whole(variableToday, .plain)
        var perDay = Self.whole(dailyBase, .plain)
        var carried = Decimal(0)
        let held = Self.whole(heldBack, .plain)
        if countedDays > 1 { carried = dailyAllowance + variable + held - perDay } else { perDay = dailyAllowance + variable + held }
        let forToday = todayShare >= variableToday ? dailyAllowance + variable : Self.whole(todayShare, .plain)
        return Sum(budget: budget, spent: spent, remaining: budget - spent, variableToday: variable,
                   perDay: perDay, carriedOver: carried, heldBack: held,
                   spentBeforeToday: spent - variable, forToday: forToday)
    }

    /// Rounded down, toward less money: $189.70 is $189 and −$300.20 is −$301.
    private static func whole(_ value: Decimal, _ mode: NSDecimalNumber.RoundingMode = .down) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, 0, mode)
        return output
    }

    private static func cents(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, 2, .plain)
        return output
    }
}
