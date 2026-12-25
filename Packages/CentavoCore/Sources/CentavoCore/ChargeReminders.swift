import Foundation

/// Whether the person wants to hear of a charge before it comes (AV-A, 2026-12-24), by the charge's
/// own id: the one it keeps whether it waits for its payment or is written down by the app.
///
/// Kept apart from the charges, in the synced settings: a version of the app that doesn't know it
/// opens the same charges, untouched.
public struct ReminderChoice: Codable, Hashable, Sendable {
    public let id: String
    public var isOn: Bool
    /// When it was said: between two phones the newest stays.
    public var at: Date

    public init(id: String, isOn: Bool, at: Date) {
        self.id = id
        self.isOn = isOn
        self.at = at
    }

    public static let key = "avisosDeCobro"

    public static func decode(_ stored: String) -> [String: ReminderChoice] {
        LenientList.decode(ReminderChoice.self, from: stored).items.reduce(into: [:]) { all, one in
            guard let old = all[one.id] else { all[one.id] = one; return }
            all[one.id] = newest(old, one)
        }
    }

    public static func encode(_ choices: [String: ReminderChoice], keepingUnreadFrom stored: String = "") -> String {
        LenientList.encode(choices.values.sorted { $0.id < $1.id }, keepingUnreadFrom: stored)
    }

    /// `isOn` said now of `id`, later than whatever was said before, whatever the clock.
    public static func setting(_ id: String, to isOn: Bool, in stored: String, now: Date) -> String {
        var all = decode(stored)
        all[id] = ReminderChoice(id: id, isOn: isOn, at: max(now, all[id]?.at.addingTimeInterval(1) ?? now))
        return encode(all, keepingUnreadFrom: stored)
    }

    /// Two phones' as one.
    public static func join(_ mine: String, _ theirs: String) -> String {
        guard LenientList.isList(theirs) else { return mine }
        guard LenientList.isList(mine) else { return theirs }
        let both = decode(mine).merging(decode(theirs), uniquingKeysWith: newest)
        return both == decode(theirs) ? theirs : encode(both, keepingUnreadFrom: theirs)
    }

    /// The same moment: the one that warns, or the two phones would never agree.
    private static func newest(_ one: ReminderChoice, _ other: ReminderChoice) -> ReminderChoice {
        if one.at == other.at { return one.isOn ? one : other }
        return one.at > other.at ? one : other
    }
}

/// When each charge is told, and which are told together. Days, never moments: the iPhone says it
/// at nine in the morning of wherever it is.
public enum ChargeReminders {
    /// Nine in the morning.
    public static let hour = 9
    /// What iOS keeps waiting for one app is 64: the soonest go in, with room to spare.
    static let most = 50

    /// The ones that come once a year are the ones forgotten, and there is something to decide.
    public static func isYearly(_ rule: RepeatRule) -> Bool { rule == .months(12) }

    /// How many days before.
    public static func lead(for rule: RepeatRule) -> Int { isYearly(rule) ? 7 : 1 }

    /// A charge to tell and the days it comes, oldest first.
    public struct Charge: Equatable, Sendable {
        public let id: String
        public let lead: Int
        public let dues: [Date]
        /// When the notice was asked for, or its day last moved. A yearly one asked for with less than
        /// its week left is told the day before, or that same morning (`plan`).
        public let since: Date

        public init(id: String, lead: Int, dues: [Date], since: Date = .distantPast) {
            self.id = id
            self.lead = lead
            self.dues = dues
            self.since = since
        }
    }

    /// One notification: the charges of one day, told the same number of days before.
    public struct Reminder: Equatable, Sendable {
        /// The day it sounds.
        public let day: SavedDay
        /// The day they are charged.
        public let due: SavedDay
        public let lead: Int
        /// The charges, in the order they came.
        public let charges: [String]

        /// The same for the same day, so a change replaces it instead of adding another.
        public var id: String { "cobro-\(due.text)-\(lead)" }

        /// Year, month, day and hour, with no time zone: wherever the iPhone is that morning.
        public var fires: DateComponents {
            let numbers = day.text.split(separator: "-").compactMap { Int($0) }
            guard numbers.count == 3 else { return DateComponents() }
            return DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: ChargeReminders.hour)
        }
    }

    private static func morning(_ lead: Int, before due: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .day, value: -lead, to: Subscription.noon(of: due, calendar: calendar))
            .flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
    }

    /// What is still to be told after `now`, the soonest first. Each charge's next one goes in before
    /// any charge's second: a weekly one never leaves a yearly one out.
    ///
    /// One told a week before is told later only if it was asked for once that morning had gone by:
    /// told by when it was asked and not by `now`, or it would sound again the day before.
    public static func plan(_ charges: [Charge], now: Date, calendar: Calendar = .current) -> [Reminder] {
        struct Told { let charge: String, day: SavedDay, due: SavedDay, lead: Int, turn: Int }
        var told: [Told] = []
        for charge in charges {
            var turn = 0
            for due in charge.dues {
                let leads = charge.lead > 1 ? [charge.lead, 1, 0] : [charge.lead]
                let mornings = leads.compactMap { lead in morning(lead, before: due, calendar: calendar).map { (lead: lead, moment: $0) } }
                guard let one = leads.count == 1 ? mornings.first : mornings.first(where: { $0.moment > charge.since }),
                      one.moment > now else { continue }
                told.append(Told(charge: charge.id, day: SavedDay(one.moment, calendar: calendar), due: SavedDay(due, calendar: calendar),
                                 lead: one.lead, turn: turn))
                turn += 1
            }
        }
        var reminders: [Reminder] = []
        var isFirst: [Bool] = []
        for (key, group) in Dictionary(grouping: told, by: { [$0.due.text, String($0.lead)] }).sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) {
            guard let one = group.first, key.count == 2 else { continue }
            var seen = Set<String>()
            reminders.append(Reminder(day: one.day, due: one.due, lead: one.lead,
                                      charges: group.map(\.charge).filter { seen.insert($0).inserted }))
            isFirst.append(group.contains { $0.turn == 0 })
        }
        let soonest = reminders.indices.sorted {
            isFirst[$0] == isFirst[$1] ? (reminders[$0].day, reminders[$0].id) < (reminders[$1].day, reminders[$1].id) : isFirst[$0]
        }
        return soonest.prefix(most).map { reminders[$0] }.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
    }
}
