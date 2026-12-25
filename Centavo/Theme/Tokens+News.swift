import SwiftUI

// Measures of «Novedades» (2026-12-25): the sheet with what is new, whose example plays each one
// once over its row.

extension Theme.Size {
    /// The sheet's height before it is measured.
    static let newsLeast: CGFloat = 560
    /// What its button takes under the ticket.
    static let newsActions: CGFloat = 72
    /// The column of the symbols in the sheet.
    static let newsIcon: CGFloat = 24
    /// How far down a line of the ticket starts as it prints.
    static let newsRise: CGFloat = 12
}

extension Theme.Motion {
    enum News {
        /// How long «Hoy» is left alone before the sheet comes up: its own entrance is over, and
        /// whoever opened the app to write an expense down has already tapped «+».
        static let quiet = Duration.milliseconds(1_600)
        /// For the sheet to be gone before another one comes up.
        static let handoff = Duration.milliseconds(450)
        /// A line of the ticket coming in, one after the other.
        static func line(_ number: Int) -> Animation { .easeOut(duration: 0.3).delay(0.15 + Double(number) * 0.07) }
        /// Seconds: before the example starts, between its moments, and on the last one before the
        /// next news takes its place.
        static let start: Double = 0.9
        static let beat: Double = 1.0
        static let rest: Double = 2.6
        /// A row turning into the one being shown.
        static let turn: Animation = .smooth(duration: 0.35)
    }
}
