import Foundation

/// The example that explains the two rules of «Hoy puedes gastar» on the budget sheet, with the
/// person's own amount a day (P1, 2026-12-22): today leaves something over, and it goes whole to
/// tomorrow (`.carry`) or is shared by the days left (`.spread`).
///
/// Only for the drawing: the real figures come from `BudgetPace`. Every figure is whole money and
/// adds up exactly.
public struct LeftoverExample: Equatable, Sendable {
    /// What a day may spend, as the example draws it.
    public let perDay: Decimal
    /// What today leaves over: about a third of the day.
    public let left: Decimal
    /// What each day after today gets.
    public let each: Decimal
    /// How many days get it.
    public let days: Int
    public let mode: AllowanceMode

    /// What today spent.
    public var spent: Decimal { perDay - left }

    /// `perDay` under 10 (a tiny budget, or none typed yet) uses 100. `daysAfter` is how many days
    /// of the month come after today; on the last one the example uses a whole month's.
    public init(perDay: Decimal, daysAfter: Int, mode: AllowanceMode) {
        let day = Self.whole(perDay)
        let base = day < 10 ? Decimal(100) : day
        let third = max(Self.whole(base * Decimal(3) / Decimal(10)), 1)
        self.perDay = base
        self.mode = mode
        switch mode {
        case .carry:
            days = 1
            each = third
            left = third
        case .spread:
            // No more days than whole money there is to share.
            let sharing = min(daysAfter > 0 ? daysAfter : 29, NSDecimalNumber(decimal: third).intValue)
            days = max(sharing, 1)
            each = Self.whole(third / Decimal(days))
            left = each * Decimal(days)
        }
    }

    /// What the `index`-th day after today may spend (1 is tomorrow).
    public func allowance(after index: Int) -> Decimal {
        index <= days ? perDay + each : perDay
    }

    private static func whole(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output
    }
}
