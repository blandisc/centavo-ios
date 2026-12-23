import CentavoCore
import SwiftUI

/// Second page of the carousel: the month as a calendar, each day tinted by how much was spent.
struct CalendarPage: View {
    let model: MonthCalendar
    /// The days past the limit a day, red as in the boleto (G1, 2026-12-23).
    var overDays: Set<Int> = []
    /// The day whose expenses the list shows, if one was tapped.
    var selectedDay: Int?
    var onSelectDay: (Int?) -> Void = { _ in }

    /// The month's currency, so VoiceOver says "$310.00" and not a bare number.
    var currency = CurrencyPreference.fallback

    /// 44 pt: Apple's minimum for something to tap.
    @ScaledMetric(relativeTo: .caption2) private var scaledCellHeight: CGFloat = Theme.Size.tapTarget
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The grid's width, measured: a cell's side with accessibility type.
    @State private var gridWidth = Theme.Space.none

    /// With accessibility type a cell is a square, as wide as its column (2026-11-11): grown
    /// with the type it was three times as tall as wide, and its number, grown too, ran into
    /// the next («22232425262728»). The number stops growing where the cell does (`DayCell`).
    private var cellHeight: CGFloat {
        guard typeSize.isAccessibilitySize else { return scaledCellHeight }
        let gaps = Theme.Space.xxs * CGFloat(Self.columns - 1)
        return max((gridWidth - gaps) / CGFloat(Self.columns), Theme.Size.tapTarget)
    }

    private static let columns = 7

    /// What a tap on a day does, for VoiceOver; a day that has not come says nothing.
    private static func hint(for day: MonthCalendar.Day) -> String {
        if day.state == .future { return "" }
        return String(localized: "Muestra los gastos de ese día")
    }

    private var rows: [[MonthCalendar.Cell]] {
        var cells = model.cells
        while cells.count % Self.columns != 0 { cells.append(.padding) }
        return stride(from: 0, to: cells.count, by: Self.columns).map { Array(cells[$0..<$0 + Self.columns]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Grid(horizontalSpacing: Theme.Space.xxs, verticalSpacing: Theme.Space.xxs) {
                GridRow {
                    ForEach(Array(model.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.ticket(.micro))
                            .tracking(Theme.Tracking.tag)
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            switch cell {
                            case .padding:
                                Color.clear.frame(maxWidth: .infinity, minHeight: cellHeight)
                            case .day(let day):
                                Button {
                                    onSelectDay(selectedDay == day.number ? nil : day.number)
                                } label: {
                                    DayCell(day: day, height: cellHeight, currency: currency,
                                            isOver: overDays.contains(day.number), isSelected: selectedDay == day.number)
                                }
                                .buttonStyle(.plain)
                                // The ring is drawn outside the cell: over its neighbours, not under.
                                .zIndex(day.isToday ? 1 : 0)
                                // A day that has not come has nothing to show.
                                .disabled(day.state == .future)
                                .accessibilityAddTraits(selectedDay == day.number ? .isSelected : [])
                                .accessibilityHint(Self.hint(for: day))
                            }
                        }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        }
        // Today's ring sits 3 pt outside its cell; on the last row
        // the carousel, sized to this page, cut it off.
        .padding(.bottom, Theme.Space.xxs)
    }
}

private struct DayCell: View {
    let day: MonthCalendar.Day
    let height: CGFloat
    let currency: String
    var isOver = false
    var isSelected = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The picked day is filled in ink; today keeps its ring (H4, 2026-12-22: both were rings,
    /// and one was taken for the other).
    private var fill: Color {
        if isSelected { return Theme.ink }
        return switch day.state {
        case .future, .refund: .clear
        case .empty: Theme.surface
        case .spent where isOver: Theme.danger
        case .spent(let level): level >= 3 ? Theme.brass : level == 2 ? Theme.brassMid : Theme.brassLow
        }
    }

    private var textColor: Color {
        if isSelected { return Theme.onBrass }
        return switch day.state {
        case .future: Theme.faint
        case .empty: Theme.muted
        case .refund: Theme.brass
        case .spent where isOver: Theme.onBrass
        // Light text only holds up on the darkest tint (6.8:1); on the middle one it drops to 3.4:1.
        case .spent(let level): level == 1 ? Theme.ink : Theme.onBrass
        }
    }

    /// «Día 12, hoy: gastaste $310.00», one whole sentence for each case (the catalog).
    private var spoken: String {
        let number = day.number
        switch day.state {
        case .future:
            return String(localized: "Día \(number): todavía no llega")
        case .empty:
            if day.isToday { return String(localized: "Día \(number), hoy: sin gastos") }
            return String(localized: "Día \(number): sin gastos")
        case .refund:
            let amount = day.total.magnitude.formatted(currencyStyle(currency))
            if day.isToday { return String(localized: "Día \(number), hoy: devolvieron \(amount)") }
            return String(localized: "Día \(number): devolvieron \(amount)")
        case .spent:
            let amount = day.total.formatted(currencyStyle(currency))
            if isOver {
                if day.isToday { return String(localized: "Día \(number), hoy: gastaste \(amount), arriba del tope del día") }
                return String(localized: "Día \(number): gastaste \(amount), arriba del tope del día")
            }
            if day.isToday { return String(localized: "Día \(number), hoy: gastaste \(amount)") }
            return String(localized: "Día \(number): gastaste \(amount)")
        }
    }

    var body: some View {
        Text("\(day.number)")
            .font(.ticket(.hint))
            // Red isn't the only sign for whoever asked iOS not to tell things apart by color.
            .underline(isOver && withoutColor)
            // The cell doesn't widen with the type, so its number stops growing while two digits
            // still fit in it, as `Signature` does in its bar (2026-11-11). The picked day is
            // read whole, at any size, in the list below.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(1)
            .minimumScaleFactor(Theme.MinimumScale.figure)
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.chip))
            .overlay {
                switch day.state {
                case .future:
                    RoundedRectangle(cornerRadius: Theme.Radius.chip)
                        .strokeBorder(Theme.hairline, lineWidth: Theme.Stroke.hairline)
                case .refund:
                    RoundedRectangle(cornerRadius: Theme.Radius.chip).strokeBorder(Theme.brass, lineWidth: Theme.Stroke.emphasis)
                default:
                    EmptyView()
                }
            }
            .animation(Theme.Motion.animation(Theme.Motion.select, reduceMotion: reduceMotion), value: isSelected)
            .overlay {
                if day.isToday {
                    RoundedRectangle(cornerRadius: Theme.Radius.ticket).stroke(Theme.ink, lineWidth: Theme.Stroke.emphasis).padding(Theme.Space.outset)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }
}
