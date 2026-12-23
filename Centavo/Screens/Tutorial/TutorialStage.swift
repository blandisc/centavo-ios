import SwiftUI

/// What a story of «Cómo funciona» shows (O3, 2026-12-23): the caption, the figure and the boleto
/// of «Hoy», with an example that plays once and rests at its end. The same month in the four:
/// $258 for each day. Still (reduced motion, Low Power Mode, tests), only the end.
struct TutorialStage: View {
    let story: TutorialStory
    /// The payment coming in, drawn by the page over its title.
    @Binding var notice: SamplePayment?
    @Binding var flies: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The moment of the story shown, 0 before it starts.
    @State private var moment = 0

    private static let today = 12
    private static let count = 31
    private static let coffee = WelcomeSample.coming[0]
    private static let cardPayment = SamplePayment(merchant: String(localized: "Pago de tarjeta"), amount: 2_000)
    private let currency = CurrencyPreference.fallback

    private var still: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) }
    /// The last moment of each story.
    private var last: Int {
        switch story {
        case .figure, .leftover: 1
        case .uncounted: 3
        case .backup: 0
        }
    }
    private var shown: Int { still ? last : moment }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            MonthStage(caption: caption, days: days, outlined: outlined, axisLabel: axisLabel) {
                Text("Ejemplo").ticketCaption()
            } figure: {
                StageFigure(value: figure, currency: currency, tint: isOver ? Theme.danger : Theme.brass)
            } phrase: { EmptyView() }
            if story == .uncounted { uncounted }
            if story == .backup {
                PlayOnceClock(until: Theme.Motion.Onboarding.backup) { BackupArt(seconds: $0) }
                    .frame(maxWidth: .infinity)
                    .frame(height: Theme.Size.stageArt)
            }
        }
        // The title and the text say it all.
        .accessibilityHidden(true)
        .task { await play() }
    }

    // MARK: The card payment that doesn't count

    private var uncounted: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SampleRow(payment: Self.cardPayment, currency: currency, isUncounted: shown == 3)
            // The menu of a held payment. Its room is kept, so the text under it doesn't move.
            Text("No cuenta")
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(shown == 2 ? Theme.onBrass : Theme.ink)
                .padding(.horizontal, Theme.Space.m)
                .frame(minHeight: Theme.Size.tapTarget)
                .background(shown == 2 ? Theme.brass : Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .opacity(showsMenu ? Theme.Opacity.visible : Theme.Opacity.hidden)
        }
    }

    // MARK: The values of each moment

    private var showsMenu: Bool { shown == 1 || shown == 2 }
    private var isOver: Bool { story == .uncounted && shown < 3 }
    private var isTomorrow: Bool { story == .leftover && shown == 1 }
    private var outlined: Int { isTomorrow ? Self.today + 1 : Self.today }
    private var axisLabel: String { isTomorrow ? String(localized: "mañana") : String(localized: "hoy") }

    private var caption: String {
        if isOver { return String(localized: "Te pasaste hoy") }
        if isTomorrow { return String(localized: "Mañana puedes gastar") }
        return String(localized: "Hoy puedes gastar")
    }

    private var figure: Decimal {
        switch story {
        case .figure: shown == 0 ? 258 : 193
        case .leftover: shown == 0 ? 77 : 335
        case .uncounted: shown < 3 ? 1_807 : 193
        case .backup: 193
        }
    }

    private var days: [MonthTicket.Day] {
        (1...Self.count).map { number in
            var day = MonthTicket.Day(isAhead: number > Self.today)
            if number < Self.today { day.spent = WelcomeSample.spent(on: number) }
            if number == Self.today {
                day.spent = todaySpent
                day.isOver = isOver
            }
            if isTomorrow, number == Self.today + 1 { day.share = 1 }
            return day
        }
    }

    private var todaySpent: CGFloat {
        switch story {
        case .figure: shown == 0 ? 0 : 0.25
        case .leftover: 0.7
        case .uncounted: isOver ? 1 : 0.25
        case .backup: 0.25
        }
    }

    // MARK: Playing

    private func play() async {
        guard !still, await pause(Theme.Motion.Tutorial.start) else { return }
        if story == .figure {
            withAnimation(Theme.Motion.Onboarding.noticeIn) { notice = Self.coffee }
            guard await pause(Theme.Motion.Onboarding.noticeShown) else { return }
            withAnimation(Theme.Motion.Onboarding.fly) { flies = true }
            guard await pause(Theme.Motion.Onboarding.flight) else { return }
            Theme.Motion.instantly { notice = nil; flies = false }
        }
        while moment < last {
            withAnimation(Theme.Motion.Onboarding.land) { moment += 1 }
            guard await pause(Theme.Motion.Tutorial.beat) else { return }
        }
    }

    private func pause(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

#Preview("Una historia") {
    TutorialStage(story: .uncounted, notice: .constant(nil), flies: .constant(false))
        .padding(Theme.Space.screen)
        .ticketPreview()
}
