import SwiftUI

extension Theme.Space {
    /// 3 pt. Extra gap between the lines of a paragraph in the Wallet guide (`lineSpacing`).
    static let guideLine: CGFloat = 3
}

extension Theme.Size {
    /// Scaled. The height of every tile of «Pagos y categorías» (as wide as the expense sheet's,
    /// `categoryGridMinimum`: three across): a symbol and two lines of name.
    static let catalogTileHeight: CGFloat = 84
    /// The width of «Cuándo»'s calendar card on wide screens (open Duo, iPad): a month, no more.
    static let calendarCard: CGFloat = 380
    /// Its height: the title and six weeks of the month, none cut (a popover sizes to the
    /// picker's smaller ideal and dropped the last week).
    static let calendarCardHeight: CGFloat = 440
}

extension Theme.Size {
    /// The budget sheet's drawing of «Se acumula» / «Se reparte» (`AllowanceExplainer`): its whole
    /// height, a day's column, and the least a share is drawn at.
    static let explainerHeight: CGFloat = 132
    static let explainerBars: CGFloat = 70
    static let explainerSliver: CGFloat = 3
}

extension Theme.Motion {
    /// The budget sheet's example: today spends, then what was left over goes on. Once.
    enum Explainer {
        /// Seconds before each step: time to read the one before.
        static let beat: Double = 0.7
        /// A column filling or growing: smooth, no bounce.
        static let fill: Animation = .smooth(duration: 0.8)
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
