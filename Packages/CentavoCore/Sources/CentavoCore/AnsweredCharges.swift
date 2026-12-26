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
        /// Taken away because it went to another day: the expense is still there, on that one.
        var moved: Bool?
        /// Of an original: what it said before each correction by hand. A charge that says one of these
        /// was written down by an iPhone that had yet to hear of the correction.
        var was: [String]?
    }

    /// The charge of `of` on a day. Whole seconds, as the app tells one copy from another.
    public static func id(of: String, date: Date) -> String {
        "\(of)|\(Int(date.timeIntervalSinceReferenceDate.rounded(.down)))"
    }

    /// The ones taken away, and the expense each one was.
    public static func gone(_ stored: String) -> [String: String?] {
        answers(stored).filter(\.value.isGone).mapValues(\.row)
    }

    /// Of those, the ones moved to another day.
    public static func moved(_ stored: String) -> Set<String> {
        Set(answers(stored).filter { $0.value.isGone && $0.value.moved == true }.keys)
    }

    /// Every day something was said of, taken away or put back, and the expense it was.
    public static func days(_ stored: String) -> [String: String] {
        answers(stored).filter { isDay($0.key) }.compactMapValues(\.row)
    }

    /// The expense a series starts from: what was last said of it, and the very date it has.
    public static func original(_ fixedID: String) -> String { "\(fixedID)|original" }

    /// A series that was told to stop: apart from deleting its first charge, which says more.
    public static func stopped(_ fixedID: String) -> String { "\(fixedID)|parado" }

    public static func stamp(_ date: Date) -> String { String(date.timeIntervalSinceReferenceDate) }

    /// Of each series, the date of the original last corrected or deleted by hand, and which it was.
    public static func originals(_ stored: String) -> [String: (date: Date, isGone: Bool)] { said("|original", stored) }

    /// Of each series told to stop, the date of the original it was said on.
    public static func stops(_ stored: String) -> [String: Date] { said("|parado", stored).filter(\.value.isGone).mapValues(\.date) }

    private static func said(_ what: String, _ stored: String) -> [String: (date: Date, isGone: Bool)] {
        answers(stored).values.reduce(into: [:]) { all, one in
            guard one.id.hasSuffix(what), let at = one.row.flatMap(Double.init) else { return }
            all[String(one.id.dropLast(what.count))] = (Date(timeIntervalSinceReferenceDate: at), one.isGone)
        }
    }

    /// What the original of each series said before it was corrected by hand.
    public static func earlierWords(_ stored: String) -> [String: Set<String>] {
        answers(stored).values.reduce(into: [:]) { all, one in
            guard one.id.hasSuffix("|original"), let was = one.was else { return }
            all[String(one.id.dropLast("|original".count))] = Set(was)
        }
    }

    /// A charge corrected by hand, by its own id: whatever it says, it is no price of before.
    public static func correction(_ row: String) -> String { "\(row)|corregido" }

    public static func corrected(_ stored: String) -> Set<String> {
        Set(answers(stored).keys.filter { $0.hasSuffix("|corregido") }.map { String($0.dropLast("|corregido".count)) })
    }

    /// Of each charge corrected by hand, what was last written on it.
    public static func correctedWords(_ stored: String) -> [String: String] {
        answers(stored).values.reduce(into: [:]) { all, one in
            guard one.id.hasSuffix("|corregido"), let said = one.row else { return }
            all[String(one.id.dropLast("|corregido".count))] = said
        }
    }

    /// And what was written on it by hand before that.
    public static func correctedBefore(_ stored: String) -> [String: Set<String>] {
        answers(stored).values.reduce(into: [:]) { all, one in
            guard one.id.hasSuffix("|corregido"), let was = one.was else { return }
            all[String(one.id.dropLast("|corregido".count))] = Set(was)
        }
    }

    /// Whether the charge of a day was taken away. Near enough too: from another time zone it is
    /// worked out an hour or two apart.
    public static func isGone(of: String, date: Date, in gone: some Sequence<String>) -> Bool {
        gone.contains { id in
            guard let bar = id.lastIndex(of: "|"), id[..<bar] == of, let at = Double(id[id.index(after: bar)...]) else { return false }
            return abs(at - date.timeIntervalSinceReferenceDate) <= RecurringSchedule.sameChargeWindow
        }
    }

    public static func setting(_ id: String, row: String? = nil, gone isGone: Bool, moved: Bool = false, was: String? = nil,
                               in stored: String, now: Date) -> String {
        var all = answers(stored)
        // Later than what it answers, also with this iPhone's clock behind the other's.
        let at = max(now, all[id]?.at.addingTimeInterval(1) ?? now)
        all[id] = Answer(id: id, row: row, at: at, isGone: isGone, moved: isGone && moved ? true : nil,
                         was: words(all[id]?.was, was.map { [$0] }))
        // Deleted after it was moved, the day it was first on is over too; put back, it is moved again.
        // Only days: what is said of a series as a whole (`stopped`) has a date for its row.
        for (other, was) in all where other != id && row != nil && isDay(other) && was.row == row && was.isGone && !moved && (was.moved == true) == isGone {
            all[other] = Answer(id: other, row: row, at: max(now, was.at.addingTimeInterval(1)), isGone: true, moved: isGone ? nil : true)
        }
        return encode(all, keepingUnreadFrom: stored)
    }

    /// One more thing the original of a series said before, with nothing else about it changed.
    public static func remembering(_ was: Set<String>, of fixedID: String, in stored: String) -> String {
        remembering(was, note: original(fixedID), in: stored)
    }

    /// The same, of any note: a correction that went over to another row takes along what it said before.
    public static func remembering(_ was: Set<String>, note: String, in stored: String) -> String {
        var all = answers(stored)
        guard var one = all[note], !was.isSubset(of: one.was ?? []) else { return stored }
        one.was = words(one.was, Array(was))
        all[one.id] = one
        return encode(all, keepingUnreadFrom: stored)
    }

    /// Of each charge, the last thing said; at the same moment, the one that keeps it.
    public static func join(_ mine: String, _ theirs: String) -> String {
        // From a version that keeps them some other way: neither is written over.
        guard LenientList.isList(theirs) else { return mine }
        guard LenientList.isList(mine) else { return theirs }
        let here = answers(mine), there = answers(theirs)
        let both = here.merging(there) { a, b in
            // The same one on both, or each would answer with its own for ever.
            func isLast(_ one: Answer, _ other: Answer) -> Bool {
                guard one.isGone == other.isGone else { return !one.isGone }
                guard one.row == other.row else { return (one.row ?? "") > (other.row ?? "") }
                return one.moved == true || other.moved != true
            }
            var last = a.at == b.at ? (isLast(a, b) ? a : b) : (a.at > b.at ? a : b)
            last.was = words(a.was, b.was)
            return last
        }
        // The same text when nothing changes: two phones would answer each other for ever.
        return both == there ? theirs : encode(both, keepingUnreadFrom: theirs)
    }

    /// After a backup: what it brings stays, whatever any iPhone had said before.
    public static func restoring(_ present: Set<String>, over before: String, with backup: String, now: Date) -> String {
        let old = answers(before), theirs = answers(backup)
        // Or worked out from another time zone.
        let days = present.compactMap(ChargeName.parts)
        func isThere(_ id: String) -> Bool {
            guard let its = ChargeName.parts(of: id) else { return false }
            return days.contains { $0.of == its.of && ChargeName.isNear($0.second, its.second) }
        }
        var all: [String: Answer] = [:]
        for id in Set(old.keys).union(theirs.keys) {
            let last = max(old[id]?.at ?? .distantPast, theirs[id]?.at ?? .distantPast)
            // One the backup knows nothing of was charged later: deleted, it stays so.
            let said = theirs[id] ?? old[id]
            // Moved since the backup, the expense on its new day is gone with it: the charge comes again.
            let isBack = present.contains(id) || isThere(id) || (theirs[id] == nil && said?.moved == true)
            let isGone = said?.isGone == true && !isBack
            // What was written by hand after the backup is gone with it.
            let isLater = theirs[id] == nil && id.hasSuffix("|corregido")
            all[id] = Answer(id: id, row: isLater ? nil : said?.row, at: max(now, last.addingTimeInterval(1)), isGone: isGone, moved: isGone ? said?.moved : nil,
                             was: words(old[id]?.was, theirs[id]?.was))
        }
        return encode(all, keepingUnreadFrom: backup)
    }

    private static func isDay(_ id: String) -> Bool { id.lastIndex(of: "|").map { Int(id[id.index(after: $0)...]) != nil } == true }

    /// In order, so that two iPhones write the same.
    private static func words(_ one: [String]?, _ other: [String]?) -> [String]? {
        let all = Set(one ?? []).union(other ?? [])
        return all.isEmpty ? nil : all.sorted()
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
