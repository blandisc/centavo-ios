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
        let amount: String
        let merchant: String
        let repeatsMonthly: Bool?
        let isRepeat: Bool?
        let fixedID: String?
        let fixedOf: String?

        init(_ expense: Expense) {
            date = expense.date
            amount = "\(expense.amount)"
            merchant = expense.merchant
            repeatsMonthly = expense.repeatsMonthly
            isRepeat = expense.isRepeat
            fixedID = expense.fixedID
            fixedOf = expense.fixedOf
        }

        func isSaved(in context: ModelContext) throws -> Bool {
            let from = date.addingTimeInterval(-1), to = date.addingTimeInterval(1)
            let near = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= from && $0.date <= to }))
            return near.contains { Row($0) == self }
        }
    }

    struct Journal: Codable {
        let values: [String: String]
        /// How an expense reads once saved.
        let after: Row?
        /// One that is no longer there once saved.
        let gone: Row?
    }

    static let journalKey = "cambioPendiente"

    /// Saves the store and what `settle` does to the settings: both, or neither. Throws with the
    /// store as it was left, for the caller to roll back.
    @MainActor
    static func save(_ context: ModelContext, after expense: Expense? = nil, gone: Row? = nil,
                     settle: @MainActor () -> Void) throws {
        let draft = Draft()
        $draft.withValue(draft) { settle() }
        if !draft.values.isEmpty { note(Journal(values: draft.values, after: expense.map(Row.init), gone: gone)) }
        do {
            try context.save()
        } catch {
            forget()
            throw error
        }
        apply(draft.values)
        forget()
        if let now = draft.logsDue { _ = try? RecurringExpenses.logDue(in: context, now: now) }
    }

    /// What a closed app left halfway, as the store opens and before anything reads it.
    static func recover(in context: ModelContext) {
        guard let data = SubscriptionBook.defaults.data(forKey: journalKey) else { return }
        guard let journal = try? JSONDecoder().decode(Journal.self, from: data) else { return forget() }
        do {
            let saved = try (journal.after?.isSaved(in: context) ?? true) && !(journal.gone?.isSaved(in: context) ?? false)
            if saved { apply(journal.values) }
            forget()
        } catch {
            // The store couldn't be read: the note stays for the next time it opens.
        }
    }

    static func note(_ journal: Journal) {
        guard let data = try? JSONEncoder().encode(journal) else { return }
        SubscriptionBook.defaults.set(data, forKey: journalKey)
    }

    private static func forget() { SubscriptionBook.defaults.removeObject(forKey: journalKey) }

    private static func apply(_ values: [String: String]) {
        // What was taken from a list goes before the list, as `FixedPlan.save` does.
        for key in values.keys.sorted(by: { a, _ in a == FixedPlan.removedKey }) {
            guard let text = values[key] else { continue }
            // iCloud may have brought another list meanwhile.
            let isList = key == Subscription.key
            let new = isList ? SubscriptionBook.join(mine: SubscriptionBook.stored, remote: text).local ?? SubscriptionBook.stored : text
            (key == Subscription.key || key == Subscription.dismissedKey ? SubscriptionBook.defaults : .standard).set(new, forKey: key)
            if Store.syncsBudget { BudgetSync.push(new, for: key) }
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
