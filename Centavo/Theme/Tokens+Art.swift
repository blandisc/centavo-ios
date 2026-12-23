import SwiftUI

extension Theme.Size {
    /// One part of the step bar (`StepBar`).
    static let stepBar: CGFloat = 3
    /// How wide the step bar's sheen is, as a share of its part.
    static let sheenShare: CGFloat = 0.5
}

extension Theme.Motion {
    /// The drawings driven by a clock (`ArtKit`), and what moves beside them.
    enum Art {
        /// Frames per second the drawings ask for: smooth enough, light on the battery.
        static let frameInterval: Double = 1.0 / 30
        /// The step bar's light, crossing the current part once.
        static let sheen: Animation = .smooth(duration: 1.2).delay(0.2)
    }
}
