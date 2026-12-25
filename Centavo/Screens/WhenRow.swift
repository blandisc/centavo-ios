import CentavoCore
import SwiftUI

/// «Cuándo»: the day the expense had, «Ayer», «Hoy» and the calendar, in one strip (owner, 2026-12-24,
/// FE1). Its own day never leaves the row, so a wrong tap is undone with one.
struct WhenRow: View {
    @Binding var date: Date
    /// The date the expense came with; nil in a new one.
    let own: Date?
    @Binding var showsCalendar: Bool
    /// Before the calendar opens: the keypad would leave the month no room (open Duo, 2026-12-10).
    let onOpen: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var ownKey: Date? { ExpenseDay.ownKey(for: own, now: AppClock.now) }
    private var yesterday: Date { Calendar.current.date(byAdding: .day, value: -1, to: AppClock.now) ?? AppClock.now }
    /// A day without a key of its own is said on the calendar's, so the strip never has none chosen.
    private var showsOther: Bool {
        !isOn(AppClock.now) && !isOn(yesterday) && !(ownKey.map(isOn) ?? false)
    }

    var body: some View {
        // The keys whole, always: with less room the drawing by the day goes first, then the title
        // goes above, and with the largest type the keys go one under the other.
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                inLine(drawing: true)
                if showsOther { inLine(drawing: false) }
            }
            above(strip(HStackLayout(spacing: Theme.Space.none), drawing: true))
            above(strip(VStackLayout(alignment: .leading, spacing: Theme.Space.none), drawing: true))
        }
        // A card by the row on wide screens (open Duo, iPad); on an iPhone, a sheet from below: a
        // popover there squeezed the month into one column (2026-12-10).
        .popover(isPresented: $showsCalendar, attachmentAnchor: .point(.trailing)) { month }
    }

    /// The title over its keys, with air of its own from the card's edge: a line of 44 brings it, two don't.
    private func above(_ keys: some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            SectionLabel("Cuándo")
            keys
        }
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inLine(drawing: Bool) -> some View {
        // The air once, in the spacer: on both sides of it, another day lost its calendar for 8 pt.
        HStack(spacing: Theme.Space.none) {
            SectionLabel("Cuándo").fixedSize()
            Spacer(minLength: Theme.Space.s)
            strip(HStackLayout(spacing: Theme.Space.none), drawing: drawing)
        }
    }

    /// The keys in one strip, drawn like the category tiles (owner, 2026-12-10: the system's grey
    /// segmented control looked foreign): the chosen one in brass.
    private func strip(_ layout: some Layout, drawing: Bool) -> some View {
        layout {
            if let ownKey {
                key(on: isOn(ownKey)) { pick(ownKey) } label: { Text(Self.name(ownKey)) }
                    .accessibilityIdentifier("fecha-propia")
            }
            key(on: isOn(yesterday)) { pick(yesterday) } label: { Text("Ayer") }
            key(on: isOn(AppClock.now)) { pick(AppClock.now) } label: { Text("Hoy") }
            key(on: showsOther, tint: Theme.brass) {
                onOpen()
                showsCalendar = true
            } label: {
                HStack(spacing: Theme.Space.xs) {
                    if drawing || !showsOther { Image(systemName: "calendar").font(Theme.Symbol.regular) }
                    // Another day says which, so the empty «Ayer | Hoy» is not a mystery.
                    if showsOther { Text(Self.name(date)) }
                }
            }
            .accessibilityLabel("Elegir otra fecha")
            .accessibilityValue(showsOther ? Self.name(date) : "")
            .accessibilityIdentifier("fecha-calendario")
        }
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cuando")
    }

    /// One key, in the ticket's letter. It changes at once, with a light tap, like the category
    /// tiles. The brass is 36 pt inside the key's 44: at full height it touched the row's lines.
    private func key(on: Bool, tint: Color = Theme.ink, action: @escaping () -> Void,
                     @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .font(.ticket(.detail))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.onBrass : tint)
                .padding(.horizontal, Theme.Space.s + Theme.Space.xxs)
                .frame(minWidth: Theme.Size.tapTarget, minHeight: Theme.Size.tapTarget)
                .background {
                    RoundedRectangle(cornerRadius: Theme.Radius.control - Theme.Space.xxs)
                        .fill(on ? Theme.brass : Color.clear)
                        .padding(Theme.Space.xxs)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.tilePress)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on) { _, new in new }
    }

    private var month: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionLabel("Fecha")
            DatePicker("Fecha", selection: Binding(get: { date }, set: { new in
                pick(new)
                showsCalendar = false
            }), in: ...AppClock.now, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(Theme.brass)
            .accessibilityIdentifier("fecha")
        }
        .padding(Theme.Space.screen)
        // As big as the month, no more (owner, 2026-12-10: on the open Duo a large card held a small
        // calendar): half the screen on an iPhone, a card fitted to it on wider screens.
        .frame(idealWidth: Theme.Size.calendarCard, maxWidth: Theme.Size.calendarCard,
               minHeight: Theme.Size.calendarCardHeight)
        .presentationCompactAdaptation(.sheet)
        // The month whole: half of a small screen cut its last weeks.
        .presentationDetents([.height(Theme.Size.calendarCardHeight), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    private func isOn(_ day: Date) -> Bool { Calendar.current.isDate(date, inSameDayAs: day) }

    private func pick(_ day: Date) { date = ExpenseDay.moved(own, to: day, now: AppClock.now) }

    /// «12 dic». Without the period some languages put after the month: it read as the end of a phrase.
    private static func name(_ day: Date) -> String {
        day.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current).sayingYear(of: day))
            .replacingOccurrences(of: ".", with: "")
    }
}
