import CentavoCore
import SwiftUI

/// The swipeable middle of the main screen, in every view (owner, 2026-10-30): on the left the
/// boleto, on the right the calendar, each with its own height (2026-10-29), and under them the
/// tabs that name both and open the sum (H4, 2026-12-22; they were two dots and a tear line).
/// What goes below («En qué se va») is no longer on the boleto's page: it stays under either.
struct MonthCarousel<Boleto: View>: View {
    let calendarModel: MonthCalendar
    let viewed: Date
    /// The days past the limit a day (`MonthCode.overDays`).
    var overDays: Set<Int> = []
    var selectedDay: Int?
    var onSelectDay: (Int?) -> Void = { _ in }
    /// What is charged each day (`CalendarPage`).
    var charges: [Int: [ChargeItem]] = [:]
    var openCharge: (SubscriptionRoute) -> Void = { _ in }
    var onOpened: (CGRect) -> Void = { _ in }
    let spent: MoneyTotal
    let pace: BudgetPace?
    let isCurrentMonth: Bool
    /// What was left out of the budget this month (`MonthSummary.outside`).
    var outside: Decimal = 0
    var currency = CurrencyPreference.fallback
    /// "$846": whole money in the month's currency.
    let wholeMoney: (Decimal) -> String

    /// The sum behind the figure is open («ver cuenta ⌄»).
    @Binding var showsSum: Bool
    /// Where the pages stand; the swipe over the whole top of the screen moves it.
    let motion: CarouselMotion
    /// The first page.
    @ViewBuilder let boleto: Boleto

    /// Each page's own height.
    @State private var heights: [Int: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each page is as wide as the screen: measured by the list, not `containerRelativeFrame`,
    /// which stayed at the landscape width when the phone turned back upright.
    @Environment(\.listWidth) private var listWidth

    /// Until the screen has settled, a page's height is set, not animated (owner, 2026-12-10):
    /// as the pages measured themselves on opening, what is under them slid up into place.
    /// After that a change (a month with one more week) eases, and the list under it with it.
    @State private var settled = false

    private func setHeight(_ height: CGFloat, of page: Int) {
        guard settled, heights[page] != nil, heights[page] != height, !reduceMotion else {
            heights[page] = height
            return
        }
        withAnimation(Theme.Motion.fold) { heights[page] = height }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            pages
            foot.movesAsOne()
        }
            .task {
                // The first layout passes of the screen (fonts, the boleto's entrance) are over by then.
                try? await Task.sleep(for: .seconds(Theme.Motion.settleSeconds))
                settled = true
            }
    }

    private var calendarPage: some View {
        CalendarPage(model: calendarModel, month: viewed, overDays: overDays, selectedDay: selectedDay,
                     onSelectDay: onSelectDay, charges: charges, openCharge: openCharge, onOpened: onOpened, currency: currency)
    }

    /// The tabs and, open under them, the sum. VoiceOver hears the whole budget as their name.
    @ViewBuilder private var foot: some View {
        let tabs = CarouselTabs(motion: motion, showsSum: pace == nil ? nil : $showsSum)
        Group {
            if let pace {
                VStack(alignment: .leading, spacing: Theme.Space.none) {
                    tabs.movesAsOne()
                    if showsSum {
                        // It comes out from under the tabs like a receipt while the page grows, and
                        // slides back under them as it closes (owner, 2026-11-08).
                        MonthSum(pace: pace, isCurrentMonth: isCurrentMonth, wholeMoney: wholeMoney, outside: outside)
                            .padding(.top, Theme.Space.sm)
                            .movesAsOne()
                            .transition(.printOut)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("presupuesto-ticket")
                .accessibilityLabel(SpokenBudget(spent: spent, isCurrentMonth: isCurrentMonth, outside: outside)
                    .text(pace, isOver: pace.isOverspent))
            } else {
                tabs
            }
        }
        .padding(.horizontal, Theme.Space.screen)
    }

    private var pages: some View {
            HStack(alignment: .top, spacing: Theme.Space.none) {
                boleto
                .padding(.horizontal, Theme.Space.screen)
                // More room to swipe on over the boleto (owner, 2026-10-30: it was a thin strip,
                // hard to hit); under it, the tabs follow close.
                .padding(.top, Theme.Space.m)
                .contentShape(Rectangle())
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { setHeight($0, of: 0) }
                .frame(width: listWidth)
                .modifier(PageFade(index: 0, motion: motion, reduceMotion: reduceMotion))
                // Today's ring sits 3 pt outside its cell; the page margin leaves it room.
                calendarPage
                    .padding(.horizontal, Theme.Space.screen)
                    .padding(.top, Theme.Space.m)
                    .padding(.bottom, Theme.Space.s)
                    .contentShape(Rectangle())
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { setHeight($0, of: 1) }
                    .frame(width: listWidth)
                    .modifier(PageFade(index: 1, motion: motion, reduceMotion: reduceMotion))
            }
            // The row of two pages is twice the screen; the carousel shows one page's width of it,
            // slid by where the pages stand (`CarouselMotion`). No scroll view: the swipe over the
            // whole top of the screen moves them, so one thing moves them.
            .modifier(PageSlide(motion: motion))
            .frame(width: listWidth, alignment: .leading)
            // One page's width, measured where the pages show: the swipe counts in it.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { motion.width = $0 }
            // The height and the fading edge follow the pages frame by frame. They read them in a
            // modifier of their own, so each frame redraws them and not the pages.
            .modifier(CarouselFold(motion: motion, heights: heights))
            // Keeps the other page out at the sides, and the list out below while the height
            // moves. Room over the top for the boleto's day card, which rises over the line above
            // (2026-10-30).
            .mask {
                Rectangle()
                    .padding(.top, -Theme.Size.monthCodeCardRoom)
            }
            // A light tick when the pages land on the other one, like a ticket torn off.
            .sensoryFeedback(.selection, trigger: motion.landings)
    }
}

/// The row of pages slid to where they stand. Its own modifier: each frame of a swipe redraws
/// this offset, not the pages.
private struct PageSlide: ViewModifier {
    let motion: CarouselMotion

    func body(content: Content) -> some View {
        content.offset(x: -motion.progress * motion.width)
    }
}

/// A page fading as it leaves and coming in as it arrives, with the finger: the two never show
/// whole side by side, so the boleto reads as turning into the calendar (owner, 2026-10-30).
/// Squared, so each page stays mostly there until the other has come halfway and the middle of
/// the swipe is not two half-dim pages. Only the page the carousel rests on takes touches and
/// VoiceOver.
private struct PageFade: ViewModifier {
    let index: Int
    let motion: CarouselMotion
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .modifier(FadeAway(index: index, progress: motion.progress, reduceMotion: reduceMotion))
            .allowsHitTesting(motion.page == index)
            .accessibilityHidden(motion.page != index)
    }
}

/// `Animatable`, so a tapped tab goes through every step the finger does, and not in a straight
/// line from one end to the other (2026-12-23).
private struct FadeAway: ViewModifier, Animatable {
    let index: Int
    var progress: CGFloat
    let reduceMotion: Bool

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var opacity: Double {
        let away = min(abs(progress - CGFloat(index)), 1)
        return reduceMotion ? Theme.Opacity.visible : Theme.Opacity.visible - away * away
    }

    func body(content: Content) -> some View {
        content.opacity(opacity)
    }
}

/// The carousel's height and its fading bottom edge, which follow the swipe.
///
/// The only part of the carousel that reads `motion` frame by frame besides the slide and the
/// tabs: as a modifier, redrawing it on each frame of a swipe leaves the pages it wraps as they are.
private struct CarouselFold: ViewModifier {
    let motion: CarouselMotion
    /// Each page's own height.
    let heights: [Int: CGFloat]

    func body(content: Content) -> some View {
        content.modifier(FoldEdge(progress: motion.progress, boleto: heights[0], calendar: heights[1]))
    }
}

/// `Animatable`: with a tapped tab the edge was a hard cut, its fade worked out only at the ends
/// of the glide, where there is none (2026-12-23).
private struct FoldEdge: ViewModifier, Animatable {
    var progress: CGFloat
    let boleto: CGFloat?
    let calendar: CGFloat?

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// The pages have different heights: the carousel's is the one between them that the swipe
    /// has reached, so the calendar comes out like a ticket from the printer,
    /// row by row with the finger, and is whole the moment it lands. An eased height that ran on
    /// its own clock ended after the page and left the last row cut for a moment (owner, 2026-10-26).
    private var height: CGFloat? {
        guard let boleto, let calendar else { return boleto ?? calendar }
        return boleto + (calendar - boleto) * min(max(progress, 0), 1)
    }

    /// How much of the bottom edge fades while the height moves: none at rest, the most halfway.
    private var fold: CGFloat {
        Theme.Size.carouselFold * max(min(progress, 1 - progress), 0) * 2
    }

    func body(content: Content) -> some View {
        content
            // Each page keeps its own height and the carousel goes from one to the other with
            // the swipe.
            .frame(height: height, alignment: .top)
            // While it grows or shrinks, the bottom edge fades like paper coming out, not a cut (the
            // owner preferred it to a perforated edge).
            .mask(alignment: .top) {
                VStack(spacing: Theme.Space.none) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: fold)
                }
                // Room over the top for the boleto's day card (2026-10-30).
                .padding(.top, -Theme.Size.monthCodeCardRoom)
            }
    }
}

/// «Boleto / Calendario» and, at the other end, «ver cuenta ⌄» (H4, 2026-12-22): two words that
/// say what each page is, where there were two dots to guess at. The line under the page in use
/// fades from one to the other with the swipe.
private struct CarouselTabs: View {
    let motion: CarouselMotion
    /// The sum is open; `nil` with no budget, which has no sum.
    let showsSum: Binding<Bool>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var names: [String] { [String(localized: "Boleto"), String(localized: "Calendario")] }

    /// How lit each tab is: 1 on the page shown, 0 on the other, in between while it moves.
    private func lit(_ index: Int) -> CGFloat {
        let calendar = min(max(motion.progress, 0), 1)
        return index == 0 ? 1 - calendar : calendar
    }

    var body: some View {
        // With the largest text the sum goes under the tabs instead of squeezing them.
        AdaptiveStack(spacing: Theme.Space.m, stackedSpacing: Theme.Space.none) {
            HStack(spacing: Theme.Space.m) {
                ForEach(names.indices, id: \.self) { tab($0) }
            }
            if let showsSum {
                Spacer(minLength: Theme.Space.s)
                sumButton(showsSum)
            }
        }
        .font(.ticket(.footnote))
        // The 44 pt to tap reach into the air around the line instead of adding to it.
        .padding(.vertical, Theme.Space.tuck)
        // Apart from «1 · hoy · 31», which it touched (2026-12-23).
        .padding(.top, Theme.Space.xs)
    }

    private func tab(_ index: Int) -> some View {
        let isShown = lit(index) > 0.5
        return Button { motion.go(to: index, reduceMotion: reduceMotion) } label: {
            // One width in both weights: the ticket's type is monospaced, so nothing shifts.
            Text(names[index])
                .fontWeight(isShown ? .semibold : .regular)
                .foregroundStyle(isShown ? Theme.ink : Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(Theme.MinimumScale.text)
                .padding(.bottom, Theme.Space.tabLine)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Theme.ink)
                        .frame(height: Theme.Size.tabUnderline)
                        .opacity(lit(index))
                }
                .frame(minHeight: Theme.Size.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(names[index])
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private func sumButton(_ isOpen: Binding<Bool>) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : Theme.Motion.fold) { isOpen.wrappedValue.toggle() }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Text("ver cuenta")
                Image(systemName: "chevron.down") // ds-allow: parte de «ver cuenta ⌄»
                    .imageScale(.small)
                    .rotationEffect(.degrees(isOpen.wrappedValue ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Theme.brass)
            .fixedSize()
            .frame(minHeight: Theme.Size.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOpen.wrappedValue)
        .accessibilityLabel(sumName(isOpen.wrappedValue))
        .accessibilityIdentifier("ver-cuenta")
    }

    /// What VoiceOver calls the button: what a tap on it does.
    private func sumName(_ isOpen: Bool) -> String {
        if isOpen { return String(localized: "Ocultar cuenta") }
        return String(localized: "Ver cuenta")
    }
}
