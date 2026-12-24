import CentavoCore
import SwiftUI

/// The payments of the welcome's example (2026-12-23), and the days gone before them.
enum WelcomeSample {
    /// What is left of it is never close to the day's total beside it: they read as one figure.
    static let figure: Decimal = 420
    static let first = SamplePayment(merchant: String(localized: "Tienda"), amount: 47.5, category: "Despensa")
    static let coming = [
        SamplePayment(merchant: String(localized: "Cafetería"), amount: 65, category: "Café"),
        SamplePayment(merchant: String(localized: "Taxi"), amount: 89, category: "Transporte", isBlue: false),
    ]
    /// How much of today went after each payment.
    static let today: [CGFloat] = [0, 0.5, 0.85]
    /// What each day gone spent, over and over.
    private static let gone: [CGFloat] = [0.5, 0.8, 0.3, 1, 0.6, 0.4, 0.9, 0.7, 0.2, 0.6, 0.85, 0.25]

    static func spent(on day: Int) -> CGFloat { gone[(max(day, 1) - 1) % gone.count] }
}

/// A fixed expense typed on the welcome, saved as a repeating expense when it closes.
struct FixedDraft: Identifiable {
    let id = UUID()
    let name: String
    let amount: Decimal
    let day: Int
}

/// A fixed expense about to be added: «Renta», or no name for «Otro».
struct FixedStart: Identifiable {
    let name: String
    var id: String { name }
}

/// How much and which day (O2, 2026-12-23): one fixed expense at a time, in a sheet of its own.
struct FixedDraftSheet: View {
    let start: FixedStart
    let currency: String
    /// The days that already have one.
    let stamped: Set<Int>
    let add: (FixedDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amountText = ""
    @State private var day = 1
    @State private var askingDiscard = false
    @FocusState private var focused: Field?
    private enum Field { case name, amount }

    private var asksName: Bool { start.name.isEmpty }
    private var shownName: String { (asksName ? name : start.name).trimmingCharacters(in: .whitespaces) }
    private var amount: Decimal? {
        guard let value = AmountParser.parse(amountText)?.value, value > 0 else { return nil }
        return value
    }
    private var hasChanges: Bool { !amountText.isEmpty || !name.isEmpty }
    private var isReady: Bool { amount != nil && !shownName.isEmpty }

    /// Added once: a second tap while the sheet leaves doesn't add a second rent.
    @State private var addedOnce = false

    var body: some View {
        NavigationStack {
            ScrollView { fields }
                .scrollDismissesKeyboard(.interactively)
                .background(Theme.background.ignoresSafeArea())
                .safeAreaInset(edge: .bottom) { addButton }
                .navigationBarTitleDisplayMode(.inline)
                .ticketBarTitle(asksName ? String(localized: "Otro gasto fijo") : start.name)
                .toolbar {
                    CloseItem { if hasChanges { askingDiscard = true } else { dismiss() } }
                }
        }
        .confirmsDiscard(hasChanges: hasChanges, isAsking: $askingDiscard) { dismiss() }
        .presentationBackground(Theme.background)
        .onAppear { focused = asksName ? .name : .amount }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            if asksName {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Qué es").ticketCaption()
                    TextField("Qué es", text: $name, prompt: Text("Gimnasio, agua, colegiatura…").foregroundStyle(Theme.faint))
                        .ticketField()
                        .textInputAutocapitalization(.words)
                        // Names of services are not in the dictionary (2026-11-18).
                        .autocorrectionDisabled()
                        .focused($focused, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focused = .amount }
                        .accessibilityIdentifier("bienvenida-fijo-nombre")
                }
            }
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Cuánto").ticketCaption()
                AmountInputField("Cuánto", text: $amountText, prompt: "0", identifier: "bienvenida-fijo-monto",
                                 symbol: CurrencySymbol.of(currency))
                    .focused($focused, equals: .amount)
            }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("¿Qué día te lo cobran?").ticketCaption()
                WelcomeFixedCalendar(stamped: stamped, chosen: $day)
            }
        }
        .padding(Theme.Space.screen)
    }

    private var addButton: some View {
        Button {
            guard !addedOnce, let amount, isReady else { return }
            addedOnce = true
            add(FixedDraft(name: shownName, amount: amount, day: day))
            dismiss()
        } label: {
            PrimaryButtonLabel("Agregar gasto fijo")
        }
        .ticketProminent()
        .disabled(!isReady)
        .accessibilityIdentifier("bienvenida-fijo-agregar")
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.background)
    }
}

/// The month as a calendar for the fixed expenses: tap a day to choose it, and each one added is
/// stamped on its day in brass, once (not in a loop). A day 31 in a shorter month lands on the last.
struct WelcomeFixedCalendar: View {
    let stamped: Set<Int>
    @Binding var chosen: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let days = Calendar.current.range(of: .day, in: .month, for: AppClock.now)?.count ?? 30
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.Space.xxs), count: 7)

    var body: some View {
        LazyVGrid(columns: columns, spacing: Theme.Space.xxs) {
            ForEach(1...days, id: \.self) { day in
                let isStamped = stamped.contains(where: { min($0, days) == day })
                Button { chosen = day } label: {
                    Text("\(day)")
                        .font(.ticket(.micro))
                        .foregroundStyle(isStamped ? Theme.onBrass : day == chosen ? Theme.brass : Theme.muted)
                        // A whole touch target tall: at 28 pt the finger landed on the day above
                        // or below (UX review, 2026-11-11).
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget)
                        .background {
                            RoundedRectangle(cornerRadius: Theme.Radius.tile)
                                .fill(isStamped ? Theme.brass : .clear)
                                .scaleEffect(isStamped ? Theme.Size.barFullScale : Theme.Size.stampFrom)
                                .opacity(isStamped ? Theme.Opacity.visible : Theme.Opacity.hidden)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.Radius.tile)
                                .strokeBorder(day == chosen ? Theme.brass : Theme.hairline, lineWidth: Theme.Stroke.hairline)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animation(Theme.Motion.animation(Theme.Motion.settle, reduceMotion: reduceMotion), value: isStamped)
                .accessibilityLabel(spokenCell(day, stamped: isStamped))
                .accessibilityAddTraits(day == chosen ? .isSelected : [])
            }
        }
        // One control for VoiceOver (2026-11-18): up to 31 buttons «Día N» to swipe through,
        // with nothing saying they choose the charge's day. Swipe up or down to change it.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Día del cobro")
        .accessibilityValue(spokenDay)
        .accessibilityAdjustableAction { direction in
            chosen = direction == .increment ? min(chosen + 1, days) : max(chosen - 1, 1)
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private var spokenDay: String {
        let taken = stamped.contains { min($0, days) == chosen }
        let day = chosen
        if day >= RepeatRule.lastDayOfMonth {
            if taken { return String(localized: "el último día del mes, con un fijo") }
            return String(localized: "el último día del mes")
        }
        if taken { return String(localized: "el día \(day), con un fijo") }
        return String(localized: "el día \(day)")
    }

    private func spokenCell(_ day: Int, stamped: Bool) -> String {
        if stamped { return String(localized: "Día \(day), con un fijo") }
        return String(localized: "Día \(day)")
    }
}

#Preview("Un gasto fijo") {
    FixedDraftSheet(start: FixedStart(name: "Renta"), currency: "MXN", stamped: [12]) { _ in }
        .ticketPreview()
}
