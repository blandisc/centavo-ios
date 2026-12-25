import Foundation

/// Moving an expense to another day without losing the one it had (owner, 2026-12-24: «Hoy»
/// changed its hour too, and its own day was gone).
public enum ExpenseDay {
    /// The expense's own day, when it needs a key of its own: today and yesterday have theirs.
    public static func ownKey(for own: Date?, now: Date, calendar: Calendar = .current) -> Date? {
        guard let own, !calendar.isDate(own, inSameDayAs: now) else { return nil }
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return own }
        return calendar.isDate(own, inSameDayAs: yesterday) ? nil : own
    }

    /// Another day keeps the hour the expense had, never past now; its own day is its own date, whole.
    /// A new expense (`own` is nil) takes the date as picked.
    public static func moved(_ own: Date?, to day: Date, now: Date, calendar: Calendar = .current) -> Date {
        guard let own else { return day }
        if calendar.isDate(day, inSameDayAs: own) { return own }
        let time = calendar.dateComponents([.hour, .minute, .second], from: own)
        let kept = calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
        return min(kept, now)
    }
}
