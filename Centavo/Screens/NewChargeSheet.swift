import CentavoCore
import SwiftData
import SwiftUI

/// «Agregar cobro»: how much, what it is, how often, when it comes and how it is noted, the same
/// question as in an expense (RE1). One that waits for its payment is only that; for one the app writes
/// down, a first
/// charge that already came is logged now (with its date), and the ones after it that also
/// came; one still to come waits for its day. Category and card are optional: the category
/// starts as the one suggested for the name, like a new expense.
struct NewChargeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.hiddenCategoriesKey) private var storedHidden = ""
    @AppStorage(UserCatalog.sourcesKey) private var storedSources = ""
    @State private var amountText = ""
    @State private var problem: SaveProblem?
    @State private var merchant = ""
    @State private var rule = RepeatRule.monthly
    @State private var firstDay = AppClock.now
    @State private var category = ""
    /// Once a category is picked by hand, the name no longer changes it.
    @State private var pickedCategory = false
    @State private var card = ""
    @State private var how: HowNoted
    @State private var currency: String
    /// Its price changes every time: the amount is only about what it costs.
    @State private var estimated = false
    @State private var takenName: String?
    /// «Cancelar» or a swipe down with something changed: «¿Descartar cambios?».
    @State private var askingDiscard = false
    @State private var savedOnce = false
    /// Read once when the sheet opens, not a live query of every expense.
    @State private var pastExpenses: [CategorizedExpense] = []
    @State private var knownCategories: [String] = []
    @State private var knownCards: [String] = []
    @FocusState private var amountFocused: Bool
    /// From «Novedades»: «Avisarme antes» in view, and no keyboard.
    @Environment(\.opensAtNotice) private var opensAtNotice
    /// The decimal pad has no return key: «Siguiente» beside the amount comes here (2026-11-18).
    @FocusState private var nameFocused: Bool

    /// `initialName`: a suggestion tapped on «Cobros» («Renta»), already written.
    init(initialName: String = "") {
        self.initialName = initialName
        editing = nil
        _notice = State(initialValue: NoticeChoice())
        _how = State(initialValue: Self.usualWay(of: initialName))
        _currency = State(initialValue: CurrencyPreference.current)
        _merchant = State(initialValue: initialName)
    }

    /// One still to start, to change: saving replaces it (same id), or starts it if its first
    /// charge is now today or before.
    init(editing plan: FixedPlan) {
        initialName = plan.merchant
        editing = plan
        _notice = State(initialValue: NoticeChoice(id: plan.id.uuidString, rule: plan.repeatRule, anchor: plan.firstDate))
        _how = State(initialValue: .alone)
        _currency = State(initialValue: plan.currency)
        _merchant = State(initialValue: plan.merchant)
        _amountText = State(initialValue: AmountTyping.grouped(plan.amount))
        _rule = State(initialValue: plan.repeatRule)
        _firstDay = State(initialValue: plan.firstDate)
        _category = State(initialValue: plan.category ?? "")
        // Its category was already chosen: the name no longer changes it.
        _pickedCategory = State(initialValue: plan.category != nil)
        _card = State(initialValue: plan.card ?? "")
    }
    @State private var notice: NoticeChoice
    private let initialName: String
    private let editing: FixedPlan?
    private static let typingSettles = Duration.milliseconds(250)

    /// What a home pays is rarely paid with a card in Wallet; the rest usually is.
    private static func usualWay(of name: String) -> HowNoted {
        ["Hogar", "Servicios"].contains(FixedExpenseCatalog.category(for: name) ?? "") ? .alone : .payment
    }

    /// Something typed or picked: «Cancelar» or a swipe down ask before throwing it away.
    private var hasChanges: Bool {
        if let editing {
            return amountText != editing.amount || merchant != editing.merchant || card != (editing.card ?? "")
                || category != (editing.category ?? "") || rule != editing.repeatRule || firstDay != editing.firstDate || how != .alone || currency != editing.currency || notice.isTouched
        }
        let typed = !amountText.isEmpty || merchant != initialName || !card.isEmpty
        let picked = pickedCategory || estimated || rule != .monthly || !Calendar.current.isDate(firstDay, inSameDayAs: AppClock.now)
        // From «Novedades» the switch may be all that was touched: it closed without a word, and no notice came.
        return typed || picked || how != Self.usualWay(of: initialName) || currency != CurrencyPreference.current || notice.isTouched
    }

    private var customCategories: [LabeledIcon] { UserCatalog.decode(storedCategories) }
    private var sources: [LabeledIcon] { UserCatalog.decode(storedSources) }

    /// The same categories the expense sheet offers.
    private var categories: [String] {
        CategoryStyle.offered(known: Array(knownCategories.prefix(8)), custom: customCategories,
                              current: category, hidden: UserCatalog.decodeNames(storedHidden))
    }

    private var categoryChoice: Binding<String> {
        Binding(get: { category }, set: { category = $0; pickedCategory = true })
    }

    private var amount: Decimal? {
        guard let value = AmountParser.parseTyped(amountText)?.value, value > 0 else { return nil }
        return value
    }

    private var name: String { merchant.trimmingCharacters(in: .whitespaces) }
    /// What the save bar says: what is missing, or «Renta · Cada mes, el día 1».
    private var saveSummary: String {
        if amount == nil { return String(localized: "Falta el monto") }
        if name.isEmpty { return String(localized: "Falta qué es") }
        // The amount first and with its cents, as in the bar of an expense.
        let money = formatMoney(amount ?? 0, isoCode: currency, label: currency, main: CurrencyPreference.current)
        return "\(money) · \(name) · \(FixedWording.when(rule, from: firstDate, day: askedDay))"
    }

    /// The amount is there and the name is what's missing: the bar takes the cursor to it.
    private var nextField: NextField? {
        guard amountFocused, amount != nil, name.isEmpty else { return nil }
        return NextField("Ir al nombre") { nameFocused = true }
    }

    /// The day asked for («31») while the date is the same: what `save` keeps, and what is said.
    private var askedDay: Int? {
        guard let editing, firstDay == editing.firstDate else { return nil }
        return editing.day
    }

    /// The first charge's moment: 9:00 of the day picked, like the welcome's fixed expenses.
    private var firstDate: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: firstDay) ?? firstDay
    }

    /// What happens with the first charge. A quincena's is logged on its own date even when
    /// that is not the 15th nor the last day: said so, not found later as a charge of more
    /// (2026-11-18).
    private var firstChargeNote: String {
        let quincena = rule.kind == .semimonthly
        if firstDate > AppClock.now {
            if quincena {
                return String(localized: "Hasta su primer cobro no se anota nada. Ese día se anota, aunque no sea día 15 ni último.")
            }
            return String(localized: "Hasta su primer cobro no se anota nada.")
        }
        if Calendar.current.isDate(firstDate, inSameDayAs: AppClock.now) { return String(localized: "El primero se anota hoy.") }
        if quincena {
            return String(localized: "El primer cobro ya llegó: se anota con su fecha, aunque no sea día 15 ni último, y los que hayan llegado después.")
        }
        return String(localized: "El primer cobro ya llegó: se anota con su fecha, y los que hayan llegado después.")
    }

    /// What the category menu shows: the one picked, or that none is.
    private var categoryValue: String {
        if category.isEmpty { return String(localized: "Sin categoría") }
        return CategoryStyle.shown(category)
    }

    private var cardValue: String {
        if card.isEmpty { return String(localized: "Sin especificar") }
        return CategoryStyle.shown(card)
    }

    /// A new charge, or one still to start being changed.
    private var barTitle: LocalizedStringResource {
        if editing == nil { return "Nuevo cobro" }
        return "Cobro"
    }

    private var latest: Date { Calendar.current.date(byAdding: .year, value: 1, to: AppClock.now) ?? AppClock.now }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountInputField("Monto", text: $amountText, prompt: "0.00", identifier: "fijo-monto",
                                     symbol: CurrencySymbol.of(currency))
                        .focused($amountFocused)
                    TicketMenuPicker("Moneda", selection: $currency, value: CurrencyPreference.flagged(currency)) {
                        CurrencyOptions(codes: offeredCurrencies)
                    }
                } header: {
                    Text("Monto").ticketCaption()
                }
                .listRowBackground(Theme.surface)

                Section {
                    TextField("Qué es", text: $merchant,
                              prompt: Text("Renta, limpieza, streaming…").foregroundStyle(Theme.faint))
                        .ticketField()
                        .textInputAutocapitalization(.sentences)
                        // Names of services are not in the dictionary (2026-11-18).
                        .autocorrectionDisabled()
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("fijo-nombre")
                        .id(KeepsNameInView.row)
                } header: {
                    Text("Qué es").ticketCaption()
                } footer: {
                    if let takenName {
                        WarningText("Ya tienes un cobro que se llama «\(takenName)»: lo tendrías dos veces.")
                            .accessibilityIdentifier("cobro-ya-existe")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    RepeatRulePicker(rule: $rule, offersYear: true)
                    DatePicker(selection: $firstDay, in: earliest...latest, displayedComponents: .date) {
                        SectionLabel(how == .alone ? "Primer cobro" : "Próximo cobro")
                    }
                    .accessibilityIdentifier("fijo-primer-cobro")
                } header: {
                    Text("Cada cuándo").ticketCaption()
                } footer: {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        HintText(String(localized: "Siguen: \(SubscriptionWords.following(rule, anchor: firstDate, day: askedDay, after: firstDate))."))
                        if how == .alone { HintText(firstChargeNote) }
                    }
                }
                .listRowBackground(Theme.surface)

                HowNotedSection(how: $how, takesEarlier: .constant(false), rule: rule,
                                facts: .init(date: firstDate, day: askedDay))
                NoticeSection(notice: $notice, rule: rule, anchor: firstDate, day: askedDay)
                    .id(NoticeSection.row)

                if how == .alone {
                    optionalSection
                } else {
                    Section {
                        Toggle(isOn: $estimated) { SectionLabel("Cambia cada vez") }
                            .tint(Theme.brass)
                            .accessibilityIdentifier("cobro-estimado")
                    } footer: {
                        if estimated { HintText("Es un estimado: se muestra con ≈ hasta que llega el pago.") }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .ticketForm()
            .modifier(ShowsNotice())
            .modifier(KeepsNameInView(isFocused: nameFocused, isEmpty: name.isEmpty))
            .scrollDismissesKeyboard(.immediately)
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle(barTitle)
            .toolbar {
                CloseItem {
                    if hasChanges { askingDiscard = true } else { dismiss() }
                }
            }
            .saveBar(saveSummary,
                     enabled: amount != nil && !name.isEmpty && !savedOnce, next: nextField, action: save)
            .onAppear(perform: load)
            .problemAlert(problem: $problem)
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: how)
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: notice)
            .task(id: name) {
                try? await Task.sleep(for: Self.typingSettles)
                guard !Task.isCancelled else { return }
                takenName = RepeatSwitch.isTaken(name, in: context, plan: editing?.id) ? name : nil
            }
            .onChange(of: merchant) { _, new in
                guard !pickedCategory else { return }
                let name = new.trimmingCharacters(in: .whitespaces)
                let hidden = UserCatalog.notAutoAssigned
                let common = FixedExpenseCatalog.category(for: name).flatMap { hidden.contains($0) ? nil : $0 }
                category = CategoryMemory.suggestion(for: name, rules: UserCatalog.categoryRules, history: pastExpenses,
                                                     hidden: hidden) ?? common ?? ""
            }
        }
        .confirmsDiscard(hasChanges: hasChanges, isAsking: $askingDiscard) { dismiss() }
    }

    /// What each one the app writes down comes with.
    private var optionalSection: some View {
        Section {
            TicketMenuPicker("Categoría", selection: categoryChoice, value: categoryValue) {
                Text("Sin categoría").tag("")
                ForEach(categories, id: \.self) { name in
                    Label(CategoryStyle.shown(name), systemImage: CategoryStyle.icon(for: name, custom: customCategories))
                        .tag(name)
                }
            }
            .accessibilityIdentifier("fijo-categoria")
            TicketMenuPicker("Forma de pago", selection: $card, value: cardValue) {
                Text("Sin especificar").tag("")
                ForEach(PaymentChoices.names(sources: sources, known: knownCards, current: card),
                        id: \.self) { name in
                    Label(CategoryStyle.shown(name), systemImage: PaymentChoices.icon(for: name, sources: sources))
                        .tag(name)
                }
            }
            .accessibilityIdentifier("fijo-tarjeta")
        } header: {
            Text("Opcional").ticketCaption()
        } footer: {
            HintText("Cada cobro llega con esta categoría y esta forma de pago.")
        }
        .listRowBackground(Theme.surface)
    }

    private var offeredCurrencies: [String] {
        CurrencyPreference.offered.contains(currency) ? CurrencyPreference.offered : CurrencyPreference.offered + [currency]
    }

    /// One that waits looks back a month at most: further, every charge would ask to be checked.
    private var earliest: Date {
        guard how == .payment else { return .distantPast }
        let month = Calendar.current.date(byAdding: .day, value: -31, to: AppClock.now) ?? AppClock.now
        return min(month, firstDay)
    }

    private func load() {
        let history = (try? context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        pastExpenses = history.map(\.categorized)
        knownCategories = CategoryMemory.known(in: pastExpenses)
        knownCards = PaymentChoices.mostUsedCards(history.prefix(300).map(\.card))
        amountFocused = editing == nil && !opensAtNotice
    }

    private func save() {
        // A second tap while the sheet goes down would add the fixed expense twice.
        guard let amount, !savedOnce else { return }
        // Started meanwhile (its day came, or another device started it): it is no longer a
        // plan, and saving would make a second one (independent review, 2026-11-02).
        if let editing, ChargeWays.plan(editing.id, in: context) == nil {
            problem = SaveProblem(title: "No se guardó el cobro",
                                  detail: String(localized: "Ya empezó mientras lo cambiabas. Ciérralo y ábrelo otra vez en «Cobros» para cambiarlo."),
                                  retry: nil)
            return
        }
        if how == .payment {
            saveWaiting(amount)
            return
        }
        // Its expense, about to get here from the other iPhone, would bring back what is changed now.
        if let editing, !FixedPlan.saved.contains(where: { $0.id == editing.id }) {
            problem = SaveProblem(title: "No se guardó el cobro",
                                  detail: String(localized: "Este cobro todavía viene de tu otro iPhone. Podrás cambiarlo en cuanto llegue."),
                                  retry: nil)
            return
        }
        let categoryName = category.trimmingCharacters(in: .whitespaces)
        let cardName = card.trimmingCharacters(in: .whitespaces)
        var plan = FixedPlan(
            merchant: String(name.prefix(ExpenseRecorder.maxMerchantLength)),
            amount: "\(amount)",
            currency: currency,
            category: categoryName.isEmpty ? nil : categoryName,
            card: cardName.isEmpty ? nil : cardName,
            rule: rule.stored,
            firstDate: firstDate
        )
        if let editing {
            plan.id = editing.id
            // «No cuenta» was said elsewhere: changing its card doesn't take it back.
            plan.counts = editing.counts
            // The day asked for («31») holds while the date is the same.
            if firstDay == editing.firstDate { plan.firstDate = editing.firstDate; plan.day = editing.day }
        }
        let others = FixedPlan.saved.filter { $0.id != editing?.id }
        // Picked by hand: the next expense from here starts with it too. Editing one, only if
        // it was changed (it opens already picked).
        let chosen = editing.map { !UserCatalog.same(categoryName, $0.category ?? "") } ?? pickedCategory
        if chosen, !categoryName.isEmpty { UserCatalog.learnCategory(categoryName, for: plan.merchant) }
        savedOnce = true
        if plan.firstDate <= AppClock.now {
            context.insert(RecurringExpenses.original(from: plan))
            do {
                try context.save()
            } catch {
                context.rollback()
                savedOnce = false
                problem = SaveProblem(title: "No se guardó el cobro", retry: save)
                return
            }
            // It started: it is no longer a plan.
            if editing != nil { FixedPlan.save(others) }
            _ = try? RecurringExpenses.logDue(in: context)
        } else {
            FixedPlan.save(others + [plan])
        }
        SubscriptionBook.describe(plan)
        notice.settle(plan.id.uuidString, rule: rule, anchor: firstDate)
        dismiss()
    }
    /// One that waits for its payment. A plan that changed to it is no longer a plan.
    private func saveWaiting(_ amount: Decimal) {
        savedOnce = true
        let look = SubscriptionWords.look(for: name, among: SubscriptionBook.saved)
        let first = Subscription.noon(of: firstDay)
        let terms = Subscription.Terms(from: Calendar.current.startOfDay(for: first), amount: amount, currency: currency,
                                       estimated: estimated, rule: rule, first: first,
                                       day: askedDay ?? Calendar.current.component(.day, from: first))
        var made = Subscription(name: name, icon: look.icon, color: look.color, terms: terms)
        made.counts = editing?.counts
        // The same charge, noted another way.
        if let editing { made.id = editing.id }
        SubscriptionBook.add(made)
        if let editing { FixedPlan.save(FixedPlan.saved.filter { $0.id != editing.id }) }
        notice.settle(made.id.uuidString, rule: rule, anchor: firstDate)
        dismiss()
    }
}

/// With the largest text, the first letter made the save bar grow from one line to three, over the name being
/// typed (2026-12-25): the form takes it to the top, as the expense's sheet does with «Comercio».
private struct KeepsNameInView: ViewModifier {
    static let row = "cobro-nombre-renglon"
    /// Once the keyboard is up and the bar has grown, or the system's own scroll undoes it.
    private static let settles = Duration.milliseconds(350)
    let isFocused: Bool
    let isEmpty: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// With the other sizes the name is never under the bar, and the form stays still.
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Moment: Hashable { let isFocused: Bool, isEmpty: Bool }

    func body(content: Content) -> some View {
        ScrollViewReader { form in
            content.task(id: Moment(isFocused: isFocused, isEmpty: isEmpty)) {
                guard isFocused, typeSize.isAccessibilitySize else { return }
                try? await Task.sleep(for: Self.settles)
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                    form.scrollTo(Self.row, anchor: .top)
                }
            }
        }
    }
}
