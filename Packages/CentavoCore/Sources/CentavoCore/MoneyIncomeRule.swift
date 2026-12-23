import Foundation

/// Editing an income in «Mi dinero» (2026-11-02 audit). An income keeps the month it started
/// (`since`) so a raise doesn't rewrite what months past should have saved: a new amount or
/// currency from a later month starts a new version and the old one is archived. Within the
/// month it started, it's simply corrected.
public enum MoneyIncomeRule {
    public static func startsNewVersion(oldAmount: Decimal, oldCurrency: String, since: Date,
                                        newAmount: Decimal, newCurrency: String,
                                        now: Date, calendar: Calendar = .current) -> Bool {
        guard oldAmount != newAmount || oldCurrency != newCurrency else { return false }
        return MoneyMath.monthKey(of: since, calendar: calendar) != MoneyMath.monthKey(of: now, calendar: calendar)
    }
}
