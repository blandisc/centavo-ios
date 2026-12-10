import Foundation

/// The most-used order of categories, taken once a day (owner, 2026-12-09): every expense sheet
/// of the same day shows them in the same place, even after saving one that would climb. A new
/// day (or a new launch) takes it again from the history.
public struct CategoryOrderMemo: Sendable {
    private var day: String?
    private var order: [String] = []

    public init() {}

    /// The order kept for `day`, or `fresh` when the day changed (and then kept).
    public mutating func order(for day: String, fresh: [String]) -> [String] {
        if self.day == day { return order }
        self.day = day
        order = fresh
        return fresh
    }

    /// The order already taken today, if any: shown before the history is read.
    public func kept(for day: String) -> [String]? {
        self.day == day ? order : nil
    }
}
