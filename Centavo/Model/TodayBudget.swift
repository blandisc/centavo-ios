import CentavoCore
import Foundation
import SwiftData

/// The one place that turns the expenses into a `BudgetPace`, so the screen, the bar, the
/// budget sheet, Siri and the widgets all say the same «Hoy puedes gastar».
enum TodayBudget {
    /// `month`'s sums as the widgets keep them. `rows` may hold any months: only `month`'s
    /// count. `originals` are the fixed expenses' first charges (`repeatsMonthly`), whatever
    /// their month, to know what is still to come. A month that is over is taken at its last
    /// second: all of the budget was due. `mode` is the rule chosen in the budget sheet.
    ///
    /// `budget` is the one in force today. `history` (`BudgetHistory`, the saved one unless
    /// given) says which one `month` is judged with (a month that is over, with the one it
    /// closed with; `nil` if it had none) and the day this month's counts from.
    static func snapshot(budget: Decimal?, rows: [Expense], originals: [Expense], plans: [FixedPlan],
                         primary: String, month: Date, now: Date = AppClock.now,
                         mode: AllowanceMode = .saved,
                         history: String = BudgetStore.savedHistory,
                         subscriptions: [Subscription] = SubscriptionBook.saved,
                         in context: ModelContext? = nil) -> WidgetSnapshot {
        let isCurrent = MonthNavigator.isSameMonth(month, as: now)
        let terms = BudgetHistory(stored: history).terms(for: month, current: budget, now: now)
        let colors = CatalogColors.current
        // What counts (`Expense.asAmount`): «no cuenta» stays out of today, the month and the widgets.
        let all = rows.map(\.asAmount)
        // A subscription's payment is one more fixed expense, and what is left of them this month is
        // set apart the same way (SU2, 2026-12-24).
        let charges = SubscriptionBook.budgetPart(subscriptions, rows: rows, primary: primary, month: month, now: now, in: context)
        func isFixed(_ row: Expense) -> Bool { row.isFixed || charges.paid.contains(row.persistentModelID) }
        let fixed = rows.filter(isFixed).map(\.asAmount)
        let summary = MonthSummarizer.summarize(all, inMonthOf: month, primary: primary)
        let fixedSpent = MonthSummarizer.summarize(fixed, inMonthOf: month, primary: primary).primary.amount
        // The fixed expenses still to come come off the month's daily amount, like the charged ones.
        let reserved = isCurrent ? FixedOutlook.reserved(originals: originals, plans: plans,
                                                         primary: primary, now: now) + charges.reserved : 0
        var snapshot = WidgetSnapshot(
            budget: terms.budget, isoCode: summary.primary.isoCode, label: summary.primary.label,
            takenAt: isCurrent ? now : MonthNavigator.closingMoment(of: month),
            spent: summary.primary.amount,
            spentToday: isCurrent ? MonthSummarizer.dayTotal(all, onDayOf: now, primary: primary) : 0,
            fixedSpent: fixedSpent,
            fixedToday: isCurrent ? MonthSummarizer.dayTotal(fixed, onDayOf: now, primary: primary) : 0,
            reserved: reserved, slices: WidgetSnapshot.slices(summary.categories, color: colors.categoryIndex),
            mode: mode, days: dailyVariable(rows.filter { !isFixed($0) }, month: month, primary: primary,
                                           through: isCurrent ? now : MonthNavigator.closingMoment(of: month)),
            startDay: isCurrent && terms.startDay > 1 ? terms.startDay : nil)
        // Only to say what it is («ver cuenta», Siri): the sums above already have it.
        let paid = rows.filter { !$0.isFixed && charges.paid.contains($0.persistentModelID) }.map(\.asAmount)
        let paidTotal = MonthSummarizer.summarize(paid, inMonthOf: month, primary: primary).primary.amount
        if paidTotal != 0 { snapshot.subscriptionsSpent = paidTotal }
        if isCurrent, charges.reserved > 0 { snapshot.subscriptionsToCome = charges.reserved }
        return snapshot
    }

    /// What went each day of `month` in `rows` (the ones that are not fixed), from the 1st to `through`'s day:
    /// the boleto's cells on the widgets.
    private static func dailyVariable(_ rows: [Expense], month: Date, primary: String, through: Date) -> [Decimal] {
        let calendar = Calendar.current
        let last = calendar.component(.day, from: through)
        let byDay = Dictionary(grouping: rows.filter { MonthNavigator.isSameMonth($0.date, as: month) }) {
            calendar.component(.day, from: $0.date)
        }
        return (1...max(last, 1)).map { day in
            guard let list = byDay[day] else { return 0 }
            return MonthSummarizer.summarize(list.map(\.asAmount), inMonthOf: month, primary: primary).primary.amount
        }
    }

    static func pace(budget: Decimal?, rows: [Expense], originals: [Expense], plans: [FixedPlan],
                     primary: String, month: Date, now: Date = AppClock.now,
                     mode: AllowanceMode = .saved,
                     history: String = BudgetStore.savedHistory,
                     subscriptions: [Subscription] = SubscriptionBook.saved,
                     in context: ModelContext? = nil) -> BudgetPace? {
        // No guard on `budget`: a month that is over keeps the budget it closed with even after
        // today's was taken off (`BudgetHistory.terms`); with none, the snapshot gives no pace.
        let snapshot = snapshot(budget: budget, rows: rows, originals: originals, plans: plans,
                                primary: primary, month: month, now: now, mode: mode, history: history,
                                subscriptions: subscriptions, in: context)
        return snapshot.pace(at: snapshot.takenAt)
    }
}

extension AllowanceMode {
    /// The choice saved in the budget sheet; «Acumular día a día» until one is made.
    static var saved: AllowanceMode { AllowanceMode(stored: UserDefaults.standard.string(forKey: key)) }

    var title: String {
        switch self {
        case .carry: String(localized: "Acumular día a día")
        case .spread: String(localized: "Repartir entre los días que quedan")
        }
    }

    /// The choice on the budget sheet, under «Lo que no gastas un día».
    var shortTitle: String {
        switch self {
        case .carry: String(localized: "Se acumula")
        case .spread: String(localized: "Se reparte")
        }
    }

    var explanation: String {
        switch self {
        case .carry: String(localized: "Lo que te sobra o te pasas hoy se suma o se resta completo mañana.")
        case .spread: String(localized: "Lo que queda del mes se divide parejo entre los días que faltan.")
        }
    }
}

