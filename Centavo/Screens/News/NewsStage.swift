import SwiftUI

/// The example of a news, with the pieces of «Hoy»: it plays once and rests at its end. Always inside
/// a dashed ticket and with «Ejemplo» over it: nobody may take it for their own money.
struct NewsStage: View {
    let demo: NewsDemo
    /// Another number starts it over.
    var take = 0
    /// The large types and «Reducir movimiento» see it at its end.
    let isStill: Bool
    /// It rests at its end: the next one may take its place.
    var ended: () -> Void = {}

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The three take the room of the tallest: what is under them never moves.
            ChargeExample(moment: ChargeExample.last, chip: nil, flies: false).hidden()
            NoticeExample(isTold: true).hidden()
            Group {
                switch demo {
                case .charge: ChargePlay(isStill: isStill, ended: ended)
                case .notice: NoticePlay(isStill: isStill, ended: ended)
                case .report: ReportPlay(isStill: isStill, ended: ended)
                }
            }
            .id([take, demo.hashValue])
            .transition(isStill ? .identity : .storyChange)
        }
        // A picture: past this its words broke in two. The rows under it grow all they need.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(Theme.Space.l)
        .ticketOutline(.emphasis)
        // The rows say it all.
        .accessibilityHidden(true)
    }
}

/// What tells the example from the person's own day: in ink, as the title of the ticket.
private struct ExampleMark: View {
    var body: some View { Text("Ejemplo").foregroundStyle(Theme.ink).ticketCaption(strong: true) }
}

/// Plays the moments of an example one after the other. `flight`: the one that flies, and what it
/// causes comes as it lands.
@MainActor
private func playMoments(_ moments: Int, still: Bool, flight: Int? = nil, _ show: (Int) -> Void) async -> Bool {
    guard !still else { return false }
    guard await pause(Theme.Motion.News.start) else { return false }
    for moment in 1...moments {
        show(moment)
        guard await pause(moment == moments ? Theme.Motion.News.rest
                          : moment == flight ? Theme.Motion.Onboarding.flight : Theme.Motion.News.beat) else { return false }
    }
    return true
}

private func pause(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }

/// The month of the examples: the 12th, with what the welcome's days spent.
private enum NewsSample {
    static let currency = CurrencyPreference.fallback
    static let count = 31
    static let rentDay = 28
    /// $412 a day; with the rent set apart over the 31, $258.
    static let before: Decimal = 412
    static let after: Decimal = 258
    static let rent: Decimal = 4_774

    static func money(_ amount: Decimal) -> String {
        amount.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }

    static func days(until today: Int, rent marked: Bool) -> [MonthTicket.Day] {
        (1...count).map { number in
            MonthTicket.Day(spent: number < today ? WelcomeSample.spent(on: number) : 0,
                            isMarked: marked && number == rentDay, isAhead: number > today)
        }
    }
}

// MARK: Cobros

/// The rent goes to its day and «Hoy puedes gastar» comes down.
private struct ChargePlay: View {
    let isStill: Bool
    let ended: () -> Void
    @State private var moment = 0

    var body: some View {
        ChargeExample(moment: isStill ? ChargeExample.last : moment,
                      chip: moment == 1 || moment == 2 ? String(localized: "Renta · \(NewsSample.money(NewsSample.rent))") : nil,
                      flies: moment == 2)
            .task {
                let done = await playMoments(ChargeExample.last, still: isStill, flight: 2) { next in
                    withAnimation(next == 1 ? Theme.Motion.quick : next == 2 ? Theme.Motion.Onboarding.fly : Theme.Motion.Onboarding.land) {
                        moment = next
                    }
                }
                if done { ended() }
            }
    }
}

private struct ChargeExample: View {
    /// 0, before; 1, the rent shows; 2, it goes to its day; 3, it is set apart.
    let moment: Int
    let chip: String?
    let flies: Bool
    static let last = 3

    private var isApart: Bool { moment == Self.last }

    var body: some View {
        MonthStage(caption: String(localized: "Hoy puedes gastar"), days: NewsSample.days(until: 12, rent: isApart), outlined: 12,
                   landing: NewsSample.rentDay, landings: isApart ? 1 : 0) {
            ExampleMark()
        } figure: {
            StageFigure(value: isApart ? NewsSample.after : NewsSample.before, currency: NewsSample.currency)
        } phrase: {
            Text("La renta ya está apartada.")
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isApart ? Theme.Opacity.visible : Theme.Opacity.hidden)
        }
        .fixedFlight(chip, flies: flies)
    }
}

// MARK: Avisarme antes

/// The day before, the iPhone's own notice.
private struct NoticePlay: View {
    let isStill: Bool
    let ended: () -> Void
    @State private var moment = 0

    var body: some View {
        NoticeExample(isTold: isStill || moment > 0)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .task {
                let done = await playMoments(1, still: isStill) { next in
                    withAnimation(Theme.Motion.Onboarding.noticeIn) { moment = next }
                }
                if done { ended() }
            }
    }
}

private struct NoticeExample: View {
    let isTold: Bool

    var body: some View {
        MonthStage(caption: String(localized: "Un día antes"), days: NewsSample.days(until: NewsSample.rentDay - 1, rent: true),
                   outlined: NewsSample.rentDay - 1, landing: NewsSample.rentDay, landings: isTold ? 1 : 0) {
            ExampleMark()
        } figure: {
            PhoneNoticeCard(title: String(localized: "Mañana se cobra \(String(localized: "Renta"))"),
                            words: String(localized: "\(NewsSample.money(NewsSample.rent)), cada mes.")) { AppIconTile() }
                .padding(.top, Theme.Space.xs)
                .opacity(isTold ? Theme.Opacity.visible : Theme.Opacity.hidden)
                .offset(y: isTold ? Theme.Space.none : -Theme.Size.newsRise)
        } phrase: { EmptyView() }
    }
}

/// The app's own icon, as the iPhone puts it in a notice.
private struct AppIconTile: View {
    private static let icon: UIImage? = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let files = (icons?["CFBundlePrimaryIcon"] as? [String: Any])?["CFBundleIconFiles"] as? [String]
        return files?.last.flatMap { UIImage(named: $0) }
    }()

    var body: some View {
        if let icon = Self.icon {
            Image(uiImage: icon).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
        }
    }
}

// MARK: Algo no se anotó bien

/// The mail already written, and what never goes in it, crossed out one by one.
private struct ReportPlay: View {
    let isStill: Bool
    let ended: () -> Void
    @State private var moment = 0

    private static let kept: [LocalizedStringResource] = ["Tus montos", "Tus comercios", "Tus tarjetas"]
    private var shown: Int { isStill ? Self.kept.count : moment }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text("Tu correo").ticketCaption(strong: true)
                Spacer(minLength: Theme.Space.none)
                ExampleMark()
            }
            Text("Al día: algo no se anotó bien")
                .font(.ticket(.bodyStrong))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Cuéntanos qué pasó.")
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.muted)
            Spacer(minLength: Theme.Space.none)
            VStack(spacing: Theme.Space.none) {
                ForEach(Self.kept.indices, id: \.self) { index in
                    let isOut = shown > index
                    HStack(spacing: Theme.Space.s) {
                        Text(Self.kept[index])
                            .strikethrough(isOut, color: Theme.muted)
                            .foregroundStyle(isOut ? Theme.muted : Theme.ink)
                        Spacer(minLength: Theme.Space.none)
                        Text("no van")
                            .foregroundStyle(Theme.good)
                            .modifier(PrintedLine(isShown: isOut))
                    }
                    .font(.ticket(.footnote))
                    .padding(.vertical, Theme.Space.s)
                    .overlay(alignment: .top) { Perforation() }
                }
            }
        }
        .task {
            let done = await playMoments(Self.kept.count, still: isStill) { next in
                withAnimation(Theme.Motion.quick) { moment = next }
            }
            if done { ended() }
        }
    }
}

/// A line that prints: it comes in from a little under its place. Its room is always there.
struct PrintedLine: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? Theme.Opacity.visible : Theme.Opacity.hidden)
            .offset(y: isShown ? Theme.Space.none : Theme.Size.newsRise)
    }
}

#Preview("Cobros") { NewsStage(demo: .charge, isStill: false).ticketPreview() }
#Preview("Avisarme antes") { NewsStage(demo: .notice, isStill: false).ticketPreview() }
#Preview("Algo no se anotó bien") { NewsStage(demo: .report, isStill: false).ticketPreview() }
