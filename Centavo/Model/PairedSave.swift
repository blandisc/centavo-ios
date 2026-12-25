import CentavoCore
import Foundation
import SwiftData

/// An expense and the charge it belongs to, saved as one (2026-12-24). The expenses live in the
/// store and the charges in the settings, so no single save holds both: an app closed in between
/// left a charge set apart twice, or one that nobody waited for any more.
///
/// What the settings will say is worked out first and noted down (`Journal`), then the store is
/// saved, then the settings. Opening the store finishes what was left halfway: if the expense made
/// it, its charge follows; if it didn't, the note is dropped and nothing changed.
enum PairedSave {
    /// The settings while they are only being worked out: read and written here, not for real.
    final class Draft: @unchecked Sendable {
        // Only touched inside `save`, on the main actor, before anything else can see it.
        var values: [String: String] = [:]
        /// A charge that came is left to write down once both are saved.
        var logsDue: Date?
    }

    @TaskLocal static var draft: Draft?

    /// What tells an expense in the store: enough to know whether its change was saved.
    struct Row: Codable, Equatable {
        let date: Date
        let texts: [String?]
        let flags: [Bool?]
        let through: Date?

        init(_ expense: Expense) {
            date = expense.date
            texts = [Self.text(expense.amount), expense.countedAmount.map(Self.text), expense.uncountedReason, expense.currencyMarker,
                     expense.merchant, expense.displayName, expense.category, expense.card, expense.fixedID, expense.fixedOf,
                     expense.repeatRule, expense.repeatDay.map(String.init)]
            flags = [expense.repeatsMonthly, expense.isRepeat]
            through = expense.repeatsThrough
        }

        /// Without what the store may add to the cents when it reads them back.
        private static func text(_ amount: Decimal) -> String {
            var amount = amount, rounded = Decimal()
            NSDecimalRound(&rounded, &amount, 4, .plain)
            return "\(rounded)"
        }

        /// How many read like this one: two alike are not the same expense.
        func count(in context: ModelContext) throws -> Int {
            let from = date.addingTimeInterval(-1), to = date.addingTimeInterval(1)
            let near = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= from && $0.date <= to }))
            return near.filter { Row($0) == self }.count
        }
    }

    /// A row, and how many like it there will be once saved.
    struct Expected: Codable {
        let row: Row
        let count: Int
    }

    struct Journal: Codable {
        /// The settings as they were, and as they will be.
        let base: [String: String]
        let values: [String: String]
        /// How an expense reads once saved.
        let after: Expected?
        /// One that is no longer there once saved.
        let gone: Expected?
    }

    static let journalKey = "cambioPendiente"

    /// Saves the store and what `settle` does to the settings: both, or neither. Throws with the
    /// store as it was left, for the caller to roll back.
    @MainActor
    static func save(_ context: ModelContext, after expense: Expense? = nil, gone: Row? = nil,
                     settle: @MainActor () -> Void) throws {
        // One still pending, from when the store couldn't be read, goes first: this one would
        // take its place. In a context of its own, without what is being changed here.
        if isPending { recover(in: ModelContext(context.container)) }
        let (journal, logsDue) = try prepare(context, after: expense, gone: gone, settle: settle)
        do {
            try context.save()
        } catch {
            if journal != nil { forget() }
            throw error
        }
        if let journal {
            apply(journal, late: false)
            forget()
        }
        if let logsDue { _ = try? RecurringExpenses.logDue(in: context, now: logsDue) }
    }

    /// Works out what the settings will say and notes it down, before anything is saved.
    @MainActor
    static func prepare(_ context: ModelContext, after expense: Expense? = nil, gone: Row? = nil,
                        settle: @MainActor () -> Void) throws -> (journal: Journal?, logsDue: Date?) {
        let draft = Draft()
        $draft.withValue(draft) { settle() }
        guard !draft.values.isEmpty else { return (nil, draft.logsDue) }
        func expected(_ row: Row) throws -> Expected { Expected(row: row, count: try row.count(in: context)) }
        let base = Dictionary(uniqueKeysWithValues: draft.values.keys.map { ($0, stored($0)) })
        let journal = Journal(base: base, values: draft.values, after: try expense.map { try expected(Row($0)) },
                              gone: try gone.map(expected))
        SubscriptionBook.defaults.set(try JSONEncoder().encode(journal), forKey: journalKey)
        return (journal, draft.logsDue)
    }

    static var isPending: Bool { SubscriptionBook.defaults.data(forKey: journalKey) != nil }

    /// What a closed app left halfway, as the store opens and before anything reads it.
    static func recover(in context: ModelContext) {
        guard let data = SubscriptionBook.defaults.data(forKey: journalKey) else { return }
        guard let journal = try? JSONDecoder().decode(Journal.self, from: data) else { return forget() }
        do {
            let isThere = try journal.after.map { try $0.row.count(in: context) >= $0.count } ?? true
            let isGone = try journal.gone.map { try $0.row.count(in: context) <= $0.count } ?? true
            if isThere && isGone { apply(journal, late: true) }
            forget()
        } catch {
            // The store couldn't be read: the note stays for the next time it opens.
        }
    }

    private static func forget() { SubscriptionBook.defaults.removeObject(forKey: journalKey) }

    private static func defaults(for key: String) -> UserDefaults {
        [Subscription.key, Subscription.dismissedKey, ReminderChoice.key].contains(key) ? SubscriptionBook.defaults : .standard
    }

    private static func stored(_ key: String) -> String { defaults(for: key).string(forKey: key) ?? "" }

    private static func apply(_ journal: Journal, late: Bool) {
        // What was taken from a list goes before the list, as `FixedPlan.save` does.
        for key in journal.values.keys.sorted(by: { a, b in a == FixedPlan.removedKey && b != a }) {
            guard let text = journal.values[key] else { continue }
            // As it was worked out, unless iCloud brought another list meanwhile: then, both.
            let current = stored(key), new = current == journal.base[key] ? text : joined(key, current, with: text)
            defaults(for: key).set(new, forKey: key)
            if Store.syncsBudget, !late { BudgetSync.push(new, for: key) }
        }
        // iCloud may have moved on since: joined with what it has, never written over it.
        if Store.syncsBudget, late { BudgetSync.rejoin(journal.values.keys) }
    }

    private static func joined(_ key: String, _ current: String, with text: String) -> String {
        switch key {
        case Subscription.key, Subscription.dismissedKey: SubscriptionBook.join(mine: current, remote: text).local ?? current
        case FixedPlan.removedKey: FixedPlan.joinRemoved(current, text)
        case ReminderChoice.key: ReminderChoice.join(current, text)
        case AnsweredCharges.key: AnsweredCharges.join(current, text)
        case FixedPlan.key: FixedPlan.join(mine: current, remote: text, removed: FixedPlan.removed(stored(FixedPlan.removedKey)))
        default: text
        }
    }

    // MARK: The settings, for real or being worked out

    static func read(_ key: String, from defaults: UserDefaults) -> String {
        draft?.values[key] ?? defaults.string(forKey: key) ?? ""
    }

    static func write(_ text: String, to key: String, in defaults: UserDefaults) {
        if let draft {
            draft.values[key] = text
            return
        }
        defaults.set(text, forKey: key)
        if Store.syncsBudget { BudgetSync.push(text, for: key) }
    }
}
