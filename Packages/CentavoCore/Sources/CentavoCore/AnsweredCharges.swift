import Foundation

/// The charges the app wrote down that the person deleted or moved to another day, and when
/// (2026-12-24, «Datos a salvo»). Synced: another iPhone that had yet to hear of it wrote the same
/// charge down again, and the one that had been deleted came back.
public enum AnsweredCharges {
    public static let key = "cobrosQuitados"

    struct Answer: Codable, Equatable {
        let id: String
        /// The expense that was deleted or moved. That one is never deleted for this: its own change
        /// travels with it, and may arrive later than this does.
        let row: String?
        let at: Date
        /// `false`: put back with «Deshacer», or from a backup.
        let isGone: Bool
    }

    /// The charge of `of` on a day. Whole seconds, as the app tells one copy from another.
    public static func id(of: String, date: Date) -> String {
        "\(of)|\(Int(date.timeIntervalSinceReferenceDate.rounded(.down)))"
    }

    /// The ones taken away, and the expense each one was.
    public static func gone(_ stored: String) -> [String: String?] {
        answers(stored).filter(\.value.isGone).mapValues(\.row)
    }

    /// Whether the charge of a day was taken away. Near enough too: from another time zone it is
    /// worked out an hour or two apart.
    public static func isGone(of: String, date: Date, in gone: some Sequence<String>) -> Bool {
        gone.contains { id in
            guard let bar = id.lastIndex(of: "|"), id[..<bar] == of, let at = Double(id[id.index(after: bar)...]) else { return false }
            return abs(at - date.timeIntervalSinceReferenceDate) <= RecurringSchedule.sameChargeWindow
        }
    }

    public static func setting(_ id: String, row: String? = nil, gone isGone: Bool, in stored: String, now: Date) -> String {
        var all = answers(stored)
        // Later than what it answers, also with this iPhone's clock behind the other's.
        let at = max(now, all[id]?.at.addingTimeInterval(1) ?? now)
        all[id] = Answer(id: id, row: row, at: at, isGone: isGone)
        return encode(all, keepingUnreadFrom: stored)
    }

    /// Of each charge, the last thing said; at the same moment, the one that keeps it.
    public static func join(_ mine: String, _ theirs: String) -> String {
        let here = answers(mine), there = answers(theirs)
        let both = here.merging(there) { a, b in a.at == b.at ? (a.isGone ? b : a) : (a.at > b.at ? a : b) }
        // The same text when nothing changes: two phones would answer each other for ever.
        return both == there ? theirs : encode(both, keepingUnreadFrom: theirs)
    }

    /// After a backup: what it brings stays, whatever any iPhone had said before.
    public static func restoring(_ present: Set<String>, over before: String, with backup: String, now: Date) -> String {
        let old = answers(before), theirs = answers(backup)
        var all: [String: Answer] = [:]
        for id in Set(old.keys).union(theirs.keys) {
            let last = max(old[id]?.at ?? .distantPast, theirs[id]?.at ?? .distantPast)
            // One the backup knows nothing of was charged later: deleted, it stays so.
            let said = theirs[id] ?? old[id]
            all[id] = Answer(id: id, row: said?.row, at: max(now, last.addingTimeInterval(1)), isGone: said?.isGone == true && !present.contains(id))
        }
        return encode(all, keepingUnreadFrom: backup)
    }

    private static func answers(_ stored: String) -> [String: Answer] {
        LenientList.decode(Answer.self, from: stored).items.reduce(into: [:]) { all, one in
            if let other = all[one.id], other.at > one.at { return }
            all[one.id] = one
        }
    }

    private static func encode(_ all: [String: Answer], keepingUnreadFrom stored: String) -> String {
        LenientList.encode(all.values.sorted { $0.id < $1.id }, keepingUnreadFrom: stored)
    }
}
