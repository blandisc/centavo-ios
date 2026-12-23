import CentavoCore
import SwiftUI

/// The two rules of «Hoy puedes gastar» shown with the person's own amount a day (P1,
/// 2026-12-22; it was a made up week of $100 a day, seven figures in a row). Four days: today
/// spends a part, and what is left over goes whole to tomorrow («Se acumula») or a little to each
/// day left («Se reparte»). It plays once and rests on its end; a tap plays it again. One sentence
/// says the same. With «Reducir movimiento» it stands still, done.
struct AllowanceExplainer: View {
    let mode: AllowanceMode
    let currency: String
    /// The month measured against the amount typed; `nil` until there is one.
    let pace: BudgetPace?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// From the start: drawn done, it rewound as the sheet came up (2026-12-23).
    @State private var played = Stage.start
    private var stage: Stage { MotionPolicy.isStill(reduceMotion: reduceMotion) ? .done : played }
    @State private var replays = 0

    private enum Stage: Int, Comparable {
        case start, spent, done
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    private struct Run: Hashable {
        let mode: AllowanceMode
        let replays: Int
    }

    private static let shownDays = 4

    private var example: LeftoverExample {
        LeftoverExample(perDay: max(pace?.dailyBase ?? 0, 0), daysAfter: (pace?.daysLeft ?? 1) - 1, mode: mode)
    }

    var body: some View {
        let example = example
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .bottom, spacing: Theme.Space.m) {
                ForEach(0..<Self.shownDays, id: \.self) { column($0, example) }
            }
            // The figures share one row: past this size they were cut. The sentence under it says
            // the same at the person's own size.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.explainerHeight, alignment: .bottom)
            Text(sentence(example))
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Theme.Space.xs)
        .contentShape(Rectangle())
        .onTapGesture { replays += 1 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sentence(example))
        .accessibilityIdentifier("modo-ejemplo")
        .task(id: Run(mode: mode, replays: replays)) { await play() }
    }

    /// «Si hoy te sobran $77, mañana puedes gastar $335.»
    private func sentence(_ example: LeftoverExample) -> String {
        let left = whole(example.left)
        switch example.mode {
        case .carry:
            let tomorrow = whole(example.allowance(after: 1))
            return String(localized: "Si hoy te sobran \(left), mañana puedes gastar \(tomorrow).")
        case .spread:
            let each = whole(example.each)
            if example.days == 1 { return String(localized: "Si hoy te sobran \(left), mañana sube \(each).") }
            let days = example.days
            return String(localized: "Si hoy te sobran \(left), cada uno de los \(days) días que quedan sube \(each).")
        }
    }

    /// One day: what it may spend over its column, brass for what today spent, green for what it
    /// got from today.
    private func column(_ index: Int, _ example: LeftoverExample) -> some View {
        let isToday = index == 0
        let gains = !isToday && index <= example.days
        let gained = gains && stage == .done
        let amount = isToday ? example.perDay : gained ? example.allowance(after: index) : example.perDay
        return VStack(spacing: Theme.Space.xxs) {
            Text(whole(amount))
                .font(.ticket(.micro))
                .foregroundStyle(gained ? Theme.good : Theme.muted)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(Theme.MinimumScale.figure)
            VStack(spacing: Theme.Space.none) {
                if gained {
                    UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.tile, topTrailingRadius: Theme.Radius.tile)
                        .fill(Theme.good)
                        .frame(height: height(example.each, example))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                ZStack(alignment: .bottom) {
                    Theme.raised
                    if isToday {
                        Theme.brass
                            .frame(height: todayFill(example))
                    }
                }
                .frame(height: height(example.perDay, example))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: gained ? Theme.Space.none : Theme.Radius.tile,
                                                  bottomLeadingRadius: Theme.Radius.tile,
                                                  bottomTrailingRadius: Theme.Radius.tile,
                                                  topTrailingRadius: gained ? Theme.Space.none : Theme.Radius.tile))
            }
            Text(dayName(index))
                .font(.ticket(.micro))
                .foregroundStyle(isToday ? Theme.ink : Theme.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    /// How much of today's column is brass: nothing until it is spent.
    private func todayFill(_ example: LeftoverExample) -> CGFloat {
        stage >= .spent ? height(example.spent, example) : Theme.Space.none
    }

    /// «hoy», then «mar», «mié»…: the days that really come.
    private func dayName(_ index: Int) -> String {
        guard index > 0 else { return String(localized: "hoy") }
        let day = Calendar.current.date(byAdding: .day, value: index, to: AppClock.now) ?? AppClock.now
        return day.formatted(.dateTime.weekday(.abbreviated).locale(Locale.current))
    }

    /// A day's amount fills `explainerBars`; a share too small to see keeps a sliver.
    private func height(_ amount: Decimal, _ example: LeftoverExample) -> CGFloat {
        guard amount > 0 else { return Theme.Space.none }
        let share = CGFloat(NSDecimalNumber(decimal: amount / example.perDay).doubleValue)
        return max(Theme.Size.explainerBars * share, Theme.Size.explainerSliver)
    }

    private func whole(_ amount: Decimal) -> String {
        amount.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }

    private func play() async {
        guard !MotionPolicy.isStill(reduceMotion: reduceMotion) else { return }
        withAnimation(Theme.Motion.quick) { played = .start }
        for next in [Stage.spent, .done] {
            // A switch of rule, or another tap, cancels this run: nothing more is drawn by it.
            guard (try? await Task.sleep(for: .seconds(Theme.Motion.Explainer.beat))) != nil, !Task.isCancelled else { return }
            withAnimation(Theme.Motion.Explainer.fill) { played = next }
        }
    }
}

#Preview("Se acumula y se reparte") {
    VStack(spacing: Theme.Space.xxl) {
        AllowanceExplainer(mode: .carry, currency: "MXN", pace: BudgetPace(budget: 8000, spent: 0, on: .now))
        AllowanceExplainer(mode: .spread, currency: "MXN", pace: BudgetPace(budget: 8000, spent: 0, on: .now))
    }
    .padding(Theme.Space.screen)
    .ticketPreview()
}
