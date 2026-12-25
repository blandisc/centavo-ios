import CentavoCore
import Foundation

/// One sentence into an expense, for Siri and Atajos, by plain rules
/// (`QuickEntryParser`) that work the same on every iPhone.
enum QuickExpense {
    static func read(_ sentence: String, sources: [String], now: Date = AppClock.now) async -> QuickEntry? {
        QuickEntryParser.parse(sentence, sources: sources, now: now)
    }

    /// «ayer», «el viernes 16 de oct.»; nothing for today.
    static func spokenDay(_ date: Date, now: Date = AppClock.now, calendar: Calendar = .current) -> String? {
        if calendar.isDate(date, inSameDayAs: now) { return nil }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "ayer", comment: "Siri: the day of an expense, after a comma")
        }
        // In the iPhone's language: it is only said, never read back.
        let shown = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(.current).sayingYear(of: date, now: now, calendar: calendar))
        return String(localized: "el \(shown)", comment: "Siri: the day of an expense, e.g. «el viernes 16 de oct.»")
    }
}
