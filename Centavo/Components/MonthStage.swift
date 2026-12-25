import SwiftUI

// The app's own pieces, drawn from given values (2026-12-23): the caption, the big figure and the
// month's boleto as «Hoy» shows them. The welcome and «Cómo funciona» teach with these instead of
// with drawings of their own, so what is learned there is what is seen later.

/// The month's boleto, one cell per day, at the height it has on «Hoy» (owner, 2026-12-23: taller
/// bars filled the screen).
struct MonthTicket: View {
    struct Day: Equatable {
        /// How much of the cell went, 0…1.
        var spent: CGFloat = 0
        /// How much of the cell the budget gives that day, 0…1, in pale brass.
        var share: CGFloat = 0
        /// A fixed expense is charged that day: a dot.
        var isMarked = false
        /// Past its limit: red.
        var isOver = false
        /// Still to come: hollow.
        var isAhead = false
    }

    let days: [Day]
    /// The day outlined, from 1, and what the axis calls it.
    let outlined: Int
    var axisLabel = String(localized: "hoy")
    /// Seconds before a change is drawn.
    var wait: Double = 0
    /// The day the next notice or fixed expense lands on: the outlined one, unless it says so.
    var landing: Int?
    /// Counts what has landed: each one opens a ring on `landing`.
    var landings = 0
    /// Counts the times the budget was shared out: light goes over the days (O12).
    var glints = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glint = -Theme.Size.sheenShare
    /// The day of the last landing: its ring stays there when `landing` moves on.
    @State private var ringDay: Int?
    @ScaledMetric(relativeTo: .body) private var height = Theme.Size.monthCode

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            HStack(alignment: .bottom, spacing: Theme.Size.monthBarCellGap) {
                ForEach(days.indices, id: \.self) { index in
                    cell(days[index], number: index + 1)
                }
            }
            .frame(height: height)
            .overlay { light }
            MonthAxis(count: days.count, marked: outlined, label: axisLabel)
        }
        .onChange(of: landings) { ringDay = landing ?? outlined }
        .accessibilityHidden(true)
    }

    private var light: some View {
        GeometryReader { proxy in
            LinearGradient(colors: [.clear, Theme.ink.opacity(Theme.Opacity.paceBehind), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: proxy.size.width * Theme.Size.sheenShare)
                .offset(x: proxy.size.width * glint)
        }
        .clipped()
        .allowsHitTesting(false)
        .onChange(of: glints) {
            guard !MotionPolicy.isStill(reduceMotion: reduceMotion) else { return }
            Theme.Motion.instantly { glint = -Theme.Size.sheenShare }
            Task { @MainActor in
                withAnimation(Theme.Motion.Onboarding.glint) { glint = 1 }
            }
        }
    }

    private func cell(_ day: Day, number: Int) -> some View {
        let isOutlined = number == outlined
        let isLanding = number == (landing ?? outlined)
        let edge: Color = isOutlined ? Theme.ink : (day.isAhead ? Theme.dimmed : Color.clear)
        let width: CGFloat = isOutlined ? Theme.Stroke.emphasis : Theme.Stroke.hairline
        let still = MotionPolicy.isStill(reduceMotion: reduceMotion)
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: Theme.Radius.bar)
                .fill(day.isAhead ? Color.clear : Theme.raised)
            RoundedRectangle(cornerRadius: Theme.Radius.bar)
                .fill(Theme.brass.opacity(Theme.Opacity.dayShare))
                .frame(height: height * day.share)
            RoundedRectangle(cornerRadius: Theme.Radius.bar)
                .fill(day.isOver ? Theme.danger : Theme.brass)
                .frame(height: height * day.spent)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.bar).strokeBorder(edge, lineWidth: width)
        }
        .overlay(alignment: .top) {
            if day.isMarked {
                Circle().fill(Theme.ink)
                    .frame(width: Theme.Size.chargeDot, height: Theme.Size.chargeDot)
                    .padding(.top, Theme.Space.xs)
                    // It drops in on its day, and leaves where it is.
                    .transition(.asymmetric(insertion: .offset(y: -Theme.Size.noticeDrop).combined(with: .opacity),
                                            removal: .opacity))
            }
        }
        // Where a payment lands (`walletNotice`).
        .anchorPreference(key: OutlinedDayKey.self, value: .bounds) { isLanding ? $0 : nil }
        .overlay { if ringDay == number, !still { LandingRing().id(landings) } }
        // One day after the other, like a boleto being printed.
        .animation(still ? nil : Theme.Motion.Onboarding.cell(number, wait: wait), value: day)
    }
}

/// A ring that opens once where something landed.
private struct LandingRing: View {
    @State private var open = false

    var body: some View {
        Circle()
            .stroke(Theme.brass, lineWidth: Theme.Stroke.emphasis)
            .frame(width: Theme.Size.landingRing, height: Theme.Size.landingRing)
            .scaleEffect(open ? Theme.Size.barFullScale : Theme.Size.landingRingFrom)
            .opacity(open ? Theme.Opacity.hidden : Theme.Opacity.visible)
            .onAppear { withAnimation(Theme.Motion.Onboarding.ring) { open = true } }
    }
}

/// «1 · hoy · 31» under the boleto's cells, each number under its day, so the strip reads as the
/// month without a caption over it (H3, 2026-12-22). «hoy» wins over a number it would touch.
struct MonthAxis: View {
    let count: Int
    /// The day named under its cell, if it is in this month.
    let marked: Int?
    var label = String(localized: "hoy")

    @State private var width = Theme.Space.none

    var body: some View {
        let middle = marked.map { width * (CGFloat($0) - 0.5) / CGFloat(max(count, 1)) }
        let clear = Theme.Size.axisClearance
        let total = width
        let showsFirst = middle.map { $0 > clear } ?? true
        let showsLast = middle.map { $0 < width - clear } ?? true
        HStack(spacing: Theme.Space.none) {
            Text(verbatim: "1").opacity(showsFirst ? Theme.Opacity.visible : Theme.Opacity.hidden)
            Spacer(minLength: Theme.Space.none)
            Text(verbatim: "\(count)").opacity(showsLast ? Theme.Opacity.visible : Theme.Opacity.hidden)
        }
        .foregroundStyle(Theme.muted)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .leading) {
            if let middle {
                Text(label)
                    .contentTransition(.identity)
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
                    .visualEffect { effect, proxy in
                        let half = proxy.size.width / 2
                        return effect.offset(x: min(max(middle - half, Theme.Space.none), max(total - half - half, Theme.Space.none)))
                    }
            }
        }
        .font(.ticket(.micro))
        // It is as wide as the strip, which doesn't widen with the type.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityHidden(true)
    }
}

/// Caption, figure and boleto, one under the other, with the distances of «Hoy».
struct MonthStage<Trailing: View, Figure: View, Phrase: View>: View {
    let caption: String
    let days: [MonthTicket.Day]
    let outlined: Int
    var axisLabel = String(localized: "hoy")
    var wait: Double = 0
    var landing: Int?
    var landings = 0
    var glints = 0
    /// At the other end of the caption: «Ejemplo», or the currency.
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let figure: Figure
    /// Between the figure and the boleto, where «Hoy» says what is left of the month.
    @ViewBuilder let phrase: Phrase

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(caption)
                        .ticketCaption(strong: true)
                        .contentTransition(.identity)
                        // With its figure, not before it: «Cada día tienes» was read over the
                        // month's budget (2026-12-23).
                        .id(caption)
                        .transition(.storyChange)
                    Spacer(minLength: Theme.Space.none)
                    trailing
                }
                figure
                phrase
            }
            MonthTicket(days: days, outlined: outlined, axisLabel: axisLabel, wait: wait,
                        landing: landing, landings: landings, glints: glints)
                // Its bars light up one after another; when the whole boleto moves, they move as one.
                .geometryGroup()
                .padding(.top, Theme.Space.xxl)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .geometryGroup()
    }
}

/// The big figure of a stage: rolls to its new value.
struct StageFigure: View {
    let value: Decimal
    let currency: String
    var tint: Color = Theme.brass

    var body: some View {
        Text(value.formatted(currencyStyle(currency).precision(.fractionLength(0))))
            .heroFigure()
            .monospacedDigit()
            .foregroundStyle(tint)
            .contentTransition(.numericText(value: NSDecimalNumber(decimal: value).doubleValue))
    }
}

/// A payment of an example, with what the list says of one: its category and the bank.
struct SamplePayment: Equatable, Identifiable {
    let merchant: String
    let amount: Decimal
    /// As it is stored («Café»), `nil` with none.
    var category: String?
    /// Two made-up banks, blue and violet: no real brand in an example (owner, 2026-12-22).
    var isBlue = true
    var bank: String { isBlue ? String(localized: "Banco azul") : String(localized: "Banco morado") }
    var id: String { merchant }

    func money(_ currency: String) -> String {
        amount.formatted(currencyStyle(currency).precision(.fractionLength(2)))
    }

    var icon: String { category.map { CategoryStyle.icon(for: $0) } ?? "tag" }
    var color: Color? { category.flatMap(CategoryStyle.colorIndex).map { Theme.categories[$0] } }
    var bankColor: Color { Theme.categories[isBlue ? 2 : 4] }
}

/// The example's day, as the month's list opens one: «HOY · 12 DIC», a hairline and, from the
/// second payment on, what the day adds up to (O9, 2026-12-23).
struct SampleDay: View {
    let payments: [SamplePayment]
    let currency: String

    var body: some View {
        let total = payments.reduce(Decimal(0)) { $0 + $1.amount }
        let date = AppClock.now.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current)) // ds-allow: always today
        HStack(spacing: Theme.Space.s) {
            DayWords(String(localized: "Hoy · \(date)")).lineLimit(1).layoutPriority(1)
            Rectangle().fill(Theme.dimmed).frame(height: Theme.Stroke.hairline)
            if payments.count > 1 {
                Text(total.formatted(currencyStyle(currency).precision(.fractionLength(2))))
                    .font(.ticket(.micro))
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: NSDecimalNumber(decimal: total).doubleValue))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

/// A payment of the example, the same row as in the month's list (`ExpenseRowLayout`): its
/// category's tile, the name in capitals and the bank in its color.
struct SampleRow: View {
    let payment: SamplePayment
    let currency: String
    /// It doesn't count: crossed out and quiet, as in the list.
    var isUncounted = false
    /// The dashed line on top; the day's first row has the day's line there instead.
    var perforated = false

    private var meta: [Text] {
        let bank = Text(payment.bank).foregroundStyle(isUncounted ? Theme.muted : payment.bankColor)
        let words = isUncounted ? String(localized: "No cuenta") : payment.category.map { CategoryStyle.shown($0) }
        return [words.map { Text($0) }, bank].compactMap { $0 }
    }

    var body: some View {
        ExpenseRowLayout(name: payment.merchant,
                         tile: CategoryIconTile(icon: payment.icon, color: isUncounted ? nil : payment.color)) {
            ExpenseMetaText(parts: meta)
        } amount: {
            Text(payment.money(currency))
                .font(.ticket(.rowAmount))
                .strikethrough(isUncounted, color: Theme.muted)
                .foregroundStyle(isUncounted ? Theme.muted : Theme.ink)
                .lineLimit(1)
                .fixedSize()
        }
        .overlay(alignment: .top) { if perforated { Perforation() } }
        .accessibilityHidden(true)
    }
}

// MARK: A Wallet notice that lands on today

/// The cell a payment lands on.
struct OutlinedDayKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Where the drawn iPhone is: the notice comes out of it, instead of dropping from the top (O10).
struct NoticeSourceKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Wallet's notice over this view: it drops in at the top (or comes out of the drawing that
    /// sets `NoticeSourceKey`), and with `flies` it shrinks into the boleto's day.
    func walletNotice(_ payment: SamplePayment?, currency: String, flies: Bool) -> some View {
        modifier(LandingFlight(item: payment, flies: flies) { WalletNoticeCard(payment: $0, currency: currency) })
    }

    /// A fixed expense just added (O11): its name and amount go from the bottom, where its sheet
    /// was, to its day.
    func fixedFlight(_ text: String?, flies: Bool) -> some View {
        modifier(LandingFlight(item: text, flies: flies, fromBottom: true) { FixedChip(text: $0) })
    }
}

private struct FixedChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ticket(.bodyStrong))
            .foregroundStyle(Theme.onBrass)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.brass, in: Capsule())
            .frame(maxWidth: .infinity)
    }
}

/// Something that comes in over the page and shrinks into a day of the boleto.
private struct LandingFlight<Item, Card: View>: ViewModifier {
    let item: Item?
    let flies: Bool
    var fromBottom = false
    @ViewBuilder let card: (Item) -> Card
    @State private var height = Theme.Space.none
    @State private var source: Anchor<CGRect>?

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(OutlinedDayKey.self) { day in
                GeometryReader { proxy in
                    if let item {
                        let start = start(in: proxy)
                        let way = flies ? flight(to: day.map { proxy[$0] }, from: start, width: proxy.size.width) : CGSize.zero
                        card(item)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                            .opacity(flies ? Theme.Opacity.hidden : Theme.Opacity.visible)
                            .animation(Theme.Motion.Onboarding.noticeGone, value: flies)
                            .scaleEffect(flies ? Theme.Size.noticeFold : Theme.Size.barFullScale)
                            .offset(way)
                            .offset(y: start)
                            .transition(arrival)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onPreferenceChange(NoticeSourceKey.self) { source = $0 }
    }

    private func start(in proxy: GeometryProxy) -> CGFloat {
        if fromBottom { return proxy.size.height - height }
        return source.map { proxy[$0].maxY - height } ?? Theme.Space.none
    }

    private var arrival: AnyTransition {
        if fromBottom { return .opacity }
        if source != nil {
            return .scale(scale: Theme.Size.noticeBirth).combined(with: .offset(y: Theme.Size.noticeRise)).combined(with: .opacity)
        }
        return .offset(y: -Theme.Size.noticeDrop).combined(with: .opacity)
    }

    /// From the card's middle to the day's.
    private func flight(to day: CGRect?, from start: CGFloat, width: CGFloat) -> CGSize {
        guard let day else { return .zero }
        let across = day.midX - width / 2
        let down = day.midY - height / 2 - start
        return CGSize(width: across, height: down)
    }
}

private struct WalletNoticeCard: View {
    let payment: SamplePayment
    let currency: String

    var body: some View {
        let amount = payment.money(currency)
        let bank = payment.bank
        PhoneNoticeCard(title: payment.merchant, words: String(localized: "\(amount) con \(bank)")) { WalletGlyph() }
    }
}

/// Drawn as the iPhone draws a notice (O9, 2026-12-23): its own letter and greys, the icon of the app
/// it comes from and what it says. Not the ticket's: it is the phone's, not the app's.
struct PhoneNoticeCard<Icon: View>: View {
    let title: String
    let words: String
    @ViewBuilder let glyph: Icon
    @ScaledMetric(relativeTo: .body) private var icon = Theme.Size.noticeIcon

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            glyph
                .frame(width: icon, height: icon)
            VStack(alignment: .leading, spacing: Theme.Space.none) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(title)
                        .font(.subheadline.weight(.semibold)) // ds-allow: la letra de los avisos del iPhone
                    Spacer(minLength: Theme.Space.none)
                    Text("ahora")
                        .font(.footnote) // ds-allow: la letra de los avisos del iPhone
                        .foregroundStyle(Theme.Shortcuts.secondary)
                }
                Text(words)
                    .font(.subheadline) // ds-allow: la letra de los avisos del iPhone
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.Shortcuts.text)
        }
        .padding(Theme.Space.m)
        .background(Theme.Shortcuts.card, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.sheet).strokeBorder(Theme.dimmed) }
        .shadow(color: Theme.background, radius: Theme.Size.monthCodeGlow)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

#Preview("Boleto de ejemplo") {
    let days = (1...31).map { MonthTicket.Day(spent: $0 < 12 ? 0.6 : 0, share: $0 < 12 ? 0 : 1, isMarked: $0 == 20, isAhead: $0 > 12) }
    MonthStage(caption: "Hoy puedes gastar", days: days, outlined: 12) {
        Text("Ejemplo").ticketCaption()
    } figure: {
        StageFigure(value: 355, currency: "MXN")
    } phrase: { EmptyView() }
    .padding(Theme.Space.screen)
    .walletNotice(SamplePayment(merchant: "Cafetería", amount: 65, category: "Café"), currency: "MXN", flies: false)
    .ticketPreview()
}
