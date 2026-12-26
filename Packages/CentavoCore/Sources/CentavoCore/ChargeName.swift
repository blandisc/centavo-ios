import Foundation

/// What a charge the app writes down is known by: the day it was due on, inside its own id (2026-12-25).
///
/// It was told by the day it is on, and moving it made it another one: which it had been was said in a
/// note that travels by another road, and may arrive later or never. Now nothing done to it changes it.
///
/// Two iPhones that each write the same charge make two rows, and iCloud keeps both: one has to go, the same
/// on both. So the id also has a part of its own, and the lowest stays. One written again (a backup, «Deshacer»)
/// takes a lower one than it had: wherever the old one still is, the new one is the one that stays.
///
/// The rows from before have a bare `UUID`, and are never written again for this.
public struct ChargeName: Equatable, Sendable {
    public let turn: Int
    /// The calendar day it was due on, wherever it was written: «2026-12-05».
    public let day: String
    /// The moment it was worked out for, in whole seconds, as the notes tell charges (`AnsweredCharges.id`).
    public let second: Int
    public let own: String

    static let firstTurn = 9

    public init(due: Date, own: String, calendar: Calendar) {
        (turn, day, second, self.own) = (Self.firstTurn, Self.day(of: due, calendar: calendar), Int(due.timeIntervalSinceReferenceDate.rounded(.down)), own)
    }

    private init(turn: Int, day: String, second: Int, own: String) {
        (self.turn, self.day, self.second, self.own) = (turn, day, second, own)
    }

    /// `nil`: from before, or not a charge the app wrote.
    public init?(_ id: String?) {
        guard let id, id.hasPrefix("#") else { return nil }
        let parts = id.dropFirst().split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, let turn = Int(parts[0]), !parts[2].isEmpty else { return nil }
        let when = parts[1].split(separator: "@")
        guard when.count == 2, let second = Int(when[1]) else { return nil }
        self.init(turn: turn, day: String(when[0]), second: second, own: String(parts[2]))
    }

    /// Below any `UUID`, and the ones written again below the first.
    public var id: String { "#\(turn)|\(day)@\(second)|\(own)" }

    public func again(own: String) -> ChargeName { ChargeName(turn: max(0, turn - 1), day: day, second: second, own: own) }

    public var due: Date { Date(timeIntervalSinceReferenceDate: Double(second)) }

    public func isSame(day: String?, second: Int) -> Bool { self.day == day || Self.isNear(self.second, second) }

    public static func day(of date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        func two(_ n: Int?) -> String { (n ?? 0) < 10 ? "0\(n ?? 0)" : "\(n ?? 0)" }
        return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))"
    }

    /// The same moment worked out from another time zone or across a clock change: a few half hours apart, to the second.
    public static func isNear(_ one: Int, _ other: Int) -> Bool {
        let apart = abs(one - other)
        return apart <= Int(RecurringSchedule.sameChargeWindow) && apart % 1_800 == 0
    }

    /// A charge of a series, as the notes tell it: `serie|segundo`.
    public static func parts(of charge: String) -> (of: String, second: Int)? {
        guard let bar = charge.lastIndex(of: "|"), let second = Int(charge[charge.index(after: bar)...]) else { return nil }
        return (String(charge[..<bar]), second)
    }
}

/// Which charges, said in different ways, are one: from two time zones the same day is worked out hours apart.
/// Each goes by the name of the first one said.
public struct SameCharges {
    private struct One {
        let name: String
        var days: Set<String>, near: Set<Int>, exact: Set<Int>
    }
    private var all: [String: [One]] = [:]

    public init() {}

    private func index(_ of: String, _ second: Int, _ day: String?, _ joins: Bool) -> Int? {
        let list = all[of] ?? []
        if let same = list.firstIndex(where: { $0.exact.contains(second) }) { return same }
        guard joins else { return nil }
        return list.firstIndex { one in
            day.map(one.days.contains) == true || one.near.contains { ChargeName.isNear($0, second) }
        }
    }

    /// `joins`: surely the charge of that day. One from before that may have been moved there only is by its very second.
    public mutating func add(_ of: String, _ second: Int, day: String?, joins: Bool) {
        if let at = index(of, second, day, joins) {
            all[of]?[at].exact.insert(second)
            guard joins else { return }
            all[of]?[at].near.insert(second)
            if let day { all[of]?[at].days.insert(day) }
        } else {
            all[of, default: []].append(One(name: "\(of)|\(second)", days: joins ? Set([day].compactMap { $0 }) : [], near: joins ? [second] : [], exact: [second]))
        }
    }

    public func name(_ of: String, _ second: Int, day: String? = nil, joins: Bool = false) -> String {
        index(of, second, day, joins).flatMap { all[of]?[$0].name } ?? "\(of)|\(second)"
    }

    public func name(_ charge: String) -> String {
        ChargeName.parts(of: charge).map { name($0.of, $0.second) } ?? charge
    }
}
