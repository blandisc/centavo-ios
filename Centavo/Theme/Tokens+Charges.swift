import SwiftUI

// Measures of the charges in the calendar and of the subscriptions' sheets (SU2, 2026-12-24).

extension Theme.Size {
    /// A calendar cell in a month with charges: the day on top, its icon under it.
    static let chargeCell: CGFloat = 54
    /// The icon of a charge in a cell, and the one of a day with two.
    static let chargeSymbol: CGFloat = 15
    static let chargeSymbolPair: CGFloat = 12
    /// As large as they get with large type: two still fit in a cell of the smallest iPhone.
    static let chargeSymbolLargest: CGFloat = 20
    static let chargeSymbolPairLargest: CGFloat = 14
    /// The check or the «?» at the cell's corner.
    static let chargeMark: CGFloat = 8
    static let chargeAsk: CGFloat = 11
    /// The subscription's own symbol, leading its sheet.
    static let subscriptionTile: CGFloat = 56
    static let subscriptionSymbol: CGFloat = 26
    /// The point that ties the opened day to its cell.
    static let openedPointer: CGFloat = 12
    /// Charges listed before «Ver todos».
    static let chargesShown = 5
    /// Scaled. A charge to come on the line of the expense that repeats.
    static let timelineDot: CGFloat = 12
}

extension Theme.Space {
    /// Between the day, the icon and the edges of a cell.
    static let chargeCell: CGFloat = 5
    static let chargePair: CGFloat = 3
}
