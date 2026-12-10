import SwiftUI

extension Theme.Space {
    /// 3 pt. Extra gap between the lines of a paragraph in the Wallet guide (`lineSpacing`).
    static let guideLine: CGFloat = 3
}

extension Theme.Size {
    /// Scaled. The height of every tile of «Pagos y categorías» (as wide as the expense sheet's,
    /// `categoryGridMinimum`: three across): a symbol and two lines of name.
    static let catalogTileHeight: CGFloat = 78
    /// The width of «Cuándo»'s calendar card on wide screens (open Duo, iPad): a month, no more.
    static let calendarCard: CGFloat = 380
    /// Its height: the title and six weeks of the month, none cut (a popover sizes to the
    /// picker's smaller ideal and dropped the last week).
    static let calendarCardHeight: CGFloat = 440
}

extension Theme.Size {
    /// The budget sheet's drawing of «Se acumula» / «Se reparte» (`AllowanceExplainer`): its
    /// whole height, the tallest bar, the amount that bar stands for and a coin.
    static let explainerHeight: CGFloat = 124
    static let explainerBars: CGFloat = 76
    static let explainerScale: CGFloat = 160
    static let explainerCoin: CGFloat = 16
}

extension Theme.Motion {
    /// The toy week of the budget sheet, one day after another.
    enum Explainer {
        /// Seconds before the week starts, each day's beat, before a coin leaves and while it
        /// travels. It plays once and rests on its end.
        /// Slow enough to read each line (owner, 2026-10-29).
        static let start: Double = 1.2
        static let dayBeat: Double = 1.8
        static let coinWait: Double = 0.1
        static let travelTime: Double = 1.3
        /// How often a wait looks whether it was paused or resumed.
        static let tick: Double = 0.1
        /// A day filling or an outline growing.
        static let fill: Animation = .smooth(duration: 0.8)
        /// A coin going to its day: smooth, no bounce.
        static let travel: Animation = .smooth(duration: 1.2)
    }
}

extension Theme.Motion {
    /// «Restaurar un respaldo» asked by the welcome (Ajustes › Respaldo diario opened by itself).
    enum Restore {
        /// Seconds after «Respaldo diario» appears before the file picker is asked for: the
        /// Ajustes sheet rising and the push into it are done by then. Asked during them, UIKit
        /// dropped the picker (2026-11-19).
        static let afterArrival: Double = 0.7
        /// Seconds between turning a stuck picker flag off and on again, so SwiftUI sees both.
        static let pickerReset: Double = 0.1
    }
}
