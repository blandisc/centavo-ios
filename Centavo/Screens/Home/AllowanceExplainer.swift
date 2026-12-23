import CentavoCore
import SwiftUI

/// The two rules of «Hoy puedes gastar» shown, not told: a toy week of $100 a day, the same
/// spending under both rules. Each column is a day (the outline is what it could spend, the
/// fill what it spent, red past the outline); when a day ends, what it left over or overspent
/// leaves it as a coin and goes to tomorrow («Se acumula») or splits over every day still to
/// come («Se reparte»). It plays the week once and rests on its end (2026-11-02: nothing on a
/// loop); a tap pauses it while it plays, and once it's done a tap plays it again. With
/// «Reducir movimiento» it stands still, done.
struct AllowanceExplainer: View {
    let mode: AllowanceMode
    let currency: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: [Decimal] = Self.start
    @State private var spent: [Bool] = Array(repeating: false, count: Self.count)
    @State private var today: Int?
    @State private var coins: [Coin] = []
    @State private var caption = ""
    @State private var paused = false
    /// The week is over and resting; a tap plays it again.
    @State private var finished = false
    @State private var replays = 0

    private static let count = AllowanceDemo.spending.count
    private static let start = Array(repeating: AllowanceDemo.perDay, count: count)
    private var demo: AllowanceDemo { AllowanceDemo(mode: mode) }

    private struct Coin: Identifiable {
        let id = UUID()
        let amount: Decimal
        let from: Int
        let to: Int
        var arrived = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            GeometryReader { geometry in
                let gap = Theme.Space.xxs
                let width = (geometry.size.width - gap * CGFloat(Self.count - 1)) / CGFloat(Self.count)
                ZStack(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(0..<Self.count, id: \.self) { column($0) }
                    }
                    ForEach(coins) { coin in
                        coinLabel(coin.amount)
                            .position(x: center(coin.arrived ? coin.to : coin.from, width: width, gap: gap),
                                      y: Theme.Size.explainerCoin / 2)
                            .transition(.opacity)
                    }
                }
                // Anchored at the bottom from the first frame: the bars grow up from a floor.
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottomLeading)
            }
            .frame(height: Theme.Size.explainerHeight)
            // Seven figures share one row: past this size they were cut («$1…»). The line below
            // tells the same thing at the person's own size, and VoiceOver reads the example.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            // Two lines kept from the start, so the card doesn't jump when a day's line wraps,
            // and nothing more: a fixed height left a blank line under the text.
            ZStack(alignment: .topLeading) {
                Text(verbatim: " \n ").hidden()
                // Paused, a pause mark leads the line being read (up in the drawing, the coins
                // would run over it).
                let mark = paused && !still ? Text("\(Image(systemName: "pause.fill")) ").foregroundStyle(Theme.muted) : Text(verbatim: "")
                Text("\(mark)\(Text(caption).foregroundStyle(Theme.ink))")
            }
            .font(.ticket(.detail))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !MotionPolicy.isStill(reduceMotion: reduceMotion) else { return }
            if finished { replays += 1 } else { paused.toggle() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenExample)
        // Still (reduced motion, low power), the week is drawn at once: nothing to pause, the
        // same as the tap (2026-11-18: it offered «Pausar» and left a false ⏸).
        .accessibilityActions {
            if !still {
                Button(actionName) {
                    if finished { replays += 1 } else { paused.toggle() }
                }
            }
        }
        // Again when the rule changes, on a tap at the end, or when it goes still (low power).
        .task(id: Run(mode: mode, replays: replays, still: MotionPolicy.isStill(reduceMotion: reduceMotion))) { await play() }
    }

    /// Drawn at once and still (reduced motion, low power): nothing plays, so nothing pauses.
    private var still: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) }

    /// What VoiceOver offers on the drawing while it plays.
    private var actionName: String {
        if finished { return String(localized: "Ver otra vez") }
        if paused { return String(localized: "Seguir") }
        return String(localized: "Pausar")
    }

    /// What VoiceOver reads for the drawing: the rule it shows, in one sentence.
    private var spokenExample: String {
        if mode == .carry {
            return String(localized: "Ejemplo: lo que sobra un día pasa completo al día siguiente; lo que te pasas se le quita.")
        }
        return String(localized: "Ejemplo: lo que sobra o falta un día se reparte parejo entre todos los días que quedan.")
    }

    // MARK: Pieces

    private func column(_ index: Int) -> some View {
        let allowance = shown[index]
        let day = demo.days[index]
        let isOver = spent[index] && day.spent > allowance
        return VStack(spacing: Theme.Space.xxxs) {
            Text(whole(allowance))
                .font(.ticket(.micro))
                .foregroundStyle(allowance > AllowanceDemo.perDay ? Theme.good
                                 : allowance < AllowanceDemo.perDay ? Theme.danger : Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(Theme.MinimumScale.figure)
                .contentTransition(.numericText())
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: Theme.Radius.tile)
                    .strokeBorder(today == index ? Theme.brass : Theme.brassLow,
                                  style: StrokeStyle(lineWidth: Theme.Stroke.hairline,
                                                     dash: today == index ? [] : Theme.Dash.dotted))
                    .frame(height: height(allowance))
                RoundedRectangle(cornerRadius: Theme.Radius.tile)
                    .fill(isOver ? Theme.danger : Theme.brass)
                    .frame(height: spent[index] ? height(day.spent) : Theme.Space.none)
            }
            .frame(height: max(height(allowance), spent[index] ? height(day.spent) : Theme.Space.none),
                   alignment: .bottom)
            Text("\(index + 1)")
                .font(.ticket(.micro))
                .foregroundStyle(today == index ? Theme.ink : Theme.faint)
        }
        .frame(maxWidth: .infinity)
    }

    private func coinLabel(_ amount: Decimal) -> some View {
        Text((amount >= 0 ? "+" : "−") + whole(amount.magnitude))
            .font(.ticket(.microStrong))
            .foregroundStyle(amount >= 0 ? Theme.onBrass : Theme.ink)
            .padding(.horizontal, Theme.Space.xxs)
            .frame(height: Theme.Size.explainerCoin)
            .background(amount >= 0 ? Theme.good : Theme.danger, in: Capsule())
            .fixedSize()
    }

    private func center(_ index: Int, width: CGFloat, gap: CGFloat) -> CGFloat {
        width / 2 + CGFloat(index) * (width + gap)
    }

    /// Room for the biggest day (the toy week never passes $160).
    private func height(_ amount: Decimal) -> CGFloat {
        let value = CGFloat(NSDecimalNumber(decimal: max(amount, 0)).doubleValue)
        return Theme.Size.explainerBars * value / Theme.Size.explainerScale
    }

    private func whole(_ amount: Decimal) -> String {
        amount.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }

    // MARK: Playing

    private func reset() {
        shown = Self.start
        spent = Array(repeating: false, count: Self.count)
        today = nil
        coins = []
        let perDay = whole(AllowanceDemo.perDay)
        caption = String(localized: "Una semana de ejemplo con \(perDay) por día.")
    }

    private struct Run: Hashable {
        let mode: AllowanceMode
        let replays: Int
        let still: Bool
    }

    /// The run that already reached its end: coming back on screen (the keyboard, a scroll)
    /// leaves it resting instead of playing the week again.
    @State private var played: Run?

    private func play() async {
        let run = Run(mode: mode, replays: replays, still: MotionPolicy.isStill(reduceMotion: reduceMotion))
        guard played != run else { return }
        paused = false
        finished = false
        // From the last frame to the start of the week, faded, never a jump.
        withAnimation(run.still ? nil : Theme.Motion.Explainer.fill) { reset() }
        if MotionPolicy.isStill(reduceMotion: reduceMotion) {
            // Still and finished: every day spent and every move already made.
            for move in demo.moves { for target in move.to { shown[target] += move.each } }
            spent = Array(repeating: true, count: Self.count)
            if mode == .carry {
                caption = String(localized: "Cada día recibe completo lo que sobró o faltó el anterior.")
            } else {
                caption = String(localized: "Lo que sobra o falta se reparte entre los días que quedan.")
            }
            return
        }
        do {
            guard await pause(Theme.Motion.Explainer.start) else { return }
            for index in 0..<Self.count {
                let day = demo.days[index]
                withAnimation(Theme.Motion.Explainer.fill) {
                    today = index
                    spent[index] = true
                }
                caption = dayCaption(day, number: index + 1)
                guard await pause(Theme.Motion.Explainer.dayBeat) else { return }
                guard let move = demo.moves.first(where: { $0.from == index }) else { continue }
                coins = move.to.map { Coin(amount: move.each, from: index, to: $0) }
                guard await pause(Theme.Motion.Explainer.coinWait) else { return }
                withAnimation(Theme.Motion.Explainer.travel) {
                    for position in coins.indices { coins[position].arrived = true }
                }
                guard await pause(Theme.Motion.Explainer.travelTime) else { return }
                withAnimation(Theme.Motion.Explainer.fill) {
                    for target in move.to { shown[target] += move.each }
                    coins = []
                }
                caption = moveCaption(day, number: index + 1, move: move)
                guard await pause(Theme.Motion.Explainer.dayBeat) else { return }
            }
            let spentText = whole(demo.spent)
            let budgetText = whole(demo.budget)
            let leftText = whole(demo.budget - demo.spent)
            caption = String(localized: "Fin: gastaste \(spentText) de \(budgetText); sobraron \(leftText), igual con las dos reglas. Toca para verlo otra vez.")
            finished = true
            played = run
        }
    }

    /// «Día 2: podías $100, gastaste $60; sobraron $40.»: each a whole sentence for the catalog.
    private func dayCaption(_ day: AllowanceDemo.Day, number: Int) -> String {
        let allowance = whole(day.allowance)
        let spentText = whole(day.spent)
        if day.left >= 0 {
            let left = whole(day.left)
            return String(localized: "Día \(number): podías \(allowance), gastaste \(spentText); sobraron \(left).")
        }
        let over = whole(-day.left)
        return String(localized: "Día \(number): podías \(allowance), gastaste \(spentText); te pasaste \(over).")
    }

    /// Where the day's coin went: to tomorrow («Se acumula») or to each day left («Se reparte»).
    private func moveCaption(_ day: AllowanceDemo.Day, number: Int, move: AllowanceDemo.Move) -> String {
        let leftOver = day.left >= 0
        let amount = leftOver ? whole(day.left) : whole(-day.left)
        if mode == .carry {
            let tomorrow = whole(shown[number])
            if leftOver {
                return String(localized: "Día \(number): sobraron \(amount) → mañana tienes \(tomorrow).")
            }
            return String(localized: "Día \(number): te pasaste \(amount) → mañana tienes \(tomorrow).")
        }
        let sign = move.each >= 0 ? "+" : "−"
        let each = sign + whole(move.each.magnitude)
        let days = move.to.count
        if leftOver {
            return String(localized: "Día \(number): sobraron \(amount) → \(each) a cada uno de los \(days) días que quedan.")
        }
        return String(localized: "Día \(number): te pasaste \(amount) → \(each) a cada uno de los \(days) días que quedan.")
    }

    /// Waits, and says whether to go on: a switch of rule cancels this run, and a sleep that
    /// ended just as it was cancelled must not take one more step over the new run (it once
    /// filled day 5 of «Se reparte» while it was on day 2). Time stands still while paused.
    private func pause(_ seconds: Double) async -> Bool {
        var remaining = seconds
        while remaining > 0 || paused {
            let step = paused ? Theme.Motion.Explainer.tick : min(Theme.Motion.Explainer.tick, remaining)
            guard (try? await Task.sleep(for: .seconds(step))) != nil, !Task.isCancelled else { return false }
            if !paused { remaining -= step }
        }
        return true
    }
}

#Preview("Se acumula y se reparte") {
    VStack(spacing: Theme.Space.xxl) {
        AllowanceExplainer(mode: .carry, currency: "MXN")
        AllowanceExplainer(mode: .spread, currency: "MXN")
    }
    .padding(Theme.Space.screen)
    .ticketPreview()
}
