#if DEBUG
import CentavoCore
import SwiftUI
import WidgetKit

// Every state of every widget in Xcode's canvas: one entry per state, so the timeline at the
// bottom of the canvas walks through them (normal, long figure, today over, month over, fixed
// over, no budget, empty day, stale and never opened).

private extension DayEntry {
    static func preview(budget: Decimal?, spent: Decimal, today: Decimal = 0, fixed: Decimal = 0,
                        takenAt: Date = .now, layout: HoyMediumLayout = .pace) -> DayEntry {
        DayEntry(date: .now, snapshot: WidgetSnapshot(
            budget: budget, isoCode: "MXN", label: "$", takenAt: takenAt, spent: spent, spentToday: today,
            fixedSpent: fixed, slices: DayEntry.sample.snapshot?.slices ?? []), show: layout)
    }

    static func states(_ layout: HoyMediumLayout = .pace) -> [DayEntry] {
        [
            DayEntry.sample.showing(layout),
            .preview(budget: 400_000, spent: 12_345, today: 0, layout: layout),
            .preview(budget: 12_000, spent: 8_600, today: 900, layout: layout),
            .preview(budget: 12_000, spent: 12_430, today: 300, layout: layout),
            .preview(budget: 12_000, spent: 15_000, fixed: 15_000, layout: layout),
            .preview(budget: nil, spent: 8_140, today: 84, layout: layout),
            .preview(budget: 12_000, spent: 0, layout: layout),
            .preview(budget: 12_000, spent: 8_140, today: 84,
                     takenAt: .now.addingTimeInterval(-3 * WidgetSnapshot.freshFor), layout: layout),
            DayEntry(date: .now, snapshot: nil, show: layout),
        ]
    }
}

#Preview("Pequeño", as: .systemSmall) { HoyWidget() } timeline: { for entry in DayEntry.states() { entry } }
#Preview("Mediano · ritmo", as: .systemMedium) { HoyWidget() } timeline: { for entry in DayEntry.states() { entry } }
#Preview("Mediano · en qué se va", as: .systemMedium) { HoyWidget() } timeline: { for entry in DayEntry.states(.whereItGoes) { entry } }
#Preview("Círculo", as: .accessoryCircular) { HoyBloqueoWidget() } timeline: { for entry in DayEntry.states() { entry } }
#Preview("Rectangular", as: .accessoryRectangular) { HoyBloqueoWidget() } timeline: { for entry in DayEntry.states() { entry } }
#Preview("Línea", as: .accessoryInline) { HoyBloqueoWidget() } timeline: { for entry in DayEntry.states() { entry } }
#endif
