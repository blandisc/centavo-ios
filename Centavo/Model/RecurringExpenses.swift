import CentavoCore
import Foundation
import SwiftData

/// Logs the copy of every fixed expense whose day already came, at whatever it repeats
/// (`RepeatRule`), and starts the fixed expenses whose first charge just arrived.
enum RecurringExpenses {
    /// Safe to call often (launch, coming back to the app): it only writes what is due.
    @discardableResult
    static func logDue(in context: ModelContext, now: Date = AppClock.now,
                       calendar: Calendar = .current) throws -> Int {
        _ = try bringBack(in: context, answers: answers, now: now)
        // What goes here as a repeat is set aside once this is saved (`SetAside`).
        var aside: [SetAside.Entry] = []
        var saidBefore: [String: Set<String>] = [:]
        // Before anything: which way each charge is noted is what the person chose (`ChargeWays`).
        let obeyed = try ChargeWays.carryOut(in: context, now: now, calendar: calendar)
        let (started, startedPlans) = try start(dueBy: now, in: context, calendar: calendar)
        var originals = try context.fetch(FetchDescriptor<Expense>(
            predicate: #Predicate { $0.repeatsMonthly == true }
        ))
        var changed = obeyed
        // iCloud mixes what two iPhones said of one row, field by field: noted by itself again on one, and as a
        // charge of the other one's first on the other. It repeats, so it is the first of that series (2026-12-25).
        for original in originals {
            guard let of = original.fixedOf ?? seriesOnceIts(original.fixedID) else { continue }
            (original.fixedID, original.fixedOf, original.isRepeat) = (of, nil, nil)
            changed = true
        }
        // Each original gets its own id the first time, so two that look the same («Colegio»,
        // $5,000 twice) each log their copy.
        for original in originals where original.fixedID == nil {
            original.fixedID = UUID().uuidString
            changed = true
        }
        // Two originals with one id (a plan two devices started before iCloud brought the
        // other's) leave one, the same on every device, carrying the furthest progress.
        let dropped = dropDeleted(originals, in: context)
        originals.removeAll { dropped.contains(ObjectIdentifier($0)) }
        if !dropped.isEmpty { changed = true }
        let gone = resolveTwins(originals, in: context, aside: &aside, said: &saidBefore)
        if !gone.isEmpty {
            originals.removeAll { gone.contains(ObjectIdentifier($0)) }
            changed = true
        }
        // One still to start has its charges too (`RepeatSwitch.turnAlone`): two phones that each
        // wrote the same one down leave one.
        let ids = Set(originals.compactMap(\.fixedID) + FixedPlan.saved.map(\.id.uuidString))
        var copies = try context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.isRepeat == true },
                                                                sortBy: [SortDescriptor(\.date)]))
        // What two iPhones said of one row came mixed: one that repeats is the first, never a copy of itself.
        copies.removeAll { $0.repeatsMonthly == true }
        // Stopped here and deleted there: deleted.
        var ended = dropDeleted(copies.filter(isStopped), in: context)
        copies.removeAll { ended.contains(ObjectIdentifier($0)) }
        ended.formUnion(resolveTwins(copies.filter(isStopped), in: context, aside: &aside, said: &saidBefore))
        copies.removeAll { ended.contains(ObjectIdentifier($0)) }
        if !ended.isEmpty { changed = true }
        // One iPhone changed how it is noted, and the series now goes on from another of its charges: the other's
        // own of that very one goes (2026-12-25).
        let byHand = AnsweredCharges.corrected(answers), firsts = AnsweredCharges.originals(answers)
        // One the other iPhone started by itself is that charge too, whatever its category says, its hour or what it cost
        // then, unless it was corrected by hand (2026-12-26).
        func isAsStarted(_ copy: Expense, _ original: Expense) -> Bool {
            guard ChargeName(copy.fixedID)?.day == ChargeName.day(of: original.date, calendar: calendar), let of = seriesOnceIts(copy.fixedID), of == copy.fixedOf else { return false }
            return copy.fixedID.map(byHand.contains) != true && firsts[of].map { FixedTwins.isSame($0.date, copy.date) } != true
        }
        // Also when that first one stopped since.
        let stoppedFirsts = copies.filter { $0.fixedID != nil && $0.fixedID == $0.fixedOf }
        for copy in copies where !copy.cameFromWallet && !stoppedFirsts.contains(where: { $0 === copy }) {
            guard let original = originals.first(where: { $0.fixedID == copy.fixedOf && $0.fixedID != nil })
                    ?? (isStopped(copy) ? nil : stoppedFirsts.first { $0.fixedID == copy.fixedOf }),
                  isAsStarted(copy, original) || (second(copy) == second(original) && says(copy) == says(original)
                      && named(copy).map({ Double($0.second) == second(original) }) != false), let of = copy.fixedOf else { continue }
            aside.append(SetAside.entry(copy, charge: isStopped(copy) ? AnsweredCharges.original(of) : key(of, copy.date)))
            context.delete(copy)
            copies.removeAll { $0 === copy }
            changed = true
        }
        // A copy is known by its original and its exact day. Two of the same (another device on
        // the same iCloud logged it before `repeatsThrough` synced here) leave one.
        var logged = started
        // Which ones are one charge, from whatever time zone each was written down (`ChargeName`).
        let same = sameCharges(copies, originals: originals)
        // Deleted or moved on any of the iPhones: neither written down again nor kept twice.
        var (taken, moved) = answered(as: same)
        // What each original said before it was corrected, and its earlier charges as they are before
        // anything here changes one (`isOutdated`).
        let was = AnsweredCharges.earlierWords(answers)
        var corrected = AnsweredCharges.corrected(answers)
        let written = AnsweredCharges.correctedWords(answers), writtenBefore = AnsweredCharges.correctedBefore(answers)
        var carried: [(stays: Expense, before: Set<String>)] = []
        for one in bringLateCorrections(to: copies, written: written, before: writtenBefore) {
            carried.append((one, []))
            if let row = one.fixedID { corrected.insert(row) }
            changed = true
        }
        let charges = Dictionary(grouping: copies.filter { $0.fixedOf != nil }, by: { $0.fixedOf ?? "" }).mapValues { $0.map(Said.init) }
        let movedOver = takeOver(&copies, moved: moved, taken: &taken, originals: originals, same: same) {
            Earlier(words: was[$0] ?? [], charges: charges[$0] ?? [], corrected: corrected)
        }
        for one in movedOver {
            if let charge = ChargeName(one.gone.fixedID) == nil ? one.charges.first ?? chargeID(one.gone) : chargeID(one.gone) { aside.append(SetAside.entry(one.gone, charge: charge)) }
            context.delete(one.gone)
            changed = true
        }
        var rows = Set((originals + copies).compactMap(\.fixedID))
        let movedFrom = moved.reduce(into: [String: Set<String>]()) { all, charge in
            if let row = taken[charge] ?? nil { all[row, default: []].insert(charge) }
        }
        var existing = Set<String>()
        var kept: [String: Expense] = [:]
        var legacy: [Expense] = []
        // Every device must keep the same one, or each keeps its own, deletes the other and
        // the charge is gone: the tie is broken by the copy's own id, which travels with it.
        // By its charge and not by its date: iCloud rounds the fraction, and with it each device put them in
        // its own order (2026-12-25, independent review).
        let ordered = copies.map { (name: name($0, in: same), one: $0) }
            .sorted { ($0.name, rank($0.one), $0.one.date) < ($1.name, rank($1.one), $1.one.date) }
        // A fixed expense that was stopped («Dejar de repetir») and its copies stand in for
        // nothing: counted as legacy, they made another fixed expense with the same merchant and
        // amount skip its charge of that period for good (2026-11-11).
        let stopped = FixedCopies.stoppedIDs(copies.map { (fixedID: $0.fixedID, fixedOf: $0.fixedOf) })
        for (same, copy) in ordered {
            let of: String, original: Expense?, isStopped: Bool
            var isAlone = false
            switch FixedCopies.kind(fixedOf: copy.fixedOf, active: ids, stopped: stopped) {
            case .legacy:
                // Its series was deleted, or hasn't got here: two phones' own of one charge are still one.
                guard let its = copy.fixedOf else { legacy.append(copy); continue }
                (of, isStopped, original, isAlone) = (its, false, nil, true)
            case .stopped:
                // Two phones wrote the same one down before it was stopped: still one charge.
                (of, isStopped) = (copy.fixedOf ?? "", true)
                original = copies.first { $0.fixedID == of && $0.fixedOf == of }
                if copy === original, kept[same] == nil { kept[same] = copy; continue }
            case .of(let id):
                (of, isStopped) = (id, false)
                original = originals.first { $0.fixedID == id }
            }
            // One from Wallet is a payment that was made: never deleted as a repeat.
            let before = Earlier(words: was[of] ?? [], charges: charges[of] ?? [], corrected: corrected, written: written, writtenBefore: writtenBefore)
            if bringBackCorrection(copy, of: original, after: before) { changed = true }
            // Moved, and the one that moved is not here (the other phone took it for a repeat, or it is
            // still on its way): this is the only one there is.
            if let row = taken[same], !moved.contains(same) || row.map(rows.contains) == true {
                // Only this phone's own, as the app wrote it: never the very one that was moved or
                // put back, whose change may be on its way, nor one paid with Wallet or corrected.
                // Nor one the other phone keeps instead of the one that moved (`takeOver`).
                let isTheirs = moved.contains(same) && copies.contains { $0.fixedID == row && !$0.cameFromWallet && rank(copy) < rank($0) }
                if let row, let mine = copy.fixedID, mine != row, !copy.cameFromWallet, !isTheirs,
                   isAsWritten(copy, of: original, after: before) || copies.contains(where: { $0.fixedID == row && says($0) == says(copy) }) {
                    if moved.contains(same) { aside.append(SetAside.entry(copy, charge: same)) }
                    context.delete(copy)
                    changed = true
                }
                continue
            }
            guard let stays = kept[same] else {
                kept[same] = copy
                // Those of a series that was deleted, or that hasn't got here yet, stand in for nothing, as those of one
                // that was stopped: another one with the same name and amount skipped its own charge (2026-12-25).
                if !isAlone { existing.insert(same) }
                continue
            }
            // Two charges, each moved here on its own iPhone: not the same one twice (2026-12-25).
            if ChargeName(copy.fixedID) == nil || ChargeName(stays.fixedID) == nil, let one = copy.fixedID.flatMap({ movedFrom[$0] }), let other = stays.fixedID.flatMap({ movedFrom[$0] }), one.isDisjoint(with: other) { continue }
            // The same row twice, at the same moment (iCloud may round it a little), is one being restored: its old self is about to
            // go by itself. Two phones that each wrote it down differ in a fraction of a second.
            if copy.cameFromWallet || (copy.fixedID != nil && copy.fixedID == stays.fixedID && isSame(copy.date, stays.date)) { continue }
            // What was corrected on the one that goes stays on the one that is kept.
            if carryCorrection(from: copy, to: stays, of: original, after: before) {
                carried.append((stays, copy.fixedID.map { (writtenBefore[$0] ?? []).union(written[$0].map { [$0] } ?? []) } ?? []))
                if let row = stays.fixedID { corrected.insert(row) }
            }
            // Of something stopped, only what is surely the same: nothing is said in two places.
            if isStopped, says(copy) != says(stays), original == nil || !isAsWritten(copy, of: original, after: before) { continue }
            // Moved on the other iPhone, or here: the one that stays goes to that day.
            if isMoved(copy), !isMoved(stays) { stays.date = copy.date }
            aside.append(SetAside.entry(copy, charge: chargeID(copy) ?? same))
            context.delete(copy)
            changed = true
        }
        // Copies from before ids are matched by merchant, amount and period, each one used up by a
        // single original. Never one that says which series it is of: that one may be on its way.
        func period(_ date: Date, byDay: Bool) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return "\(parts.year ?? 0)-\(parts.month ?? 0)" + (byDay ? "-\(parts.day ?? 0)" : "")
        }
        func takeLegacy(_ original: Expense, _ date: Date, byDay: Bool) -> Bool {
            let wanted = period(date, byDay: byDay)
            guard let index = legacy.firstIndex(where: {
                $0.merchant == original.merchant && $0.amount == original.amount && period($0.date, byDay: byDay) == wanted
            }) else { return false }
            legacy.remove(at: index)
            return true
        }
        // One that was moved and isn't on its new day either (a backup took it away) is to be written down
        // again (2026-12-25, independent review).
        let answeredHere = taken.filter { charge, row in !moved.contains(charge) || row.map(rows.contains) != false }.map(\.key)
        let said = AnsweredCharges.days(answers)
        // Two originals nothing tells apart (made before the tie-break) are both kept, and log once.
        var seenIDs = Set<String>()
        let chosen = ChargeWays.chosen
        for original in originals.sorted(by: { ($0.fixedID ?? "") < ($1.fixedID ?? "") }) {
            guard let id = original.fixedID else { continue }
            guard seenIDs.insert(id).inserted else {
                original.repeatsThrough = originals.first { $0.fixedID == id && $0 !== original }?.repeatsThrough
                    ?? original.repeatsThrough
                continue
            }
            let rule = original.rule
            let byDay = rule != .monthly
            let dates = RecurringSchedule.dates(rule: rule, anchor: original.date, day: original.repeatDay,
                                                after: original.repeatsThrough ?? original.date,
                                                through: now, calendar: calendar)
            let days = answeredHere.isEmpty || dates.isEmpty ? [] : Set(([original.date] + RecurringSchedule.dates(
                rule: rule, anchor: original.date, day: original.repeatDay, after: original.date, through: now, calendar: calendar)).map { key(id, $0) })
            var waits: Date?
            for date in dates {
                // Paid while it waited for its payment: not written down as well.
                let paid = ChargeWays.paid(chosen[id], on: date, in: context, now: now, calendar: calendar)
                if paid == .onItsWay { waits = date; break }
                if paid == .here { continue }
                var its = ChargeName(due: date, own: UUID().uuidString, calendar: calendar)
                let charge = same.name(id, its.second, day: its.day, joins: true)
                if answeredHere.contains(charge) || isAnswered(key(id, date), of: id, on: date, by: answeredHere, days: days, said: said) { continue }
                guard !existing.contains(charge), !takeLegacy(original, date, byDay: byDay) else { continue }
                existing.insert(charge)
                // On the whole second, which iCloud doesn't round: an iPhone on the 454 keeps the one with the earliest
                // date, and with this it is the one kept here (2026-12-25).
                let copy = Expense(amount: original.amount, currencyMarker: original.currencyMarker,
                                   merchant: original.merchant, card: original.card,
                                   date: its.due, category: original.category)
                copy.isRepeat = true
                copy.fixedOf = id
                // Taken away by a backup, it is the same one again (`noteRestored`).
                if let before = retired(id, its) {
                    if let old = ChargeName(before.row) {
                        its = old.again(own: its.own)
                    } else if !rows.contains(before.row) {
                        copy.fixedID = before.row
                        copy.date = before.date ?? date
                        // One id is one charge: moved, it was the one of two days.
                        rows.insert(before.row)
                    }
                }
                // Its own id: the day it was due on, and the same tie-break on every device (see above).
                if copy.fixedID == nil { copy.fixedID = its.id }
                copy.displayName = original.displayName
                copy.categorySource = original.categorySource
                // A fixed expense that doesn't count (paid by work) doesn't count every month.
                copy.countedAmount = original.countedAmount
                copy.uncountedReason = original.uncountedReason
                context.insert(copy)
                logged += 1
            }
            // Every date up to the last one is now logged or was already there.
            let done = waits.map { date in dates.filter { $0 < date } } ?? dates
            if let last = done.last { original.repeatsThrough = last }
        }
        if logged > 0 || changed {
            do { try context.save() } catch { context.rollback(); throw error }
            SetAside.add(aside)
        }
        for one in carried {
            noteCorrection(one.stays)
            guard let row = one.stays.fixedID else { continue }
            let before = one.before.subtracting([words(one.stays)])
            PairedSave.write(AnsweredCharges.remembering(before, note: AnsweredCharges.correction(row), in: answers), to: AnsweredCharges.key, in: .standard)
        }
        for (id, words) in saidBefore {
            PairedSave.write(AnsweredCharges.remembering(words, of: id, in: answers), to: AnsweredCharges.key, in: .standard)
        }
        for one in movedOver { noteMove(one) }
        // Only once its first charge is saved does a plan leave the settings (2026-11-02, second
        // audit): before, a failed save lost the fixed expense for good.
        if !startedPlans.isEmpty {
            FixedPlan.save(FixedPlan.saved.filter { !startedPlans.contains($0.id) })
        }
        return logged
    }

    /// Which rows and notes are of one charge. One from before that may have been moved there by an iPhone that left
    /// no word, or that says something else than its series, only counts by its very second: when in doubt, both stay.
    private static func sameCharges(_ copies: [Expense], originals: [Expense]) -> SameCharges {
        var all = SameCharges()
        let stored = answers, moved = AnsweredCharges.moved(stored)
        let movers = Set(AnsweredCharges.gone(stored).filter { moved.contains($0.key) }.compactMap(\.value))
        let said = Dictionary(originals.compactMap { one in one.fixedID.map { ($0, says(one)) } }, uniquingKeysWith: { a, _ in a })
        var list: [(of: String, second: Int, day: String?, joins: Bool)] = copies.compactMap { one in
            guard let of = one.fixedOf else { return nil }
            if let its = named(one) { return (of, its.second, its.day, true) }
            return (of, Int(second(one)), nil, !isStopped(one) && !one.cameFromWallet && one.fixedID.map(movers.contains) != true && said[of] == says(one))
        }
        for (charge, row) in AnsweredCharges.gone(stored) {
            guard let its = ChargeName.parts(of: charge) else { continue }
            let itsRow = moved.contains(charge) ? nil : ChargeName(row)
            list.append((its.of, its.second, itsRow?.day, itsRow != nil))
        }
        for one in list.sorted(by: { ($0.joins ? 0 : 1, $0.of, $0.second, $0.day ?? "") < ($1.joins ? 0 : 1, $1.of, $1.second, $1.day ?? "") }) {
            all.add(one.of, one.second, day: one.day, joins: one.joins)
        }
        return all
    }

    /// The name a copy's charge goes by.
    private static func name(_ copy: Expense, in same: SameCharges) -> String {
        guard let of = copy.fixedOf else { return "" }
        if let its = named(copy) { return same.name(of, its.second, day: its.day, joins: true) }
        return same.name(of, Int(second(copy)), joins: false)
    }

    /// What was deleted or moved, by the name each charge goes by. Deleted says more than moved.
    private static func answered(as same: SameCharges) -> (taken: [String: String?], moved: Set<String>) {
        let all = answered, moved = AnsweredCharges.moved(answers)
        var taken: [String: String?] = [:], left = Set<String>()
        for (charge, row) in all.sorted(by: { (moved.contains($0.key) ? 0 : 1, $0.key) < (moved.contains($1.key) ? 0 : 1, $1.key) }) {
            let name = same.name(charge)
            taken[name] = .some(row)
            if moved.contains(charge) { left.insert(name) } else { left.remove(name) }
        }
        return (taken, left)
    }

    /// The day it was due on, of a copy that says it. The one a stopped series is known by is no copy of a day.
    static func named(_ one: Expense) -> ChargeName? {
        one.isRepeat == true && one.fixedOf != one.fixedID ? ChargeName(one.fixedID) : nil
    }

    /// Moved to another day than its own.
    private static func isMoved(_ one: Expense) -> Bool { named(one).map { abs($0.due.timeIntervalSince(one.date)) > 2 } == true }

    /// The same charge on two rows. `loosely`: also a few hours apart with one from before.
    static func isOne(_ one: Expense, _ other: Expense, loosely: Bool = false) -> Bool {
        guard let of = one.fixedOf, of == other.fixedOf, let a = chargeID(one), let b = chargeID(other) else { return false }
        if a == b { return true }
        guard let first = ChargeName.parts(of: a)?.second, let last = ChargeName.parts(of: b)?.second else { return false }
        if let mine = named(one), let theirs = named(other) { return mine.isSame(day: theirs.day, second: theirs.second) }
        return loosely && ChargeName.isNear(first, last)
    }

    /// It goes in again: with an id that wins over the one it had, on any iPhone that still has that one.
    static func rename(_ one: Expense) {
        if let its = named(one) { one.fixedID = its.again(own: UUID().uuidString).id }
    }

    /// Whether the charge of a day was taken away. From another time zone it is worked out some hours apart,
    /// so near is enough; but not when what was taken away is the charge of another day, that was on this one
    /// for a while: moved twice, or deleted there, it took this one with it (2026-12-25).
    private static func isAnswered(_ charge: String, of id: String, on date: Date, by gone: [String], days: Set<String>, said: [String: String]) -> Bool {
        if gone.contains(charge) { return true }
        return gone.contains { one in
            guard AnsweredCharges.isGone(of: id, date: date, in: [one]) else { return false }
            guard let row = said[one] else { return true }
            return !said.contains { $0.value == row && $0.key != charge && days.contains($0.key) }
        }
    }

    /// Which of several alike stays: the lowest. The one a stopped series is known by is never the one to go.
    private static func rank(_ copy: Expense) -> String {
        copy.fixedOf != nil && copy.fixedOf == copy.fixedID ? "" : copy.fixedID ?? ""
    }

    private static func second(_ one: Expense) -> TimeInterval { second(of: one.date) }

    private static func second(of date: Date) -> TimeInterval { date.timeIntervalSinceReferenceDate.rounded(.down) }

    /// A charge moved to another day whose place another row took.
    private struct MovedOver {
        let stays: Expense, gone: Expense
        let row: String?
        let charges: [String]
        let isCorrected: Bool
    }

    /// One was moved here, and the one the other phone wrote has the lower id: until it hears of the
    /// move, that phone keeps its own and deletes the one that moved. Deleting it here too left none
    /// (2026-12-25, independent review). So its own is the one that moves, and the other goes.
    private static func takeOver(_ copies: inout [Expense], moved: Set<String>, taken: inout [String: String?], originals: [Expense], same: SameCharges,
                                 before: (String) -> Earlier) -> [MovedOver] {
        var done: [MovedOver] = []
        for charge in moved.sorted() {
            guard let row = taken[charge] ?? nil else { continue }
            let movers = copies.filter { $0.fixedID == row }
            guard movers.count == 1, let gone = movers.first, !gone.cameFromWallet, named(gone) == nil, name(gone, in: same) != charge, let of = gone.fixedOf else { continue }
            let original = originals.first { $0.fixedID == of } ?? copies.first { $0.fixedID == of && $0.fixedOf == of }
            guard let stays = copies.filter({ name($0, in: same) == charge && !$0.cameFromWallet }).min(by: { rank($0) < rank($1) }),
                  rank(stays) < rank(gone), stays !== original,
                  says(stays) == says(gone) || isAsWritten(stays, of: original, after: before(of)) else { continue }
            // At the price of before, only the day is new.
            if !isOutdated(gone, of: original, after: before(of)) { copyWords(from: gone, to: stays) }
            stays.date = gone.date
            copies.removeAll { $0 === gone }
            let its = taken.filter { moved.contains($0.key) && $0.value == row }.keys.sorted()
            for one in its { taken[one] = .some(stays.fixedID) }
            done.append(MovedOver(stays: stays, gone: gone, row: stays.fixedID, charges: its, isCorrected: isNoted(gone, before(of))))
        }
        return done
    }

    /// Once saved: the days it was on are now the other row's.
    private static func noteMove(_ one: MovedOver) {
        for charge in one.charges { answer(charge, row: one.row, gone: true, moved: true) }
        if one.isCorrected { noteCorrection(one.stays) }
    }

    /// What a restored backup took away, on this iPhone alone.
    static let retiredKey = "respaldo.cobrosRetirados"

    /// A backup is about to replace everything. The charges it doesn't have are written down again, and
    /// the other iPhone may see the new ones before the old ones go: with an id of its own, it kept the
    /// old one, deleted the new one, and then the old one went too (2026-12-25, independent review).
    /// With the same id and moment they are the same row, and neither deletes the other.
    static func noteRestored(_ old: [Expense], by new: [Expense]) {
        var all: [String: [String]] = [:]
        let stored = answers
        for charge in AnsweredCharges.moved(stored) {
            if let row = AnsweredCharges.gone(stored)[charge] ?? nil { all[charge] = [row] }
        }
        for one in old {
            guard let id = one.fixedID else { continue }
            if one.repeatsMonthly == true { all[AnsweredCharges.original(id)] = [id, AnsweredCharges.stamp(one.date)] }
            // Never the one a stopped series is known by: the new one would stop it.
            if let charge = chargeID(one), id != one.fixedOf { all[charge] = [id, AnsweredCharges.stamp(one.date)] }
        }
        let back = Set(new.compactMap(\.fixedID))
        // Two in a row without opening the app: what the first took away still counts.
        let before = UserDefaults.standard.dictionary(forKey: retiredKey) as? [String: [String]] ?? [:]
        all.merge(before) { now, _ in now }
        // What was changed by hand is from before what was asked for now, and so is a series the backup doesn't have.
        // The rest stays: with the same backup on both iPhones, each could take away the one the other kept (2026-12-25).
        let series = Set(new.filter { $0.repeatsMonthly == true || isStopped($0) }.compactMap(\.fixedID))
        SetAside.save(SetAside.entries.filter { !$0.byHand && ($0.row.fixedOf ?? $0.row.fixedID).map(series.contains) == true })
        UserDefaults.standard.set(all.filter { !back.contains($0.value[0]) }, forKey: retiredKey)
    }

    /// What a backup brings in place of what there is. One that is already here says what the backup says,
    /// and stays: taken away and written again, the other iPhone saw the two at once for a while, took one
    /// for a repeat of the other, and then the one it had kept went too (2026-12-25, independent review).
    static func replace(_ old: [Expense], with new: [Expense], in context: ModelContext) {
        var left = old
        func take(_ isIt: (Expense) -> Bool) -> Expense? { left.firstIndex(where: isIt).map { left.remove(at: $0) } }
        func isAlike(_ one: Expense, _ other: Expense) -> Bool {
            isSame(one.date, other.date) && one.amount == other.amount && one.merchant == other.merchant && one.rawAmount == other.rawAmount
        }
        // One that is here more times than in the backup: the other iPhone would keep the other one, and
        // between the two none would be left. All of those go, and the backup's comes in.
        func isIt(_ one: Expense, _ other: Expense) -> Bool {
            one.fixedID == other.fixedID && (one.fixedID != nil || isAlike(one, other))
        }
        func isRepeated(_ one: Expense) -> Bool { old.filter { isIt($0, one) }.count > new.filter { isIt($0, one) }.count }
        // First the very same, then the other one of the same charge: never one that is another's.
        var waiting: [Expense] = []
        for one in new {
            if isRepeated(one) { rename(one); context.insert(one); continue }
            // Of those of its charge, the one that stays on every iPhone says it: the same backup leaves the same one.
            if chargeID(one) != nil, !isStopped(one),
               let lowest = left.filter({ !isStopped($0) && isOne($0, one) && $0.cameFromWallet == one.cameFromWallet && !isRepeated($0) }).min(by: { rank($0) < rank($1) }),
               let same = take({ $0 === lowest }) {
                same.say(as: one)
                continue
            }
            let same = one.fixedID == nil
                ? take { $0.fixedID == nil && isAlike($0, one) }
                : take { $0.fixedID == one.fixedID && isSame($0.date, one.date) } ?? take { $0.fixedID == one.fixedID }
            if let same { same.say(as: one) } else { waiting.append(one) }
        }
        // Of two alike, the same on every iPhone.
        left.sort { rank($0) < rank($1) }
        for one in waiting {
            if let charge = chargeID(one), let same = take({ chargeID($0) == charge && $0.cameFromWallet == one.cameFromWallet }) {
                same.say(as: one)
            } else {
                rename(one)
                startAgain(one)
                context.insert(one)
            }
        }
        left.forEach(context.delete)
    }

    /// The one a series starts from, brought by the backup with none here: with a fraction of its own, or the two that
    /// two iPhones put in would be told apart by nothing (`FixedTwins`). A smaller one, so it wins over the one it was.
    private static func startAgain(_ one: Expense) {
        guard one.repeatsMonthly == true, !one.cameFromWallet else { return }
        let fraction = one.date.timeIntervalSinceReferenceDate - second(one)
        guard (0.000_005...tieBreakRange.upperBound * 2).contains(fraction) else { return }
        let date = one.date.addingTimeInterval(-fraction * Double.random(in: 0.2...0.8))
        if one.repeatsThrough == one.date { one.repeatsThrough = date }
        one.date = date
    }

    private static func retired(_ of: String, _ its: ChargeName) -> (row: String, date: Date?)? {
        let all = retired
        if let same = all["\(of)|\(its.second)"] { return same }
        return all.first { charge, one in
            guard let old = ChargeName(one.row), ChargeName.parts(of: charge)?.of == of else { return false }
            return old.isSame(day: its.day, second: its.second)
        }?.value
    }

    private static var retired: [String: (row: String, date: Date?)] {
        let stored = UserDefaults.standard.dictionary(forKey: retiredKey) as? [String: [String]] ?? [:]
        return stored.compactMapValues { one in
            guard let row = one.first else { return nil }
            return (row, one.dropFirst().first.flatMap(Double.init).map(Date.init(timeIntervalSinceReferenceDate:)))
        }
    }

    private static func says(_ one: Expense) -> [String?] {
        [PairedSave.Row.text(one.amount), one.currencyMarker, one.merchant, one.displayName, one.card, one.category,
         one.countedAmount.map(PairedSave.Row.text), one.uncountedReason]
    }

    /// What a charge said, and when.
    private struct Said {
        let date: Date
        let words: [String?]

        init(_ one: Expense) { (date, words) = (one.date, says(one)) }
    }

    /// What a series said before now.
    private struct Earlier {
        let words: Set<String>
        let charges: [Said]
        /// The ones corrected by hand, by their own id, and what was written on them.
        let corrected: Set<String>
        var written: [String: String] = [:]
        var writtenBefore: [String: Set<String>] = [:]
    }

    /// What a charge says, in one text, to know later what its original said (`answer(original:)`).
    static func words(_ one: Expense) -> String { says(one).map { $0 ?? "\u{1E}" }.joined(separator: "\u{1F}") }

    /// Written down with what its original said before it was corrected, on a phone that had yet to hear
    /// of it. Without word of that, only another name or category of the same amount counts, as in the
    /// earlier charges: an amount corrected two months in a row is no old price, and when in doubt what
    /// was corrected stays.
    private static func isOutdated(_ copy: Expense, of original: Expense?, after before: Earlier) -> Bool {
        let said = says(copy)
        guard said != original.map(says), copy.fixedID.map(before.corrected.contains) != true else { return false }
        if before.words.contains(words(copy)) { return true }
        guard let original else { return false }
        let now = says(original), sameAmount = said[0] == now[0] && said[1] == now[1] && said[6] == now[6]
        return sameAmount && before.charges.contains { $0.date < copy.date && $0.words == said }
    }

    private static func isAsWritten(_ copy: Expense, of original: Expense?, after before: Earlier) -> Bool {
        guard let original else { return copy.fixedID.map(before.corrected.contains) != true }
        return says(copy) == says(original) || isOutdated(copy, of: original, after: before)
    }

    private static var answers: String { PairedSave.read(AnsweredCharges.key, from: .standard) }

    /// The charges deleted or moved, here or on another iPhone (`AnsweredCharges`).
    private static var answered: [String: String?] {
        AnsweredCharges.gone(answers)
    }

    /// Which charge a row the app wrote down is; `nil` for any other. Read it before deleting the row.
    static func chargeID(_ row: Expense) -> String? {
        guard row.isRepeat == true, let of = row.fixedOf else { return nil }
        return named(row).map { "\(of)|\($0.second)" } ?? key(of, row.date)
    }

    /// Every charge a row stands for, to say that it is there (`AnsweredCharges.restoring`).
    static func charges(of row: Expense) -> [String] {
        if let charge = chargeID(row) { return [charge] }
        guard row.repeatsMonthly == true, let id = row.fixedID else { return [] }
        return [AnsweredCharges.original(id), AnsweredCharges.stopped(id), key(id, row.date)]
    }

    /// The same, of one about to be deleted. `nil` with another one alike next to it (each
    /// iPhone wrote its own): taking one away leaves the other, which is the charge.
    static func onlyChargeID(_ row: Expense, in context: ModelContext) -> String? {
        guard let charge = chargeID(row) else { return nil }
        let of = row.fixedOf
        let siblings = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))
        guard let siblings, !siblings.contains(where: { $0 !== row && !$0.isDeleted && isOne($0, row) }) else { return nil }
        return charge
    }

    /// It was deleted, moved to another day or put back. In the `settle` of its save: both or none.
    static func answer(_ charge: String?, row: String?, gone: Bool, moved: Bool = false) {
        guard let charge else { return }
        let stored = answers
        // Kept is what there is by default: only said of one that had been taken away.
        guard gone || AnsweredCharges.gone(stored)[charge] != nil else { return }
        PairedSave.write(AnsweredCharges.setting(charge, row: row, gone: gone, moved: moved, in: stored, now: .now),
                         to: AnsweredCharges.key, in: .standard)
    }

    /// The original of a series was corrected, deleted or put back by hand: of two phones' that started
    /// the same one, which rules is known by it (`resolveTwins`). `was`: its `words` before the correction.
    /// In the `settle` of its save.
    static func answer(original: Expense, gone: Bool, was: String? = nil) {
        guard let id = original.fixedID else { return }
        guard original.repeatsMonthly == true || isStopped(original) else { return }
        noteOriginal(id, at: original.date, gone: gone, was: was == words(original) ? nil : was)
        // What it says now too: written over by the other iPhone, its charges with this price are of before
        // (2026-12-25, a charge deleted by hand came back).
        if was != nil, was != words(original) {
            PairedSave.write(AnsweredCharges.remembering([words(original)], of: id, in: answers), to: AnsweredCharges.key, in: .standard)
        }
    }

    /// «Dejar de repetir»: the other iPhone's own first charge of the same plan is not to go on by itself.
    /// This very one, told to repeat again: no longer stopped. In the `settle` of its save.
    static func answer(stopped one: Expense) {
        guard let id = one.fixedID else { return }
        let stop = AnsweredCharges.stops(answers)[id]
        if one.repeatsMonthly == true, let stop, isSame(stop, one.date) {
            answer(AnsweredCharges.stopped(id), row: AnsweredCharges.stamp(one.date), gone: false)
        }
        guard isStopped(one), stop.map({ isSame($0, one.date) }) != true else { return }
        PairedSave.write(AnsweredCharges.setting(AnsweredCharges.stopped(id), row: AnsweredCharges.stamp(one.date), gone: true, in: answers, now: .now),
                         to: AnsweredCharges.key, in: .standard)
    }

    /// A charge that takes up the series gives up its name: one moved by hand goes on being that of the day it was
    /// due, or the other iPhone's own of that day came back (2026-12-25).
    static func noteTakenUp(_ one: Expense, as id: String) {
        guard let row = one.fixedID, row != id else { return }
        let stored = answers, moved = AnsweredCharges.moved(stored)
        var days = Set(AnsweredCharges.gone(stored).filter { $0.value == row && moved.contains($0.key) }.keys)
        if isMoved(one), let its = named(one) { days.insert("\(id)|\(its.second)") }
        for day in days.sorted() { answer(day, row: id, gone: true, moved: true) }
    }

    static func withdrawStop(_ id: String) {
        guard let stop = AnsweredCharges.stops(answers)[id] else { return }
        answer(AnsweredCharges.stopped(id), row: AnsweredCharges.stamp(stop), gone: false)
    }

    /// The one a series that was stopped is known by (`stopRepeating`).
    static func isStopped(_ one: Expense) -> Bool { one.isRepeat == true && one.fixedID != nil && one.fixedOf == one.fixedID }

    /// Moved from `before` to the day it is on: neither written down again there nor kept twice.
    /// In the `settle` of its save.
    static func answer(moved one: Expense, from before: Date) {
        // One that says the day it was due on is still that charge, wherever it goes.
        guard named(one) == nil, second(of: before) != second(one) else { return }
        guard let id = one.repeatsMonthly == true ? one.fixedID : one.isRepeat == true ? one.fixedOf : nil else { return }
        // A charge is the day it was due on, never one it stopped at on the way: said of that one too, another
        // that was there for a while was taken for this one, and one of the two went (2026-12-25).
        let charge = key(id, before), stored = answers, moved = AnsweredCharges.moved(stored)
        let due = AnsweredCharges.gone(stored).filter { $0.value != nil && $0.value == one.fixedID && moved.contains($0.key) }.keys
        if due.contains(charge) || (due.isEmpty && isDue(one, on: before)) { answer(charge, row: one.fixedID, gone: true, moved: true) }
        answer(key(id, one.date), row: one.fixedID, gone: false)
    }

    /// Whether a day is one its series falls on: the other iPhone may have moved it here, with its word still
    /// on the way. From another time zone it is worked out some whole hours apart. Without its original
    /// here to ask, or being the original, it is.
    private static func isDue(_ one: Expense, on day: Date, calendar: Calendar = .current) -> Bool {
        guard one.repeatsMonthly != true, let context = one.modelContext, let original = original(of: one, in: context) else { return true }
        // From the month before: by months, the month of `after` counts as done.
        let dates = RecurringSchedule.dates(rule: original.rule, anchor: original.date, day: original.repeatDay, after: day.addingTimeInterval(-40 * 86_400),
                                            through: day.addingTimeInterval(86_400), calendar: calendar)
        return dates.contains { date in
            let apart = abs(second(of: date) - second(of: day))
            return apart <= RecurringSchedule.sameChargeWindow && apart.truncatingRemainder(dividingBy: 3_600) == 0
        }
    }

    /// «Deshacer»: what was deleted is back as it was, also on another day than its own. It is no
    /// correction by hand: said as one, it won over a real one (2026-12-25). In the `settle` of its save.
    static func answer(putBack one: Expense) {
        if one.repeatsMonthly == true { SubscriptionBook.choose(.alone, for: one.fixedID, like: one) }
        if let charge = chargeID(one) {
            let wasCorrected = one.fixedID.map(AnsweredCharges.corrected(answers).contains) == true
            rename(one)
            if wasCorrected { noteCorrection(one) }
            answer(charge, row: one.fixedID, gone: false)
            let stored = answers, moved = AnsweredCharges.moved(stored)
            for (due, row) in AnsweredCharges.gone(stored) where row != nil && row == one.fixedID && due != charge && !moved.contains(due) {
                answer(due, row: row, gone: true, moved: true)
            }
        }
        guard one.repeatsMonthly == true || isStopped(one), let id = one.fixedID,
              AnsweredCharges.originals(answers)[id]?.isGone == true else { return }
        noteOriginal(id, at: one.date, gone: false)
    }

    /// Changed by hand on this iPhone: if the other took it for a repeat meanwhile, the change is handed
    /// over (`SetAside`). Once it is saved. `before`: the day it was on.
    static func keep(changed one: Expense, from before: Date) {
        guard !one.cameFromWallet, let id = one.fixedID, let of = one.repeatsMonthly == true ? id : one.fixedOf else { return }
        SetAside.add([SetAside.entry(one, charge: of == id ? AnsweredCharges.original(id) : named(one) == nil ? key(of, before) : chargeID(one) ?? key(of, before), byHand: true)])
    }

    /// A charge the app wrote down was corrected by hand (`isOutdated`). `was`: its `words` before.
    /// In the `settle` of its save.
    static func answer(corrected copy: Expense, was: String) {
        guard chargeID(copy) != nil, was != words(copy) else { return }
        noteCorrection(copy)
    }

    /// Changed along with others («también en los demás»): what was written by hand on it says this too.
    static func answer(changedAlong copy: Expense) {
        guard chargeID(copy) != nil, let row = copy.fixedID, AnsweredCharges.corrected(answers).contains(row) else { return }
        noteCorrection(copy)
    }

    /// The other iPhone, that had yet to hear of a correction, wrote the series' new price over it: what was
    /// written by hand rules, whichever got here first (2026-12-25).
    private static func bringBackCorrection(_ copy: Expense, of original: Expense?, after before: Earlier) -> Bool {
        guard !copy.cameFromWallet, let written = copy.fixedID.flatMap({ before.written[$0] }), words(copy) != written,
              original.map(words) == words(copy) || before.words.contains(words(copy))
                || copy.fixedID.flatMap({ before.writtenBefore[$0] })?.contains(words(copy)) == true, let said = Words(written, of: copy) else { return false }
        said.put(in: copy)
        return true
    }

    /// From a row's menu, where nothing else changes: whichever of the two it is.
    static func answer(changed one: Expense, was: String) {
        guard was != words(one) else { return }
        answer(original: one, gone: false, was: was)
        answer(corrected: one, was: was)
    }

    static func noteCorrection(_ copy: Expense) {
        let before = AnsweredCharges.correctedWords(answers)
        guard let row = copy.fixedID, before[row] != words(copy) else { return }
        PairedSave.write(AnsweredCharges.setting(AnsweredCharges.correction(row), row: words(copy), gone: false, was: before[row], in: answers, now: .now),
                         to: AnsweredCharges.key, in: .standard)
    }

    /// The day a charge can be moved to: a second off the ones there already, also the deleted ones.
    /// On the very same moment it would be taken for that one written twice, and go.
    static func freeDate(_ date: Date, for row: Expense, in context: ModelContext, calendar: Calendar = .current) -> Date {
        // The first one too: on the moment of a copy of its own, once stopped they were one (2026-12-25).
        guard let of = row.repeatsMonthly == true ? row.fixedID : row.isRepeat == true ? row.fixedOf : nil else { return date }
        let siblings = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))) ?? []
        // Both the day each is on and the one it was due on: an iPhone with an earlier version tells them by the first.
        var used = Set(siblings.filter { $0 !== row }.flatMap { [chargeID($0), key(of, $0.date)].compactMap { $0 } })
        let taken = answered
        if row.repeatsMonthly != true { for (charge, gone) in taken where gone != row.fixedID { used.insert(charge) } }
        // Nor on the moment of one still to be written down: it would be taken for this one, and skipped
        // (2026-12-25). Its own, back where it was, yes.
        if let original = original(of: row, in: context) {
            let dates = RecurringSchedule.dates(rule: original.rule, anchor: original.date, day: original.repeatDay, after: original.date,
                                                through: date.addingTimeInterval(86_400), calendar: calendar)
            for charge in ([original.date] + dates).map({ key(of, $0) }) where (taken[charge] ?? nil) != row.fixedID && charge != chargeID(row) { used.insert(charge) }
        }
        // Never into the next day.
        let step: TimeInterval = calendar.isDate(date, inSameDayAs: date.addingTimeInterval(60)) ? 1 : -1
        var free = date
        while used.contains(key(of, free)) { free += step }
        return free
    }

    /// Back from what was set aside, with what was written on it by hand: of two, it still rules.
    static func noteCorrected(original one: Expense) {
        if let id = one.fixedID { noteOriginal(id, at: one.date, gone: false) }
    }

    /// Corrected twice on the other iPhone, and the first one got here alone: its row went as a repeat, what it said
    /// went over to the one that stays, and only then came word of the second (2026-12-25).
    private static func bringLateCorrections(to copies: [Expense], written: [String: String], before: [String: Set<String>]) -> [Expense] {
        guard !written.isEmpty else { return [] }
        let here = Set(copies.compactMap(\.fixedID))
        return SetAside.entries.compactMap { entry in
            guard !entry.byHand, let id = entry.row.fixedID, !here.contains(id), let last = written[id], let gone = try? Expense(backup: entry.row),
                  words(gone) != last, before[id]?.contains(words(gone)) == true,
                  let stays = copies.first(where: { !$0.cameFromWallet && isOne($0, gone) && words($0) == words(gone) }),
                  let said = Words(last, of: stays) else { return nil }
            said.put(in: stays)
            return stays
        }
    }

    private static func noteOriginal(_ id: String, at date: Date, gone: Bool, was: String? = nil) {
        PairedSave.write(AnsweredCharges.setting(AnsweredCharges.original(id), row: AnsweredCharges.stamp(date), gone: gone, was: was,
                                                 in: answers, now: .now),
                         to: AnsweredCharges.key, in: .standard)
    }

    /// An expense about to be deleted: what to remember of it once it is, read while it is still there.
    struct Deletion {
        /// The row to delete. Of two alike, the one the other iPhone deletes too: if that isn't the one
        /// that was picked, they trade what they say (2026-12-25, independent review).
        let expense: Expense
        private let charge: String?, row: String?
        private let original: (id: String, date: Date)?
        private let corrected: Expense?
        /// The series that goes with it, and what it said: once deleted, the row can't be asked.
        private let ends: (id: String, said: Expense)?
        /// The day it was moved from, with the other iPhone's own still on it: that one is the charge.
        private let leftThere: [String]

        init(_ picked: Expense, in context: ModelContext) {
            let other = twin(ofKept: picked, in: context)
            if let other { trade(picked, other) }
            expense = other ?? picked
            corrected = other?.fixedID.map(AnsweredCharges.corrected(answers).contains) == true && picked.isRepeat == true ? picked : nil
            let mine = expense, stored = answers, moved = AnsweredCharges.moved(stored)
            var only = onlyChargeID(expense, in: context)
            // The other iPhone's own on the day this charge was moved from, and the one that moved is here: that
            // one is the charge. Said to be deleted, it went too (2026-12-25).
            if let charge = only, moved.contains(charge), let mover = AnsweredCharges.gone(stored)[charge] ?? nil, mover != mine.fixedID,
               isHere(mover, in: context) { only = nil }
            let from = AnsweredCharges.gone(stored).filter { moved.contains($0.key) && $0.value != nil && $0.value == mine.fixedID }.keys.sorted()
            leftThere = from.isEmpty ? [] : from.filter { isThere($0, besides: mine, in: context) }
            // What is deleted is the charge of the day it was due on, never of the one it was moved to: said of
            // that one, it took the other iPhone's, that had followed it there (2026-12-25). With the other's
            // own still on its day, no charge is deleted: one of two is.
            if only != nil, let due = from.first { only = leftThere.isEmpty ? due : nil }
            (charge, row) = (only, expense.fixedID)
            let date = expense.date, isLast = (expense.repeatsMonthly == true || isStopped(expense)) && !hasTwin(expense, in: context)
            original = isLast ? expense.fixedID.map { ($0, date) } : nil
            ends = isLast && expense.repeatsMonthly == true ? expense.fixedID.flatMap { id in (try? Expense(backup: mine.backedUp)).map { (id, $0) } } : nil
        }

        /// In the `settle` of its save: both or none.
        func settle() {
            if let corrected { noteCorrection(corrected) }
            answer(charge, row: row, gone: true)
            if let ends { SubscriptionBook.choose(.none, for: ends.id, like: ends.said) }
            // Deleted is deleted: not kept aside either.
            SetAside.forget(charge: charge ?? original.map { AnsweredCharges.original($0.id) }, row: row)
            for one in leftThere { answer(one, row: nil, gone: false) }
            if let original { noteOriginal(original.id, at: original.date, gone: true) }
        }
    }

    /// The others of the same charge, or of the same first charge of a plan, written by another iPhone.
    private static func twins(of one: Expense, in context: ModelContext) -> [Expense] {
        guard !one.cameFromWallet else { return [] }
        if one.repeatsMonthly == true, let id = one.fixedID {
            let all = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true && $0.fixedID == id }))
            return (all ?? []).filter { $0 !== one && !$0.isDeleted && !$0.cameFromWallet && FixedTwins.areTwins($0.date, one.date) }
        }
        guard chargeID(one) != nil else { return [] }
        let of = one.fixedOf
        let all = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))
        return (all ?? []).filter {
            $0 !== one && !$0.isDeleted && !$0.cameFromWallet && isOne($0, one) && $0.fixedID != one.fixedID
        }
    }

    /// The payment came: the other iPhone's own of the same charge goes with this one.
    static func dropTwins(of one: Expense, in context: ModelContext) { twins(of: one, in: context).forEach(context.delete) }

    private static func isHere(_ row: String, in context: ModelContext) -> Bool {
        let id: String? = row
        let all = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedID == id }))
        return (all ?? []).contains { !$0.isDeleted }
    }

    private static func isThere(_ charge: String, besides one: Expense, in context: ModelContext) -> Bool {
        let of = one.fixedOf
        let all = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.fixedOf == of }))
        return (all ?? []).contains { $0 !== one && !$0.isDeleted && chargeID($0) == charge }
    }

    private static func hasTwin(_ one: Expense, in context: ModelContext) -> Bool { !twins(of: one, in: context).isEmpty }

    /// Of one that every iPhone keeps, the one alike they all delete; `nil` if it has none, or isn't it.
    private static func twin(ofKept one: Expense, in context: ModelContext) -> Expense? {
        let others = twins(of: one, in: context)
        if one.repeatsMonthly == true {
            guard let next = others.min(by: { $0.date < $1.date }), one.date < next.date else { return nil }
            if let theirs = next.repeatsThrough { one.repeatsThrough = max(one.repeatsThrough ?? theirs, theirs) }
            return next
        }
        guard let next = others.min(by: { rank($0) < rank($1) }), rank(one) < rank(next) else { return nil }
        return next
    }

    private static func trade(_ one: Expense, _ other: Expense) {
        let mine = Words(one)
        copyWords(from: other, to: one)
        mine.put(in: other)
        // One of them moved: the one that was picked is the one that goes.
        if named(one) != nil, named(other) != nil { (one.date, other.date) = (other.date, one.date) }
    }

    /// Two phones wrote the same charge down and the person corrected one of them (CFE came at
    /// $712, not $640). Which copy goes is decided by its id alone, so every device keeps the same
    /// one; keeping the corrected one instead could, with the correction still on its way, delete
    /// one here and the other there. So the correction moves over (2026-12-24, «Datos a salvo»).
    /// Only when the other is as the app wrote it: with both changed, the one that stays rules.
    /// One with the price of before (`isOutdated`) is not corrected: the new price on the original,
    /// written down here, came back to the old one from the phone that had yet to hear of it.
    /// Whether what stays is now the one corrected by hand.
    private static func carryCorrection(from gone: Expense, to stays: Expense, of original: Expense?, after before: Earlier) -> Bool {
        guard !stays.cameFromWallet, says(gone) != says(stays) else { return false }
        // Of two, the one said to be corrected by hand rules, whatever the other says.
        if !isNoted(gone, before) || isNoted(stays, before) {
            guard isAsWritten(stays, of: original, after: before), !isOutdated(gone, of: original, after: before) else { return false }
            // With no original to compare with, only over a price known to be of before.
            if original == nil, !isOutdated(stays, of: nil, after: before) { return false }
        }
        copyWords(from: gone, to: stays)
        return isNoted(gone, before)
    }

    /// Corrected by hand, as said by whoever did it: the price of a series that this iPhone hasn't heard of
    /// yet looks the same, and taken for one it won over a real correction.
    private static func isNoted(_ one: Expense, _ before: Earlier) -> Bool { one.fixedID.map(before.corrected.contains) == true }

    /// What was written by hand on one that went, on the one that stays (`SetAside`).
    static func handOver(_ gone: Expense, to stays: Expense) { copyWords(from: gone, to: stays) }

    private static func copyWords(from gone: Expense, to stays: Expense) { Words(gone).put(in: stays) }

    private struct Words {
        let amount: Decimal, currencyMarker: String?, merchant: String, displayName: String?, card: String?
        let category: String?, categorySource: String?, countedAmount: Decimal?, uncountedReason: String?

        init(_ one: Expense) {
            (amount, currencyMarker, merchant, displayName, card) = (one.amount, one.currencyMarker, one.merchant, one.displayName, one.card)
            (category, categorySource) = (one.category, one.categorySource)
            (countedAmount, uncountedReason) = (one.countedAmount, one.uncountedReason)
        }

        /// From its `words`. `nil` if they aren't.
        init?(_ text: String, of one: Expense) {
            let said = text.components(separatedBy: "\u{1F}").map { $0 == "\u{1E}" ? nil : $0 }
            guard said.count == 8, let amount = said[0].flatMap({ Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }), let merchant = said[2] else { return nil }
            (self.amount, currencyMarker, self.merchant, displayName, card) = (amount, said[1], merchant, said[3], said[4])
            (category, categorySource) = (said[5], said[5] == one.category ? one.categorySource : said[5] == nil ? Expense.clearedCategory : nil)
            (countedAmount, uncountedReason) = (said[6].flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }, said[7])
        }

        func put(in one: Expense) {
            (one.amount, one.currencyMarker, one.merchant, one.displayName, one.card) = (amount, currencyMarker, merchant, displayName, card)
            (one.category, one.categorySource) = (category, categorySource)
            (one.countedAmount, one.uncountedReason) = (countedAmount, uncountedReason)
        }
    }

    /// Two originals with one `fixedID`: the one `FixedTwins` picks stays, with the furthest
    /// `repeatsThrough` of both, and the other goes. With the same exact date both stay: what
    /// differs then is likely an edit, and deleting either could, on another device, delete the
    /// other one too (independent review). Two that may be one payment on different days both stay: one is
    /// from before a backup, about to go by itself, and keeping it lost the series (2026-12-25). Returns the gone.
    private static func resolveTwins(_ originals: [Expense], in context: ModelContext, aside: inout [SetAside.Entry],
                                     said: inout [String: Set<String>]) -> Set<ObjectIdentifier> {
        var gone = Set<ObjectIdentifier>()
        func drop(_ twin: Expense) {
            if let id = twin.fixedID { aside.append(SetAside.entry(twin, charge: AnsweredCharges.original(id))) }
            context.delete(twin)
        }
        let groups = Dictionary(grouping: originals.filter { $0.fixedID != nil }, by: { $0.fixedID ?? "" })
        let notes = AnsweredCharges.originals(answers), moved = AnsweredCharges.moved(answers)
        // The first charge was moved on one iPhone, and the other had its own on the day it was: that one goes.
        func isLeft(_ one: Expense) -> Bool { one.fixedID.map { moved.contains(key($0, one.date)) } == true && !one.cameFromWallet }
        for twins in groups.values where twins.contains(where: isLeft) {
            guard let stays = twins.filter({ !isLeft($0) }).min(by: { $0.date < $1.date }) else { continue }
            for one in twins.filter(isLeft) {
                if let theirs = one.repeatsThrough { stays.repeatsThrough = max(stays.repeatsThrough ?? theirs, theirs) }
                drop(one)
                gone.insert(ObjectIdentifier(one))
            }
        }
        for twins in groups.values.map({ $0.filter { !gone.contains(ObjectIdentifier($0)) } }).flatMap(sameStart) where twins.count > 1 {
            guard let keep = FixedTwins.keeper(twins.map(\.date)) else { continue }
            let all = Set(twins.map(words))
            // The one corrected by hand rules, whichever stays.
            if let id = twins[keep].fixedID, let note = notes[id], !note.isGone, !twins[keep].cameFromWallet,
               let corrected = twins.first(where: { isSame($0.date, note.date) }), corrected !== twins[keep] {
                copyWords(from: corrected, to: twins[keep])
            }
            // What the other one said is of before too, also in the charges written down with it.
            if all.count > 1, let id = twins[keep].fixedID { said[id] = all.subtracting([words(twins[keep])]) }
            let furthest = twins.compactMap(\.repeatsThrough).max()
            for (index, twin) in twins.enumerated() where index != keep {
                // A payment that was made is never deleted: it only stops repeating, as one more
                // charge of the one that stays (2026-12-24, «Datos a salvo»).
                // Nor one of another day: two iPhones went on from a different payment of the same thing (2026-12-25).
                if twin.cameFromWallet || !FixedTwins.areTwins(twin.date, twins[keep].date) {
                    stopRepeating(twin)
                    twin.fixedID = asCharge(twin)
                } else {
                    drop(twin)
                }
                gone.insert(ObjectIdentifier(twin))
            }
            if let furthest { twins[keep].repeatsThrough = furthest }
        }
        leaveOne(of: originals.filter { !gone.contains(ObjectIdentifier($0)) }).forEach { gone.insert(ObjectIdentifier($0)) }
        return gone
    }

    /// Of one the person chose to be written down by the app, exactly one repeats, however far apart they are: the last
    /// one of the rule last chosen, so nothing already lived is written again. If it is the one about to go with a
    /// backup, the series goes on from another (`ChargeWays`). Returns the ones that no longer do (2026-12-25).
    private static func leaveOne(of originals: [Expense]) -> [Expense] {
        let chosen = Subscription.everyone(SubscriptionBook.stored).filter { $0.way == .alone }
        return chosen.flatMap { one -> [Expense] in
            let its = originals.filter { $0.fixedID == one.id.uuidString }
            let ruled = its.filter { $0.rule == one.current.repeatRule }
            guard its.count > 1, let stays = (ruled.isEmpty ? its : ruled).max(by: { $0.date < $1.date }) else { return [] }
            let others = its.filter { !isSame($0.date, stays.date) }
            stays.repeatsThrough = its.compactMap(\.repeatsThrough).max()
            for other in others {
                stopRepeating(other)
                other.fixedID = asCharge(other)
            }
            return others
        }
    }

    /// Days apart and with nothing that tells them apart, they may be one payment, before and after a backup.
    /// Another payment of the series says something else, or came about a month away.
    /// So does another charge of its own rule: two iPhones that each changed how it is noted went on from different
    /// ones, and both kept writing (2026-12-25).
    private static func mayBeOne(_ one: Expense, _ other: Expense) -> Bool {
        let (first, last) = one.date < other.date ? (one, other) : (other, one)
        return one.rawAmount == other.rawAmount && one.rawNotice == other.rawNotice
            && last.date.timeIntervalSince(first.date) < 20 * 86_400
            && !RecurringSchedule.dates(rule: first.rule, anchor: first.date, day: first.repeatDay, after: first.date.addingTimeInterval(3_600),
                                        through: last.date.addingTimeInterval(1)).contains { abs($0.timeIntervalSince(last.date)) < 2 }
    }

    /// The ones to leave one of, together.
    private static func sameStart(_ originals: [Expense]) -> [[Expense]] {
        originals.sorted { $0.date < $1.date }.reduce(into: []) { all, one in
            if let first = all.last?.first, FixedTwins.areTwins(first.date, one.date) || !mayBeOne(first, one) {
                all[all.count - 1].append(one)
            } else {
                all.append([one])
            }
        }
    }

    /// Two phones' originals of one plan are told apart by less than a millisecond (`tieBreakRange`).
    private static func isSame(_ one: Date, _ other: Date) -> Bool { FixedTwins.isSame(one, other) }

    /// The first charge of a plan both phones started, deleted on the other one: this phone's goes too,
    /// or the whole series would come back. Never the very one that was deleted, which may have been
    /// put back since, nor one paid with Wallet.
    private static func dropDeleted(_ originals: [Expense], in context: ModelContext) -> Set<ObjectIdentifier> {
        // Of one with a way chosen, that says whether it goes on: an old «it stopped» turned off one noted by itself
        // again, also on a single iPhone (2026-12-25).
        let chosen = SubscriptionBook.ways
        let notes = AnsweredCharges.originals(answers), stops = AnsweredCharges.stops(answers).filter { chosen[$0.key] == nil }
        func isOther(_ one: Expense, _ date: Date?) -> Bool {
            date.map { !isSame(one.date, $0) && abs(one.date.timeIntervalSince($0)) < 0.001 } == true
        }
        let gone = originals.filter { one in
            guard let id = one.fixedID, !one.cameFromWallet else { return false }
            return isOther(one, notes[id].flatMap { $0.isGone ? $0.date : nil }) || (one.repeatsMonthly == true && isOther(one, stops[id]))
        }
        for one in gone {
            // Told to stop on the other one: this one stops too, and of the two one is left (`resolveTwins`).
            if one.fixedID.map({ isOther(one, notes[$0].flatMap { $0.isGone ? $0.date : nil }) }) == true { context.delete(one) } else { stopRepeating(one) }
        }
        return Set(gone.map(ObjectIdentifier.init))
    }

    /// The fixed expenses set up to start on a day that has now come: their first charge is
    /// logged, and from then on they repeat like any other. Returns how many started and the
    /// plans done, to take out of the settings once saved.
    private static func start(dueBy now: Date, in context: ModelContext,
                              calendar: Calendar) throws -> (started: Int, done: Set<UUID>) {
        let due = FixedPlan.saved.filter { $0.firstDate <= now }
        guard !due.isEmpty else { return (0, []) }
        var started = 0
        let chosen = SubscriptionBook.ways
        let notes = AnsweredCharges.originals(answers), stops = AnsweredCharges.stops(answers).filter { chosen[$0.key] == nil }
        for plan in due {
            if let stop = stops[plan.id.uuidString], abs(stop.timeIntervalSince(plan.firstDate)) < 0.001 { continue }
            // Started and deleted on the other phone before this one got to it.
            if let note = notes[plan.id.uuidString], note.isGone, abs(note.date.timeIntervalSince(plan.firstDate)) < 0.001 { continue }
            // Another phone may have started it already, and iCloud brought it here: by the
            // plan's id, or (started before ids) by merchant and first date.
            let id: String? = plan.id.uuidString
            let merchant = plan.merchant, day = plan.firstDate
            var byID = FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true && $0.fixedID == id })
            byID.fetchLimit = 1
            var byDate = FetchDescriptor<Expense>(predicate: #Predicate {
                $0.repeatsMonthly == true && $0.merchant == merchant && $0.date == day
            })
            byDate.fetchLimit = 1
            guard try context.fetch(byID).isEmpty, try context.fetch(byDate).isEmpty else { continue }
            let first = original(from: plan, calendar: calendar)
            // Started before the backup, it is the same one again (`noteRestored`).
            if let before = retired[AnsweredCharges.original(plan.id.uuidString)]?.date, FixedTwins.areTwins(before, plan.firstDate) {
                (first.date, first.repeatsThrough) = (before, before)
            }
            context.insert(first)
            started += 1
        }
        return (started, Set(due.map(\.id)))
    }

    /// A copy's original and day. Whole seconds: an original started from a plan carries a
    /// fraction of a millisecond of its own (`original(from:)`), and its copies with it.
    private static func key(_ id: String, _ date: Date) -> String {
        AnsweredCharges.id(of: id, date: date)
    }

    /// Up to half a millisecond added to a plan's first date: two devices starting the same plan
    /// make originals that can be told apart, so both keep the same one (`FixedTwins`).
    static let tieBreakRange: ClosedRange<Double> = 0.000_001...0.000_5

    /// The first charge of a fixed expense, which every later copy repeats.
    static func original(from plan: FixedPlan, calendar: Calendar = .current) -> Expense {
        let date = plan.firstDate.addingTimeInterval(Double.random(in: tieBreakRange))
        let expense = Expense(amount: plan.value, currencyMarker: plan.currency, merchant: plan.merchant,
                              card: plan.card, date: date, category: plan.category)
        expense.repeatsMonthly = true
        if plan.counts == false { expense.markUncounted(.reimbursed) }
        // The plan's id: two devices starting the same plan make one fixed expense, not two.
        expense.fixedID = plan.id.uuidString
        // Its own date, fraction included: a weekly rule would otherwise repeat it the same day.
        expense.repeatsThrough = date
        expense.repeatRule = plan.rule
        if plan.repeatRule.kind == .months {
            // The day asked for («31»), not the first date's, which a short month cut back.
            expense.repeatDay = plan.day ?? calendar.component(.day, from: plan.firstDate)
        }
        return expense
    }

    // MARK: Changing one by hand

    /// Where a fixed expense saved in the sheet repeats from (2026-11-02, second audit).
    ///
    /// Just marked: from the last charge that already came, so months already lived (maybe
    /// logged by hand) aren't backfilled and this month's still to come is logged (Netflix of
    /// Oct 25 marked on Nov 10: Nov 25 comes; it skipped it when it started from Nov 10).
    /// Already repeating: never before its own date, so moving the date doesn't log a copy on
    /// the same day as the original.
    static func repeatsThrough(for date: Date, rule: RepeatRule, day: Int?, wasRepeating: Bool,
                               current: Date?, now: Date = AppClock.now, calendar: Calendar = .current) -> Date {
        guard wasRepeating else {
            return RecurringSchedule.lastCharge(rule: rule, anchor: date, day: day, through: now, calendar: calendar)
        }
        return max(current ?? date, date)
    }

    // MARK: Stopping and finding the original

    /// `id` is given up by the first of a series that goes on from another of its charges: the new one says which
    /// series it was, so if iCloud leaves it on the row that does repeat, it is known whose first it is.
    static func noLongerFirst(of id: String?) -> String {
        [id, UUID().uuidString].compactMap { $0 }.joined(separator: "~")
    }

    /// The same of one that started a series by itself while its first expense was on its way: it is the charge of that
    /// day, and with the other iPhone's own of it only one stays (2026-12-26).
    static func asCharge(_ one: Expense, of series: String? = nil) -> String {
        let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: one.date) ?? one.date
        guard !one.cameFromWallet, let of = series ?? one.fixedID, tieBreakRange.contains(one.date.timeIntervalSince(nine)) else {
            return noLongerFirst(of: series ?? one.fixedID)
        }
        return ChargeName(due: one.date, own: "\(UUID().uuidString)~\(of)", calendar: .current).id
    }

    static func seriesOnceIts(_ id: String?) -> String? {
        guard let id, let end = id.firstIndex(of: "~") else { return nil }
        return ChargeName(id) == nil ? String(id[..<end]) : String(id[id.index(after: end)...])
    }

    /// «Dejar de repetir»: what's to come stops, and the original keeps counting as the fixed
    /// charge it was (2026-11-02, second audit: rent of $8,000 turned into everyday spending on
    /// the 10th and «Hoy puedes gastar» dropped by $5,333 at once). It becomes like one of its
    /// copies, of itself, so it logs nothing more.
    static func stopRepeating(_ original: Expense) {
        let id = original.fixedID ?? UUID().uuidString
        original.fixedID = id
        original.repeatsMonthly = nil
        original.repeatsThrough = nil
        original.repeatDay = nil
        original.repeatRule = nil
        original.isRepeat = true
        original.fixedOf = id
    }

    /// The fixed expense a copy came from: by its id first; by merchant and amount only for a
    /// copy from before ids (two fixed expenses with one name and amount are told apart).
    static func original(of copy: Expense, in context: ModelContext) -> Expense? {
        guard copy.isRepeat == true else { return nil }
        if let of = copy.fixedOf {
            let id: String? = of
            var descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true && $0.fixedID == id })
            descriptor.fetchLimit = 1
            return (try? context.fetch(descriptor))?.first
        }
        let merchant = copy.merchant, amount = copy.amount
        let candidates = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate {
            $0.repeatsMonthly == true && $0.merchant == merchant
        }))
        return candidates?.first { $0.amount == amount }
    }
}
