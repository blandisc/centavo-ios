import CentavoCore
import Foundation

/// What an expense does to today's figure, said under its amount while it is typed (G6,
/// 2026-12-22): «Después te quedan $2,605 para hoy».
struct SpendingEffect: Equatable {
    let text: String
    let isOver: Bool

    /// `amount` is what the expense would take from today (negative for a refund) and `replacing`
    /// what the one being corrected already took. Rounded against the person, like the big figure:
    /// what is left, down; what is over, up. `nil` where the screen has no figure for today:
    /// past the month's budget, or with the fixed expenses taking all of it.
    init?(pace: BudgetPace, amount: Decimal, replacing: Decimal = 0, money: (Decimal, Bool) -> String) {
        guard !pace.isOverspent, pace.fixedOverBudget == nil else { return nil }
        let after = pace.dailyAllowance + replacing - amount
        isOver = after < 0
        if after < 0 {
            text = String(localized: "Con esto te pasas \(money(after.magnitude, true)) hoy")
        } else if amount == replacing {
            text = String(localized: "Hoy puedes gastar \(money(after, false))")
        } else {
            text = String(localized: "Después te quedan \(money(after, false)) para hoy")
        }
    }
}
