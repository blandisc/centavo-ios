import CentavoCore
import SwiftUI

/// Second page of the carousel: the month as a calendar, each day tinted by how much was spent and,
/// with subscriptions or fixed expenses, with the icon of what is charged that day (SU2, 2026-12-24).
///
/// The two never compete: the fill is only what was spent, so only past days have it; an icon in
/// its own color is only what is to come. What was already charged is drawn in the cell's own ink
/// with a check, and what needs a look, with a «?».
struct CalendarPage: View {
    let model: MonthCalendar
    /// Its first day. Another month is another grid: what was open or lit on this one never shows on it.
    let month: Date
    /// The days past the limit a day, red as in the boleto (G1, 2026-12-23).
    var overDays: Set<Int> = []
    /// The day whose expenses the list shows, if one was tapped.
    var selectedDay: Int?
    var onSelectDay: (Int?) -> Void = { _ in }

    /// What is charged each day.
    var charges: [Int: [ChargeItem]] = [:]
    var openCharge: (SubscriptionRoute) -> Void = { _ in }
    /// Where the opened day's week and charges are in the list, for it to bring them into view.
    var onOpened: (CGRect) -> Void = { _ in }
    /// The list's own space, from its first line down.
    nonisolated static let listSpace = "lista-de-hoy"

    /// The month's currency, so VoiceOver says "$310.00" and not a bare number.
    var currency = CurrencyPreference.fallback

    /// 44 pt: Apple's minimum for something to tap.
    @ScaledMetric(relativeTo: .caption2) private var scaledCellHeight: CGFloat = Theme.Size.tapTarget
    @ScaledMetric(relativeTo: .caption2) private var scaledChargeHeight: CGFloat = Theme.Size.chargeCell
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The day whose charges are open under its week: the picked one, a step behind it so the weeks
    /// below make room instead of jumping.
    @State private var openedDay: Int?
    /// The month it was opened in (`MonthPick`).
    @State private var pick = MonthPick()
    /// The grid's width, measured: a cell's side with accessibility type.
    @State private var gridWidth = Theme.Space.none

    /// With accessibility type a cell is a square, as wide as its column (2026-11-11): grown
    /// with the type it was three times as tall as wide, and its number, grown too, ran into
    /// the next («22232425262728»). The number stops growing where the cell does (`DayCell`).
    private var cellHeight: CGFloat {
        let plain = charges.isEmpty ? scaledCellHeight : scaledChargeHeight
        guard typeSize.isAccessibilitySize else { return plain }
        let gaps = Theme.Space.xxs * CGFloat(Self.columns - 1)
        let square = max((gridWidth - gaps) / CGFloat(Self.columns), Theme.Size.tapTarget)
        // The icon has its own line under the number.
        return charges.isEmpty ? square : square + Theme.Size.chargeSymbolLargest
    }

    private static let columns = 7

    /// The whole month is still to come.
    private var isComing: Bool {
        model.cells.allSatisfy { cell in
            if case .day(let day) = cell { return day.state == .future }
            return true
        }
    }

    /// What a tap on a day does, for VoiceOver; a day that has not come says nothing.
    private func hint(for day: MonthCalendar.Day) -> String {
        if day.state == .future {
            return charges[day.number] == nil ? "" : String(localized: "Muestra los cobros de ese día")
        }
        return String(localized: "Muestra los gastos de ese día")
    }

    private var rows: [[MonthCalendar.Cell]] {
        var cells = model.cells
        while cells.count % Self.columns != 0 { cells.append(.padding) }
        return stride(from: 0, to: cells.count, by: Self.columns).map { Array(cells[$0..<$0 + Self.columns]) }
    }

    /// Where in this week the opened day is.
    private func openedColumn(in row: [MonthCalendar.Cell]) -> Int? {
        guard let openedDay = pick.holding(openedDay, on: month) else { return nil }
        return row.firstIndex { cell in
            if case .day(let day) = cell { return day.number == openedDay }
            return false
        }
    }

    /// The middle of a column, from the grid's left edge.
    private func pointer(_ column: Int) -> CGFloat {
        let step = (gridWidth + Theme.Space.xxs) / CGFloat(Self.columns)
        return step * CGFloat(column) + (step - Theme.Space.xxs) / 2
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
                    let opened = openedColumn(in: row)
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
                                            isOver: overDays.contains(day.number), isSelected: selectedDay == day.number,
                                            charges: charges[day.number] ?? [], showsCharges: !charges.isEmpty)
                                }
                                .dayStyle(isComing: isComing)
                                // The ring is drawn outside the cell: over its neighbours, not under.
                                .zIndex(day.isToday ? 1 : 0)
                                // A day that has not come has nothing to show.
                                .disabled(day.state == .future && charges[day.number] == nil)
                                .accessibilityAddTraits(selectedDay == day.number ? .isSelected : [])
                                .accessibilityHint(hint(for: day))
                            }
                        }
                    }
                    if let opened, let day = openedDay, let list = charges[day] {
                        OpenedDay(charges: list, currency: currency, pointer: pointer(opened), open: openCharge)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.listSpace)) } action: { place in
                                // With its own week, which stays in sight too.
                                let week = cellHeight + Theme.Space.xxs
                                onOpened(CGRect(x: place.minX, y: place.minY - week, width: place.width, height: place.height + week))
                            }
                            .id(day)
                            .movesAsOne()
                            .transition(.unfold)
                    }
                }
            }
            // A new one, not this one changed: a cell faded out of white on the next month's day.
            .id(month)
            .onChange(of: selectedDay, initial: true) { _, day in
                let next = day.flatMap { charges[$0] == nil ? nil : $0 }
                guard next != openedDay else { return }
                withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
                    pick.month = month
                    openedDay = next
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        }
        // Today's ring sits 3 pt outside its cell; on the last row
        // the carousel, sized to this page, cut it off.
        .padding(.bottom, Theme.Space.xxs)
    }
}

/// The month something was picked in. Another month's screen is drawn once before the pick is
/// cleared, and the day 28 of December showed lit on January's (2026-12-24).
struct MonthPick: Equatable {
    var month: Date?

    /// What was picked, if it was on this month.
    func holding<Value>(_ value: Value?, on viewed: Date) -> Value? { month == viewed ? value : nil }
}

/// The picked day's charges, open under its week and tied to it by a point.
private struct OpenedDay: View {
    let charges: [ChargeItem]
    let currency: String
    let pointer: CGFloat
    let open: (SubscriptionRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            ForEach(charges) { item in
                ChargeRow(item: item, currency: currency, perforated: item.id != charges.first?.id,
                          saysDay: false) {
                    open(SubscriptionRoute(item))
                }
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .ticketPanel()
        .background(alignment: .topLeading) {
            Rectangle()
                .fill(Theme.surface)
                .frame(width: Theme.Size.openedPointer, height: Theme.Size.openedPointer)
                .rotationEffect(.degrees(45))
                .position(x: pointer, y: .zero)
        }
        .padding(.vertical, Theme.Space.xxs)
    }
}

/// The icon of what is charged that day: two side by side, or one and how many more.
private struct ChargeIcons: View {
    let charges: [ChargeItem]
    /// The cell's ink, for what was already charged or falls on a filled cell.
    let ink: Color
    let showsColor: Bool
    @ScaledMetric(relativeTo: .caption2) private var single: CGFloat = Theme.Size.chargeSymbol
    @ScaledMetric(relativeTo: .caption2) private var pair: CGFloat = Theme.Size.chargeSymbolPair

    var body: some View {
        let shown = Array(charges.prefix(charges.count > 2 ? 1 : 2))
        HStack(spacing: Theme.Space.chargePair) {
            ForEach(shown) { item in
                // The bolt is a sliver in outline at this size.
                Image(systemName: item.icon == "bolt" ? "bolt.fill" : item.icon)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .foregroundStyle(showsColor && item.status == .next ? item.tint ?? Theme.muted : ink)
                    .frame(width: size, height: size)
            }
            if charges.count > 2 {
                Text(verbatim: "+\(charges.count - 1)")
                    .font(.ticket(.microStrong))
                    .foregroundStyle(ink)
                    .dynamicTypeSize(...DynamicTypeSize.large)
            }
        }
    }

    private var size: CGFloat {
        charges.count > 1 ? min(pair, Theme.Size.chargeSymbolPairLargest) : min(single, Theme.Size.chargeSymbolLargest)
    }
}

private struct DayCell: View {
    let day: MonthCalendar.Day
    let height: CGFloat
    let currency: String
    var isOver = false
    var isSelected = false
    var charges: [ChargeItem] = []
    /// The month has charges: every number goes to the top of its cell, so they line up.
    var showsCharges = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.dynamicTypeSize) private var typeSize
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

    /// Its own color only where nothing was spent: on a filled cell it would be one more color.
    private var showsChargeColor: Bool {
        guard !isSelected else { return false }
        return day.state == .future || day.state == .empty
    }

    /// «?» if some charge that day needs a look; a check when all of them were paid.
    private var mark: String? {
        if charges.contains(where: { $0.status == .ask }) { return Self.ask }
        return !charges.isEmpty && charges.allSatisfy { $0.status == .paid } ? "checkmark" : nil
    }

    /// The day's sentence and, after it, its charges.
    private var spokenWithCharges: String {
        guard !charges.isEmpty else { return spoken }
        let list = charges.map { $0.spoken(main: currency) }.joined(separator: "; ")
        if day.state == .future { return String(localized: "Día \(day.number): se cobra \(list)") }
        return String(localized: "\(spoken). Cobros: \(list)")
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

    private var number: some View {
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
    }

    /// With accessibility type two digits reach the corner: the number makes room for the mark.
    private var makesRoom: Bool { mark != nil && typeSize.isAccessibilitySize }

    /// The one thing on the calendar that asks something reads in ink, not in an empty day's grey.
    private var chargeInk: Color { mark == Self.ask && showsChargeColor ? Theme.ink : textColor }

    private static let ask = "questionmark"

    @ViewBuilder private var content: some View {
        if showsCharges {
            VStack(spacing: Theme.Space.none) {
                number
                    .frame(maxWidth: .infinity, alignment: makesRoom ? .leading : .center)
                    .padding(.leading, makesRoom ? Theme.Space.chargePair : Theme.Space.none)
                Spacer(minLength: Theme.Space.none)
                if !charges.isEmpty { ChargeIcons(charges: charges, ink: chargeInk, showsColor: showsChargeColor) }
            }
            .padding(.vertical, Theme.Space.chargeCell)
            // The whole cell, so the mark goes to its corner and not over the number.
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                if let mark {
                    Image(systemName: mark)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.bold)
                        .foregroundStyle(chargeInk)
                        .frame(width: mark == Self.ask ? Theme.Size.chargeAsk : Theme.Size.chargeMark,
                               height: mark == Self.ask ? Theme.Size.chargeAsk : Theme.Size.chargeMark, alignment: .trailing)
                        .padding(.vertical, Theme.Space.chargeCell)
                        .padding(.trailing, Theme.Space.chargePair)
                }
            }
            .frame(height: height)
        } else {
            number
        }
    }

    var body: some View {
        content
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
            .accessibilityLabel(spokenWithCharges)
    }
}
