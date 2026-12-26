import CentavoCore
import Foundation
import SwiftData

/// What this iPhone took away as a repeat, and what was changed on it by hand, whole (2026-12-25).
///
/// Two iPhones on one account each write the same charge down, and one of the two goes. Which one
/// is agreed; but the one that stays may go too, on the other iPhone, before the news arrives:
/// deleted as well, moved, or replaced by a backup. Then nobody had it. So nothing the app takes
/// away by itself is ever really gone: if its charge is left with none, and no one deleted it by
/// hand, it comes back. Only on this iPhone: each one keeps what it took away.
///
/// Deleting by hand leaves word of it (`AnsweredCharges`), saved with the deletion, but it travels by
/// another road and may arrive later. So it isn't brought back at once: it has to be missed for a whole
/// day. And if the word comes even later, the one that came back goes again.
enum SetAside {
    /// With the backup's own («respaldo.»): it belongs to this iPhone, and doesn't travel.
    static let key = "respaldo.cobrosApartados"
    private static let keepsFor: TimeInterval = 30 * 86_400
    static let most = 200
    /// How long it has to be missed before it comes back.
    static let patience: TimeInterval = 86_400

    struct Entry: Codable {
        let row: BackupExpense
        /// The charge it was, by its first day (`AnsweredCharges.id`).
        let charge: String
        /// Changed by hand here: it comes back also with another of its charge there, to hand the change over.
        let byHand: Bool
        let at: Date
        /// Since when its charge has none here.
        var missedSince: Date?
    }

    static var entries: [Entry] {
        guard let data = UserDefaults.standard.data(forKey: key), let all = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return Array(all.filter { abs($0.at.timeIntervalSinceNow) < keepsFor }.suffix(most))
    }

    static func save(_ entries: [Entry]) {
        guard !entries.isEmpty, let data = try? JSONEncoder().encode(entries.suffix(most)) else { return UserDefaults.standard.removeObject(forKey: key) }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func entry(_ one: Expense, charge: String, byHand: Bool = false) -> Entry {
        Entry(row: one.backedUp, charge: charge, byHand: byHand, at: .now)
    }

    /// Deleted by hand. With another one alike left (`charge` is `nil`), only what is of that very row.
    static func forget(charge: String?, row: String?) {
        let all = entries, left = all.filter { $0.charge != charge && !isSame($0, charge, row) && ($0.row.isRepeat != true || $0.row.fixedID != row) }
        if left.count != all.count { save(left) }
    }

    /// Said from another time zone.
    private static func isSame(_ entry: Entry, _ charge: String?, _ row: String?) -> Bool {
        guard let mine = ChargeName(entry.row.fixedID), let its = charge.flatMap(ChargeName.parts), its.of == entry.row.fixedOf else { return false }
        return mine.isSame(day: ChargeName(row)?.day, second: its.second)
    }

    /// The newest of each row takes the place of the one before; its charge stays the first one it had.
    static func add(_ new: [Entry]) {
        guard !new.isEmpty else { return }
        var all = entries
        for one in new {
            let before = all.firstIndex { $0.row.fixedID == one.row.fixedID && $0.byHand == one.byHand && ((one.row.isRepeat == true && one.row.fixedOf != one.row.fixedID) || $0.row.date == one.row.date) }
            let charge = before.map { all.remove(at: $0).charge }
            all.append(Entry(row: one.row, charge: one.byHand ? charge ?? one.charge : one.charge, byHand: one.byHand, at: one.at))
        }
        save(all)
    }
}

extension RecurringExpenses {
    /// Before anything else is looked at: what was set aside and is missed (`SetAside`). Each comes back
    /// once; the ones that come back and are not needed go again as any other repeat, and are set aside again.
    static func bringBack(in context: ModelContext, answers: String, now: Date) throws -> Bool {
        let entries = SetAside.entries
        guard !entries.isEmpty else { return false }
        let all = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true || $0.isRepeat == true }))
        let rows = Set(all.compactMap(\.fixedID)), charges = Set(all.compactMap(chargeID))
        let series = Set(all.filter { $0.repeatsMonthly == true || $0.fixedOf == $0.fixedID }.compactMap(\.fixedID))
        let plans = Set(FixedPlan.saved.map(\.id.uuidString))
        let gone = AnsweredCharges.gone(answers), moved = AnsweredCharges.moved(answers), originals = AnsweredCharges.originals(answers)
        // Deleted by hand, whatever day it was on.
        let deleted = Set(gone.filter { !moved.contains($0.key) }.compactMap(\.value))
        // Said of this charge from another time zone.
        func isGone(_ entry: SetAside.Entry) -> Bool {
            if gone[entry.charge] != nil { return !moved.contains(entry.charge) }
            guard let of = entry.row.fixedOf, let mine = ChargeName(entry.row.fixedID) else { return false }
            return gone.contains { charge, row in
                guard !moved.contains(charge), let its = ChargeName.parts(of: charge), its.of == of else { return false }
                return mine.isSame(day: ChargeName(row)?.day, second: its.second)
            }
        }
        var handed = false
        var left: [SetAside.Entry] = [], back: [Expense] = [], covered = Set<String>()
        for entry in entries.sorted(by: { ($0.byHand ? 0 : 1, $0.row.fixedID ?? "") < ($1.byHand ? 0 : 1, $1.row.fixedID ?? "") }) {
            guard let id = entry.row.fixedID, let one = try? Expense(backup: entry.row) else { continue }
            let isMissed: Bool
            if one.repeatsMonthly == true || isStopped(one) {
                if originals[id]?.isGone == true { continue }
                // Corrected on both, the last one said rules (`resolveTwins`).
                if entry.byHand, let note = originals[id], !FixedTwins.isSame(note.date, one.date) { continue }
                let there = all.filter { $0.fixedID == id && ($0.repeatsMonthly == true || $0.fixedOf == id) }
                let says = there.contains { words($0) == words(one) } || there.contains { FixedTwins.isSame($0.date, one.date) }
                // The other iPhone's own is the one that stays: it says what was written by hand, and goes on or
                // stays stopped as it is (2026-12-25, one that was stopped came back repeating).
                if entry.byHand, !says, let stays = there.first(where: { FixedTwins.areTwins($0.date, one.date) }) {
                    if !stays.cameFromWallet { handOver(one, to: stays) }
                    handed = true
                    continue
                }
                if there.isEmpty {
                    isMissed = !plans.contains(id)
                } else {
                    // The series goes on from another of its charges (`RepeatSwitch`), and the one of this day is
                    // nowhere: it comes back as that charge, never as a second start (2026-12-25).
                    let day = AnsweredCharges.id(of: id, date: one.date)
                    // Started by itself, it is the first of the series on that day, whatever its hour (2026-12-26).
                    let itself = ChargeName(asCharge(one))?.day
                    isMissed = !entry.byHand && gone[day] == nil
                        && !there.contains { itself == ChargeName.day(of: $0.date, calendar: .current) }
                        && !all.contains { ($0.fixedID == id || $0.fixedOf == id) && (AnsweredCharges.id(of: id, date: $0.date) == day || named($0).map { AnsweredCharges.id(of: id, date: $0.due) } == day) }
                    if isMissed {
                        stopRepeating(one)
                        one.fixedID = ChargeName(due: one.date, own: UUID().uuidString, calendar: .current).id
                    }
                }
            } else {
                guard let of = one.fixedOf else { continue }
                if deleted.contains(id) || isGone(entry) { continue }
                let mover = moved.contains(entry.charge) ? gone[entry.charge] ?? nil : nil
                let isHere = charges.contains(entry.charge) || all.contains { isOne($0, one, loosely: true) } || mover.map(rows.contains) == true
                let isSaid = all.contains { isOne($0, one, loosely: true) && words($0) == words(one) && (named(one) == nil || abs($0.date.timeIntervalSince(one.date)) < 2) }
                // Its own row is now the one the series goes on from (`RepeatSwitch`), with an id that isn't its own.
                // One started by itself went for the first of its series on that day, whatever its hour (2026-12-26).
                let startedOn = seriesOnceIts(id) == of ? ChargeName(id)?.day : nil
                let isFirst = all.contains {
                    $0.fixedID == of && (abs($0.date.timeIntervalSince(one.date)) < 1 || startedOn == ChargeName.day(of: $0.date, calendar: .current))
                }
                // Corrected again since, once it was known by another id: that is what it says now (2026-12-26).
                let isOld = entry.byHand && entries.contains {
                    $0.byHand && $0.at > entry.at && $0.row.fixedOf == of && abs($0.row.date.timeIntervalSince(one.date)) < 1
                        && $0.row.fixedID.map(rows.contains) == true
                }
                isMissed = !rows.contains(id) && !isFirst && !isOld && (originals[of]?.isGone != true || series.contains(of) || plans.contains(of) || all.contains { $0.fixedOf == of }) && (entry.byHand ? !isSaid : !isHere)
            }
            var entry = entry
            guard isMissed else { entry.missedSince = nil; left.append(entry); continue }
            let since = min(entry.missedSince ?? now, now)
            entry.missedSince = since
            guard now.timeIntervalSince(since) >= SetAside.patience, covered.insert(entry.charge).inserted else { left.append(entry); continue }
            back.append(one)
        }
        guard !back.isEmpty || handed else {
            if left.count != entries.count || left.map(\.missedSince) != entries.map(\.missedSince) { SetAside.save(left) }
            return false
        }
        // Two iPhones may each bring back the same one: with ids of their own, one stays.
        let corrected = AnsweredCharges.corrected(answers)
        let noted = back.filter { one in named(one) != nil && one.fixedID.map(corrected.contains) == true }
        back.forEach(rename)
        // The first of a series too, with its own hair of a second: at the same exact moment nobody can tell which
        // of the two stays, and both did (2026-12-25).
        let firsts = back.filter { !$0.cameFromWallet && ($0.repeatsMonthly == true || isStopped($0)) }
        for one in firsts {
            one.date.addTimeInterval(Double.random(in: tieBreakRange))
            if let through = one.repeatsThrough { one.repeatsThrough = max(through, one.date) }
        }
        back.forEach(context.insert)
        do { try context.save() } catch { context.rollback(); throw error }
        // Once they are in: closed in between, they would come back twice, and one would go.
        SetAside.save(left)
        noted.forEach(noteCorrection)
        let changedHere = Set(entries.filter(\.byHand).compactMap(\.row.fixedID))
        for one in firsts where one.fixedID.map(changedHere.contains) == true { noteCorrected(original: one) }
        return true
    }
}
