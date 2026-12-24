import Foundation

/// A day as the person reads it, «2026-12-15», with no hour and no time zone (2026-12-24): kept as a
/// moment, a charge changed its day in Japan, and what had been said of it was asked again.
public struct SavedDay: Codable, Hashable, Comparable, Sendable {
    public let text: String

    public init(_ date: Date, calendar: Calendar = .current) {
        // Always the Gregorian one, whatever calendar the phone shows.
        var plain = Calendar(identifier: .gregorian)
        plain.timeZone = calendar.timeZone
        let parts = plain.dateComponents([.year, .month, .day], from: date)
        text = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        text = try container.decode(String.self)
        guard let parts = Self.parts(text), (1970...2200).contains(parts.year ?? 0), Self.date(parts, in: .current) != nil else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    public static func < (one: SavedDay, other: SavedDay) -> Bool { one.text < other.text }

    /// Its first moment.
    public func start(in calendar: Calendar = .current) -> Date {
        noon(in: calendar).map { calendar.startOfDay(for: $0) } ?? .distantPast
    }

    /// A charge is a day, not an hour, and noon is the same day after a change of time.
    public func noon(in calendar: Calendar = .current) -> Date? {
        Self.parts(text).flatMap { Self.date($0, in: calendar) }
    }

    private static func parts(_ text: String) -> DateComponents? {
        let numbers = text.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: 12)
    }

    private static func date(_ parts: DateComponents, in calendar: Calendar) -> Date? {
        var plain = Calendar(identifier: .gregorian)
        plain.timeZone = calendar.timeZone
        return plain.date(from: parts)
    }
}
