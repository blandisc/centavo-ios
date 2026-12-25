import CentavoCore
import SwiftData
import SwiftUI

/// Where a tap on a charge or on a notice goes.
enum SubscriptionRoute: Identifiable, Hashable {
    case detail(UUID)
    case add
    case verify(UUID, due: Date)
    case join(RepeatedPayment)
    /// Written down by the app and also paid with Wallet: is it the same?
    case doubled(DoubledItem)
    /// One the app writes down: the expense it is, or one still to start.
    case expense(PersistentIdentifier)
    case plan(UUID)
    /// «Cobros».
    case all

    var id: Self { self }

    init(_ item: ChargeItem) {
        switch item.source {
        case .subscription(let id, let due): self = item.status == .ask ? .verify(id, due: due) : .detail(id)
        case .expense(let id): self = .expense(id)
        case .plan(let id): self = .plan(id)
        }
    }
}

extension ChargeItem {
    var tint: Color? { color.map { Theme.categories[min(max($0, 0), Theme.categories.count - 1)] } }

    /// «Pagado», «Por verificar», «Estimado»: what the row says under the amount.
    var statusText: String? {
        switch status {
        case .paid: String(localized: "Pagado")
        case .ask: String(localized: "Por verificar")
        case .next: isEstimated ? String(localized: "Estimado") : nil
        }
    }

    /// «Cine Norte, $249.00, pagado»: the charge inside a day's sentence.
    func spoken(main: String) -> String {
        let price = spokenMoney(amount, isoCode: currency, label: "", main: main)
        switch status {
        case .paid: return String(localized: "\(name), \(price), pagado")
        case .ask: return String(localized: "\(name), \(price), por verificar")
        case .next:
            if isEstimated { return String(localized: "\(name), unos \(price), por venir") }
            return String(localized: "\(name), \(price), por venir")
        }
    }
}

extension View {
    /// An amount and, under it, how it stands: «Pagado», «Por verificar», «Estimado».
    func underStatus(_ status: String?, needsLook: Bool) -> some View { modifier(StatusUnder(status: status, needsLook: needsLook)) }

    /// A day that hasn't come, in a whole month that hasn't: its grey is enough, and dimmed on top
    /// of it, as the system does to what can't be tapped, the number could not be read.
    @ViewBuilder func dayStyle(isComing: Bool) -> some View {
        if isComing { buttonStyle(SteadyDayStyle()) } else { buttonStyle(.plain) }
    }
}

private struct SteadyDayStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct StatusUnder: ViewModifier {
    let status: String?
    let needsLook: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Space.xxxs) {
            // An amount is never cut: the name gives way, and with accessibility type it shrinks.
            content
                .lineLimit(1)
                .minimumScaleFactor(Theme.MinimumScale.figure)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            if let status {
                Text(status)
                    .font(.ticket(.hint))
                    .foregroundStyle(needsLook ? Theme.ink : Theme.muted)
                    // As far as the quiet line of the row grows, no more: it outweighed the amount.
                    .dynamicTypeSize(...ExpenseRowLayout<EmptyView, EmptyView>.largestMetaType)
            }
        }
    }
}

/// A charge as a row, the same in the opened day and in «Cobros que vienen».
struct ChargeRow: View {
    let item: ChargeItem
    let currency: String
    var perforated = true
    /// The day is already said right above.
    var saysDay = true
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var metaParts: [Text] {
        saysDay ? [Text(SubscriptionWords.listDay(item.date, underItsMonth: true)), Text(item.ruleText)] : [Text(item.ruleText)]
    }

    private var amount: some View {
        Text(SubscriptionWords.price(item.amount, currency: item.currency, main: currency, isEstimated: item.isEstimated))
            .font(.ticket(.rowAmount))
            .foregroundStyle(Theme.ink)
            .underStatus(item.statusText, needsLook: item.status == .ask)
            .lineLimit(1)
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
    }

    var body: some View {
        Button(action: open) {
            ExpenseRowLayout(name: item.name, tile: CategoryIconTile(icon: item.icon, color: item.tint),
                             amountHasNote: item.statusText != nil) {
                ExpenseMetaText(parts: metaParts)
            } amount: {
                amount
            }
            .overlay(alignment: .top) { if perforated { Perforation() } }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(SubscriptionWords.day(item.date)). \(item.spoken(main: currency))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("cobro-\(item.name)")
    }
}

/// Something to answer: a charge that isn't clear, or a payment that repeats. A card, over the
/// quiet rows, with its verb at the end.
private struct ChargeNotice: View {
    let icon: String
    let color: Color?
    let title: String
    let detail: String
    let verb: LocalizedStringResource
    let identifier: String
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Space.m) {
                if !typeSize.isAccessibilitySize { CategoryIconTile(icon: icon, color: color, background: Theme.raised) }
                AdaptiveStack(spacing: Theme.Space.s) {
                    VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                        Text(title)
                            .font(.ticket(.bodyMedium))
                            .foregroundStyle(Theme.ink)
                        ExpenseMetaText(detail)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verb)
                        .font(.ticket(.footnoteStrong))
                        .foregroundStyle(Theme.brass)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ticketPanel()
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.panel))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

/// «Cobros que vienen»: under the calendar, what is still to leave this month, what needs an answer
/// and what looks like a subscription (SU2, 2026-12-24).
struct UpcomingCharges: View {
    let charges: MonthCharges
    let currency: String
    let month: Date
    /// The month on screen: over, this one or to come.
    let isPast: Bool
    let isFuture: Bool
    /// «Ya se apartaron $759 para suscripciones.», with a budget; `nil`, nothing.
    var setApart: String?
    @Binding var showsAll: Bool
    let open: (SubscriptionRoute) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rows: [ChargeItem] { isPast ? charges.paid : charges.next }
    private var isEmpty: Bool { charges.items.isEmpty && !charges.hasSubscriptions }

    private var monthName: String { month.formatted(.dateTime.month(.wide).locale(Locale.current)) }

    private var title: String {
        if isPast { return String(localized: "Cobros pagados") }
        if isFuture { return String(localized: "Cobros del mes") }
        return String(localized: "Cobros que vienen")
    }

    private var emptyText: String {
        if isPast { return String(localized: "Sin cobros en \(monthName)") }
        if isFuture { return String(localized: "Nada por cobrarse en \(monthName)") }
        return String(localized: "Nada más por cobrarse en \(monthName)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            ForEach(charges.asks) { item in
                ChargeNotice(icon: item.icon, color: item.tint, title: String(localized: "¿Se cobró \(item.name)?"),
                             detail: "\(SubscriptionWords.day(item.date)) · \(price(item))", verb: "Revisar",
                             identifier: "revisar-\(item.name)") { open(SubscriptionRoute(item)) }
                    .padding(.bottom, item.id == charges.asks.last?.id ? Theme.Space.xl : Theme.Space.s)
            }
            ForEach(charges.doubled) { item in
                ChargeNotice(icon: "repeat", color: nil, title: String(localized: "¿\(item.name) se anotó dos veces?"),
                             detail: String(localized: "Ya estaba anotado y también llegó de Wallet"), verb: "Revisar",
                             identifier: "doble-\(item.name)") { open(.doubled(item)) }
                    .padding(.bottom, item.id == charges.doubled.last?.id ? Theme.Space.xl : Theme.Space.s)
            }
            if isEmpty { invitation } else { list }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func price(_ item: ChargeItem) -> String {
        SubscriptionWords.price(item.amount, currency: item.currency, main: currency, isEstimated: item.isEstimated)
    }

    /// Nothing written down yet: what it is for, and the two ways in.
    private var invitation: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            heading(String(localized: "Cobros"), total: nil)
            NoteText("Anota lo que se cobra solo y aquí verás qué día viene y cuánto.")
            repeatedNotice.padding(.top, charges.repeated.isEmpty ? Theme.Space.none : Theme.Space.s)
            addButton
        }
    }

    private var list: some View {
        let shown = showsAll ? rows : Array(rows.prefix(Theme.Size.chargesShown))
        return VStack(alignment: .leading, spacing: Theme.Space.none) {
            heading(title, total: rows.isEmpty ? nil
                : SubscriptionWords.totals(MonthCharges.totals(rows, main: currency), main: currency))
            if rows.isEmpty {
                NoteText(emptyText).padding(.vertical, Theme.Space.s)
            }
            ForEach(shown) { item in
                ChargeRow(item: item, currency: currency) { open(SubscriptionRoute(item)) }
                    .movesAsOne()
                    .transition(.unfold)
            }
            if rows.count > Theme.Size.chargesShown {
                Button {
                    withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) { showsAll.toggle() }
                } label: {
                    LinkActionLabel(showsAll ? String(localized: "Ver menos")
                        : String(localized: "Ver \(rows.count - Theme.Size.chargesShown) más"), alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            if let setApart {
                // Why «Hoy puedes gastar» went down with nothing spent.
                NoteText(setApart)
                    .padding(.vertical, Theme.Space.s)
                    .accessibilityIdentifier("ya-apartado")
            }
            repeatedNotice.padding(.top, charges.repeated.isEmpty ? Theme.Space.none : Theme.Space.s)
            AdaptiveStack(spacing: Theme.Space.xl, stackedSpacing: Theme.Space.s) {
                addButton
                if charges.hasSubscriptions || !charges.items.isEmpty {
                    Button { open(.all) } label: { LinkActionLabel("Ver todos", fillsWidth: false) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ver-cobros")
                }
            }
        }
    }

    /// The section's name and what it adds up to; the total goes under when both don't fit.
    private func heading(_ title: String, total: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(title).ticketCaption()
                Spacer(minLength: Theme.Space.s)
                totalText(total)
            }
            .lineLimit(1)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).ticketCaption()
                totalText(total)
            }
        }
        .padding(.bottom, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func totalText(_ total: String?) -> some View {
        if let total {
            Text(total)
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("total-cobros")
        }
    }

    private var addButton: some View {
        Button { open(.add) } label: { LinkActionLabel("Agregar cobro", systemImage: "plus", fillsWidth: false) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("agregar-cobro")
    }

    /// Only the dearest one at a time: the rest come after it.
    @ViewBuilder private var repeatedNotice: some View {
        if let found = charges.repeated.first {
            let look = SubscriptionWords.look(for: found.name, among: [])
            let price = SubscriptionWords.price(found.amount, currency: found.currency, main: currency, isEstimated: found.isEstimated)
            ChargeNotice(icon: look.icon, color: nil, title: String(localized: "«\(found.name)» se repite"),
                         detail: String(localized: "\(found.payments.count) pagos de \(price) en tus gastos"), verb: "Juntar",
                         identifier: "juntar-pagos") { open(.join(found)) }
        }
    }
}

/// What goes with the calendar folds away with it: it follows the swipe, like the page itself.
struct FoldsWithCalendar: ViewModifier {
    let motion: CarouselMotion
    @State private var height: CGFloat = .zero

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .modifier(CalendarFold(progress: motion.progress, height: height))
            .allowsHitTesting(motion.page == 1)
            .accessibilityHidden(motion.page != 1)
    }
}

private struct CalendarFold: ViewModifier, Animatable {
    var progress: CGFloat
    let height: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let share = min(max(progress, 0), 1)
        content
            // Squared, like the pages: it is mostly there only once the calendar is.
            .opacity(share * share)
            .frame(height: height * share, alignment: .top)
            .clipped()
    }
}

/// A month still to come: what will be charged, on its calendar. Nothing has been spent, so there
/// is no figure of the budget nor a boleto.
struct ComingHero: View {
    let charges: MonthCharges
    let month: Date
    let now: Date
    let currency: String

    private var name: String {
        let sameYear = Calendar.current.isDate(month, equalTo: now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.month(.wide).locale(Locale.current)
        return month.formatted(sameYear ? style : style.year())
    }

    var body: some View {
        let totals = MonthCharges.totals(charges.items, main: currency)
        let main = totals.first { $0.currency == currency }
        let others = totals.filter { $0.currency != currency }
        // The same block as this month's figure, so going from one to the other nothing shifts.
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text("Se cobra en \(name)").ticketCaption(strong: true)
            Text(SubscriptionWords.price(main?.amount ?? 0, currency: currency, main: currency, isEstimated: main?.isEstimated ?? false))
                .heroFigure()
                // An amount is never cut: with the largest type a six-figure one lost its end.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("total-por-venir")
            Text(others.isEmpty ? String(localized: "Todavía no empieza")
                : String(localized: "Más \(SubscriptionWords.totals(others, main: currency)) en otra moneda"))
                // The type of «Quedan $4,028 de $8,000»: with a smaller one the calendar moved.
                .font(.ticket(.callout))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
