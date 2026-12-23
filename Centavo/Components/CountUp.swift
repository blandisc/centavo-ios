import SwiftUI

/// The final figure counting up once, from zero.
struct CountUp: View {
    let value: Decimal
    let currency: String
    @State private var shown: Decimal = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The final figure, unseen, holds the width, so the centered count doesn't shift with
        // each new digit (2026-11-18).
        Text(whole(value))
            .hidden()
            .overlay { counting }
            .font(.ticket(.display))
            .foregroundStyle(Theme.brass)
            .monospacedDigit()
            .onAppear(perform: start)
    }

    /// Still (Reduce Motion, Low Power, tests): the final figure from the first frame, never a
    /// «$0» that jumps to it (third QA round).
    private var figure: Decimal {
        MotionPolicy.isStill(reduceMotion: reduceMotion) ? value : shown
    }

    private var counting: some View {
        Text(whole(figure))
            .contentTransition(.numericText(value: NSDecimalNumber(decimal: figure).doubleValue))
            .accessibilityLabel(whole(value))
    }

    private func start() {
        if MotionPolicy.isStill(reduceMotion: reduceMotion) { shown = value; return }
        withAnimation(Theme.Motion.countUp) { shown = value }
    }

    /// Whole units, like the figures at the top of «Hoy».
    private func whole(_ value: Decimal) -> String {
        value.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }
}
