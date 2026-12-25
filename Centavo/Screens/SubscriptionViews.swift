import CentavoCore
import SwiftData
import SwiftUI

/// The subscriptions' sheet, at whatever it was opened for (SU2, 2026-12-24).
struct SubscriptionSheet: View {
    let route: SubscriptionRoute

    var body: some View {
        switch route {
        case .detail(let id): NavigationStack { SubscriptionDetailView(id: id, isRoot: true) }
        case .add: NewChargeSheet()
        case .verify(let id, let due): ChargeCheckView(id: id, due: due)
        case .join(let found): JoinPaymentsView(found: found)
        case .doubled(let item): DoubledChargeView(item: item)
        case .expense(let id): WrittenChargeView(id: id)
        case .plan(let id):
            if let plan = FixedPlan.saved.first(where: { $0.id == id }) { NewChargeSheet(editing: plan) } else { ChargesView() }
        case .all: ChargesView()
        }
    }
}

/// A charge the app wrote down, or the one it repeats, in its own sheet. Gone meanwhile, the list.
private struct WrittenChargeView: View {
    let id: PersistentIdentifier
    @Environment(\.modelContext) private var context
    @State private var expense: Expense?
    @State private var isGone = false

    var body: some View {
        shown.onAppear(perform: find)
    }

    @ViewBuilder private var shown: some View {
        if let expense {
            ExpenseEditorView(expense: expense)
        } else if isGone {
            ChargesView()
        } else {
            Theme.background
        }
    }

    /// Apart from `body`: in one expression it took the compiler too long.
    private func find() {
        guard expense == nil else { return }
        let wanted = id
        let one = FetchDescriptor<Expense>(predicate: #Predicate { $0.persistentModelID == wanted })
        expense = (try? context.fetch(one))?.first
        isGone = expense == nil
    }
}

/// The subscription's symbol, name and price, leading every sheet about it.
private struct SubscriptionHead: View {
    let name: String
    let icon: String
    let color: Color
    let price: String
    let detail: String
    /// How it is noted: «Se anota cuando llega tu pago».
    var how: String?
    /// «Pagado el 3 dic», «Por verificar», «Próximo el 26 dic».
    var status: String?
    var needsLook = false
    /// No longer charged: drawn in grey, as in the list.
    var isOver = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var tile = Theme.Size.subscriptionTile
    @ScaledMetric(relativeTo: .title2) private var symbol = Theme.Size.subscriptionSymbol

    var body: some View {
        let ink = isOver ? Theme.muted : color
        HStack(spacing: Theme.Space.m) {
            // With accessibility type it took half the sheet and pushed the payments out of it.
            if !typeSize.isAccessibilitySize {
                Image(systemName: icon)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.medium)
                    .foregroundStyle(ink)
                    .frame(width: symbol, height: symbol)
                    .frame(width: tile, height: tile)
                    .background(ink.opacity(Theme.Opacity.tagFill), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                Text(name)
                    .rowName()
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(price)
                    .font(.ticket(.heading))
                    .foregroundStyle(isOver ? Theme.muted : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(Theme.MinimumScale.figure)
                ExpenseMetaText(detail)
                if let how { ExpenseMetaText(how) }
                if let status {
                    Text(status)
                        .font(.ticket(.hint))
                        .foregroundStyle(needsLook ? Theme.ink : Theme.muted)
                        .accessibilityIdentifier("estado-suscripcion")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .plainRowInsets()
    }
}

/// A line of a sheet: what it is and, at the other end, what it says.
private struct FactRow: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: some View { Text(title).font(.ticket(.body)).foregroundStyle(Theme.ink) }
    private var fact: some View { Text(value).font(.ticket(.callout)).foregroundStyle(Theme.muted) }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                AdaptiveStack(spacing: Theme.Space.s) { name; fact }
            } else {
                // Half and half, two dates broke in two lines with room to spare (2026-12-25).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.s) {
                        name
                        Spacer(minLength: Theme.Space.none)
                        fact
                    }
                    HStack(spacing: Theme.Space.s) {
                        name.frame(maxWidth: .infinity, alignment: .leading)
                        fact.multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .frame(minHeight: Theme.Size.tapTarget)
        .accessibilityElement(children: .combine)
        .evenRow()
    }
}

/// The expenses near a subscription's charges, resolved. Read again on every change.
struct SubscriptionLedger {
    let rows: [Expense]
    let charges: [SubscriptionCharge]
    let payments: [SubscriptionPayment]
    /// The expenses couldn't be read: nothing may be taken as missing.
    var isUnread = false

    /// Only one subscription's charges, with the rows they point at.
    func only(_ id: UUID) -> SubscriptionLedger {
        SubscriptionLedger(rows: rows, charges: charges.filter { $0.subscription == id }, payments: payments,
                           isUnread: isUnread)
    }

    /// The first charge from today that isn't already paid. For a ledger of `only` that one.
    func next(of one: Subscription, now: Date = AppClock.now) -> (date: Date, terms: Subscription.Terms)? {
        let done = Set(charges.filter { !$0.isNext }.map { Subscription.dueKey($0.due) })
        var from = now
        while let next = one.nextDue(from: from) {
            if !done.contains(Subscription.dueKey(next.date)) { return next }
            guard let after = Calendar.current.date(byAdding: .day, value: 1, to: next.date) else { return nil }
            from = after
        }
        return nil
    }

    /// The charges of the last year and what is left of this month; `due`, a day that must be in it
    /// too (next month's charge, or one from long ago).
    @MainActor static func read(_ all: [Subscription], primary: String, in context: ModelContext,
                                around due: Date? = nil, now: Date = AppClock.now) -> SubscriptionLedger {
        let calendar = Calendar.current
        let oldest = min(now, due.flatMap { calendar.date(byAdding: .month, value: 11, to: $0) } ?? now)
        let start = calendar.date(byAdding: .month, value: -13, to: oldest) ?? oldest
        let end = MonthNavigator.bounds(of: max(now, due ?? now)).end
        let edge = calendar.date(byAdding: .month, value: 1, to: end) ?? end
        let near = FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= start && $0.date < edge },
                                            sortBy: [SortDescriptor(\.date)])
        let found = try? context.fetch(near)
        let rows = found ?? []
        let payments = SubscriptionBook.payments(rows, primary: primary)
        let window = DateInterval(start: calendar.date(byAdding: .month, value: 1, to: start) ?? start, end: end)
        let charges = SubscriptionCharges.resolve(all, payments: payments, covering: DateInterval(start: start, end: edge),
                                                  in: window, now: now)
        return SubscriptionLedger(rows: rows, charges: charges, payments: payments, isUnread: found == nil)
    }
}

/// One subscription: what it costs, when it comes next, what was paid, and how to change it.
struct SubscriptionDetailView: View {
    let id: UUID
    /// It leads its own sheet, with the «✕»; otherwise it was pushed from the list.
    var isRoot = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(Subscription.key, store: SubscriptionBook.defaults) private var stored = ""
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @AppStorage(ReminderChoice.key, store: SubscriptionBook.defaults) private var storedReminders = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing = false
    @State private var checking: CheckedDue?
    @State private var removal: Removal?

    private struct CheckedDue: Identifiable {
        let due: Date
        var id: Date { due }
    }

    private enum Removal: Identifiable {
        case cancel, delete
        var id: Self { self }
    }

    private var primary: String { CurrencyPreference.resolve(storedCurrency) }

    var body: some View {
        let all = Subscription.decode(stored)
        Group {
            if let one = all.first(where: { $0.id == id }) {
                form(one, SubscriptionLedger.read(all, primary: primary, in: context).only(id))
            } else {
                Theme.background
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .ticketBarTitle("Cobro")
        .toolbar {
            if isRoot { CloseItem { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Editar") { editing = true }
                    .font(.ticket(.button))
                    .foregroundStyle(Theme.brass)
                    .accessibilityIdentifier("editar-suscripcion")
            }
        }
        // Changed there to be written down by the app, it is no longer one of these.
        .sheet(isPresented: $editing, onDismiss: { if !SubscriptionBook.saved.contains(where: { $0.id == id }) { dismiss() } }) {
            if let one = SubscriptionBook.saved.first(where: { $0.id == id }) { SubscriptionEditorView(editing: one) }
        }
        .sheet(item: $checking) { ChargeCheckView(id: id, due: $0.due) }
        .confirmsRemoval(of: $removal, question: question) { answer in
            switch answer {
            case .cancel:
                let paid = SubscriptionLedger.read(SubscriptionBook.saved, primary: primary, in: context).only(id).charges
                SubscriptionBook.change(id) { $0.cancel(now: AppClock.now, paid: paid) }
            case .delete:
                dismiss()
                SubscriptionBook.remove(id)
            }
        }
    }

    private func question(_ removal: Removal) -> TicketQuestion {
        let name = SubscriptionBook.saved.first { $0.id == id }?.name
        switch removal {
        case .cancel:
            return TicketQuestion(title: String(localized: "¿Dejar de repetir este cobro?"), name: name,
                                  note: String(localized: "Al día deja de esperar sus cobros. No lo cancela con la empresa, y lo que ya pagaste se queda."),
                                  verb: String(localized: "Dejar de repetir"), keep: String(localized: "Conservar"))
        case .delete:
            return TicketQuestion(title: String(localized: "¿Borrar este cobro?"), name: name,
                                  note: String(localized: "Tus gastos no cambian: solo dejan de estar juntos aquí."),
                                  verb: String(localized: "Borrar"), keep: String(localized: "Conservar"))
        }
    }

    private func price(_ amount: Decimal, _ currency: String, estimated: Bool = false) -> String {
        SubscriptionWords.price(amount, currency: currency, main: primary, isEstimated: estimated)
    }

    private func form(_ one: Subscription, _ ledger: SubscriptionLedger) -> some View {
        let terms = one.current
        let isCancelled = one.isCancelled(now: AppClock.now)
        let paid = ledger.charges.filter(\.isPaid).reversed()
        let asks = ledger.charges.filter(\.isAsk)
        let when = terms.repeatRule.describe(anchor: terms.first, day: terms.day)
        let next = isCancelled ? nil : ledger.next(of: one)
        return Form {
            Section {
                SubscriptionHead(name: one.name, icon: one.icon, color: Theme.categories[min(max(one.color, 0), Theme.categories.count - 1)],
                                 price: price(terms.value, terms.currency, estimated: terms.estimated),
                                 detail: when.prefix(1).uppercased() + when.dropFirst(),
                                 how: isCancelled ? nil : String(localized: "Se anota cuando llega tu pago"),
                                 status: isCancelled ? nil : status(asks: asks, lastPaid: paid.first, next: next?.date, rule: terms.repeatRule),
                                 needsLook: !asks.isEmpty, isOver: isCancelled)
            }
            if !asks.isEmpty {
                Section {
                    ForEach(asks, id: \.due) { ask in
                        Button { checking = CheckedDue(due: ask.due) } label: {
                            IconRow("¿Se cobró el \(shortDay(ask.due))?", systemImage: "questionmark.circle") { RowChevron() }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .evenRow()
                    }
                }
                .listRowBackground(Theme.surface)
            }
            Section {
                if isCancelled {
                    FactRow(title: one.until.map { String(localized: "Ya no se cobra desde el \(shortDay($0))") }
                        ?? String(localized: "Ya no se cobra"), value: "")
                } else if let next {
                    FactRow(title: SubscriptionWords.saysYear(next.date, rule: next.terms.repeatRule)
                                ? SubscriptionWords.yearDay(next.date) : SubscriptionWords.day(next.date),
                            value: price(next.terms.value, next.terms.currency, estimated: next.terms.estimated))
                    FactRow(title: String(localized: "Siguen"),
                            value: SubscriptionWords.following(next.terms.repeatRule, anchor: next.terms.first, day: next.terms.day, after: next.date))
                }
                if !isCancelled { NoticeToggle(isOn: noticeChoice(one), isFact: true) }
            } header: {
                if isCancelled { Text("Cancelado").ticketCaption() } else { Text("Próximo cobro").ticketCaption() }
            } footer: {
                if !isCancelled { noticeHint(one) }
            }
            .listRowBackground(Theme.surface)
            history(Array(paid), ledger)
            Section {
                if isCancelled {
                    Button { SubscriptionBook.change(id) { $0.resume(now: AppClock.now) } } label: {
                        LinkActionLabel("Se cobra otra vez")
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button { removal = .cancel } label: { LinkActionLabel("Dejar de repetir") }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("cancelar-suscripcion")
                }
                DestructiveRowButton("Borrar cobro", identifier: "borrar-suscripcion") { removal = .delete }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .evenRow()
        }
        .ticketForm()
        .staysUnderItsBar()
        .startsWithItsHead()
        .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: storedReminders)
    }

    private func isNoticed(_ one: Subscription) -> Bool { ReminderChoice.decode(storedReminders)[one.id.uuidString]?.isOn == true }

    /// Kept at once: there is nothing to save here.
    private func noticeChoice(_ one: Subscription) -> Binding<Bool> {
        Binding(get: { isNoticed(one) }, set: { isOn in
            ReminderBook.set(one.id.uuidString, to: isOn)
            ChargeNotices.refresh()
            if isOn { Task { await ChargeNotices.ask() } }
        })
    }

    private func noticeHint(_ one: Subscription) -> some View {
        let isOn = isNoticed(one)
        return NoticeHint(isOn: isOn, rule: one.current.repeatRule,
                          next: isOn ? ChargeNotices.next(of: one.id.uuidString, in: context) : nil)
    }

    /// The payments joined to it: a tap takes one apart.
    @ViewBuilder private func history(_ paid: [SubscriptionCharge], _ ledger: SubscriptionLedger) -> some View {
        Section {
            if paid.isEmpty { HintText("Todavía no hay pagos de este cobro.") }
            ForEach(paid, id: \.due) { charge in
                Menu {
                    if let payment = charge.payment {
                        Button("No es de este cobro", systemImage: "arrow.uturn.backward") {
                            SubscriptionBook.change(id) { $0.separate(payment, from: charge.due) }
                        }
                    }
                } label: {
                    FactRow(title: paidDay(charge.date), value: price(charge.amount, charge.currency))
                        .contentShape(Rectangle())
                }
                .disabled(charge.payment == nil)
                .evenRow()
            }
        } header: {
            Text("Pagos").ticketCaption()
        } footer: {
            if !paid.isEmpty { HintText("Toca uno si no es de este cobro. El gasto no se borra.") }
        }
        .listRowBackground(Theme.surface)
    }

    private func shortDay(_ date: Date) -> String { SubscriptionWords.shortDay(date) }

    /// Where it stands: what needs a look, or this month's payment, or when it comes.
    private func status(asks: [SubscriptionCharge], lastPaid: SubscriptionCharge?, next: Date?, rule: RepeatRule) -> String? {
        if !asks.isEmpty { return String(localized: "Por verificar") }
        if let lastPaid, MonthNavigator.isSameMonth(lastPaid.date, as: AppClock.now) {
            return String(localized: "Pagado el \(shortDay(lastPaid.date))")
        }
        return next.map { date in
            let day = SubscriptionWords.saysYear(date, rule: rule) ? SubscriptionWords.yearDay(date) : shortDay(date)
            return String(localized: "Próximo el \(day)")
        }
    }

    /// As in the rest of the sheets; the year only when it isn't this one.
    private func paidDay(_ date: Date) -> String {
        if Calendar.current.isDate(date, equalTo: AppClock.now, toGranularity: .year) { return SubscriptionWords.day(date) }
        return SubscriptionWords.yearDay(date)
    }
}

/// A charge that isn't clear (CF1): which payment it was, that it is missing, or that it didn't come.
struct ChargeCheckView: View {
    let id: UUID
    let due: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(Subscription.key, store: SubscriptionBook.defaults) private var stored = ""
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    /// What was charged, when the amount changes each time.
    @State private var amountText = ""
    @State private var problem: SaveProblem?
    /// A second tap while the sheet goes down would write the expense twice.
    @State private var answered = false

    private var primary: String { CurrencyPreference.resolve(storedCurrency) }

    var body: some View {
        let all = Subscription.decode(stored)
        NavigationStack {
            Group {
                if let one = all.first(where: { $0.id == id }) {
                    form(one, SubscriptionLedger.read(all, primary: primary, in: context, around: due).only(id))
                } else {
                    Theme.background
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Revisar cobro")
            .toolbar { CloseItem { dismiss() } }
            .problemAlert(problem: $problem)
        }
    }

    private func form(_ one: Subscription, _ ledger: SubscriptionLedger) -> some View {
        let charge = ledger.charges.first { Calendar.current.isDate($0.due, inSameDayAs: due) }
        let dueDay = Calendar.current.dateInterval(of: .day, for: due)
        let terms = dueDay.flatMap { one.dues(in: $0).first?.terms } ?? one.current
        var likely: [SubscriptionPayment] = []
        if case .ask(let found) = charge?.state { likely = found }
        let price = SubscriptionWords.price(terms.value, currency: terms.currency, main: primary, isEstimated: terms.estimated)
        let day = SubscriptionWords.shortDay(due)
        return Form {
            Section {
                SubscriptionHead(name: one.name, icon: one.icon, color: Theme.categories[min(max(one.color, 0), Theme.categories.count - 1)],
                                 price: price, detail: hasCome ? String(localized: "Se esperaba el \(day)")
                                     : String(localized: "Se espera el \(day)"))
            }
            if !likely.isEmpty {
                Section {
                    ForEach(likely, id: \.index) { payment in
                        Button { join(payment) } label: { candidate(ledger.rows[payment.index], payment) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("candidato-\(payment.index)")
                            .evenRow()
                    }
                } header: {
                    if likely.count == 1 { Text("¿Fue este pago?").ticketCaption() } else { Text("¿Fue uno de estos?").ticketCaption() }
                } footer: {
                    if likely.count == 1 {
                        HintText("Si es este, queda junto a \(one.name). No se anota otra vez.")
                    } else {
                        HintText("El que elijas queda junto a \(one.name). No se anota otra vez.")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            // Before its day there is nothing missing: written down, it got a date to come and the real
            // payment made it two (2026-12-24).
            if hasCome, !ledger.isUnread { writing(one, terms, price: price) }
            Section {
                // Also on its very day: another purchase may have cost the same.
                if isAwaited, !likely.isEmpty {
                    Button {
                        SubscriptionBook.change(id) { one in likely.forEach { one.separate($0, from: due) } }
                        dismiss()
                    } label: { LinkActionLabel("Todavía no llega", alignment: .leading) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("todavia-no-llega")
                        .evenRow()
                }
                Button {
                    SubscriptionBook.change(id) { $0.skip(due) }
                    dismiss()
                } label: { LinkActionLabel("Esta vez no se cobró", alignment: .leading) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("no-se-cobro")
                    .evenRow()
            }
            .listRowBackground(Theme.surface)
        }
        .ticketForm()
        .staysUnderItsBar()
        .startsWithItsHead()
        .scrollDismissesKeyboard(.immediately)
    }

    /// Its day isn't over.
    private var isAwaited: Bool { Calendar.current.startOfDay(for: due) >= Calendar.current.startOfDay(for: AppClock.now) }
    /// Its day is here, or passed.
    private var hasCome: Bool { Calendar.current.startOfDay(for: due) <= AppClock.now }

    private func writing(_ one: Subscription, _ terms: Subscription.Terms, price: String) -> some View {
        Section {
            if terms.estimated {
                AmountInputField("Monto", text: $amountText, prompt: "\(terms.value)", identifier: "cobro-monto",
                                 symbol: CurrencySymbol.of(terms.currency))
            }
            Button { write(one, terms) } label: {
                LinkActionLabel(terms.estimated ? String(localized: "Anotar el gasto")
                    : String(localized: "Anotar \(price)"), alignment: .leading)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("anotar-cobro")
            .evenRow()
        } header: {
            Text("Se cobró y no está anotado").ticketCaption()
        }
        .listRowBackground(Theme.surface)
    }

    private func candidate(_ row: Expense, _ payment: SubscriptionPayment) -> some View {
        let category = row.category ?? ""
        let colors = CatalogColors.current
        let custom = UserCatalog.decode(UserDefaults.standard.string(forKey: UserCatalog.categoriesKey) ?? "")
        return ExpenseRowLayout(name: row.shownName, tile: CategoryIconTile(
            icon: category.isEmpty ? "tag" : CategoryStyle.icon(for: category, custom: custom),
            color: category.isEmpty ? nil : colors.category(category), background: Theme.raised), amountHasNote: true) {
            ExpenseMetaText(SubscriptionWords.day(row.date))
        } amount: {
            // The answer in words, in brass like the other two: a plain row read as a fact (2026-12-24).
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Space.xxxs) {
                Text(SubscriptionWords.price(payment.amount, currency: payment.currency, main: primary))
                    .font(.ticket(.rowAmount))
                    .foregroundStyle(Theme.ink)
                Text("Es este")
                    .font(.ticket(.footnoteStrong))
                    .foregroundStyle(Theme.brass)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func join(_ payment: SubscriptionPayment) {
        SubscriptionBook.change(id) { $0.join(payment, to: due) }
        dismiss()
    }

    /// Writes the missing expense down, a normal one, and joins it.
    private func write(_ one: Subscription, _ terms: Subscription.Terms) {
        guard !answered else { return }
        let typed = AmountParser.parseTyped(amountText)?.value
        let amount = terms.estimated ? (typed ?? terms.value) : terms.value
        guard amount > 0 else { return }
        // Asked again: its payment may have come in with this sheet open.
        let ledger = SubscriptionLedger.read(SubscriptionBook.saved, primary: primary, in: context, around: due).only(id)
        guard !ledger.isUnread, hasCome,
              !ledger.charges.contains(where: { $0.isPaid && Calendar.current.isDate($0.due, inSameDayAs: due) }) else { return dismiss() }
        answered = true
        let merchant = String(one.name.prefix(ExpenseRecorder.maxMerchantLength))
        let expense = Expense(amount: amount, currencyMarker: terms.currency, merchant: merchant,
                              date: min(Subscription.noon(of: due), AppClock.now), category: SubscriptionBook.category)
        context.insert(expense)
        do {
            try context.save()
        } catch {
            context.rollback()
            answered = false
            problem = SaveProblem(title: "No se guardó el gasto") { write(one, terms) }
            return
        }
        let payment = SubscriptionPayment(index: 0, date: expense.date, amount: amount, currency: terms.currency, merchant: merchant)
        SubscriptionBook.change(id) { $0.join(payment, to: due) }
        dismiss()
    }
}

/// Payments that repeat, offered as one subscription (DU1): nothing is joined until «Juntar».
struct JoinPaymentsView: View {
    let found: RepeatedPayment

    @Environment(\.dismiss) private var dismiss
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @State private var icon = ""
    @State private var color = 0
    @State private var answered = false

    var body: some View {
        let primary = CurrencyPreference.resolve(storedCurrency)
        let price = SubscriptionWords.price(found.amount, currency: found.currency, main: primary, isEstimated: found.isEstimated)
        NavigationStack {
            Form {
                Section {
                    SubscriptionHead(name: found.name, icon: icon.isEmpty ? "tag" : icon, color: Theme.categories[color],
                                     price: price, detail: String(localized: "Cada mes, hacia el día \(found.usualDay())"))
                } footer: {
                    NoteText("Estos pagos se repiten. Si los juntas, Al día te dice cuándo viene el siguiente. Tus gastos no cambian.")
                }
                Section {
                    ForEach(found.payments.reversed(), id: \.index) { payment in
                        FactRow(title: SubscriptionWords.day(payment.date),
                                value: SubscriptionWords.price(payment.amount, currency: payment.currency, main: primary))
                    }
                } header: {
                    Text("\(found.payments.count) pagos").ticketCaption()
                }
                .listRowBackground(Theme.surface)
                IconAndColorSections(icons: SubscriptionWords.icons, icon: $icon, color: $color)
            }
            .ticketForm()
            .staysUnderItsBar()
            .startsWithItsHead()
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Juntar pagos")
            .toolbar { CloseItem { dismiss() } }
            .bottomBar { answers }
            .onAppear {
                guard icon.isEmpty else { return }
                (icon, color) = SubscriptionWords.look(for: found.name, among: SubscriptionBook.saved)
            }
        }
    }

    private var answers: some View {
        VStack(spacing: Theme.Space.none) {
            Button {
                guard !answered else { return }
                answered = true
                SubscriptionBook.add(found.subscription(icon: icon, color: color))
                dismiss()
            } label: { PrimaryButtonLabel("Juntar") }
                .ticketProminent()
                .accessibilityIdentifier("juntar")
            SecondaryButton("No se repite", identifier: "no-es-suscripcion") {
                SubscriptionBook.dismiss(found.id)
                dismiss()
            }
            .multilineTextAlignment(.center)
        }
        .cardMargins()
    }
}

/// «¿Es el mismo pago?»: the app wrote a charge down and Wallet brought it too (RE1, 2026-12-24). Both
/// count until it is answered: which one goes is never decided alone.
struct DoubledChargeView: View {
    let item: DoubledItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @State private var problem: SaveProblem?
    @State private var answered = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var primary: String { CurrencyPreference.resolve(storedCurrency) }

    var body: some View {
        let copy = item.found.copy
        NavigationStack {
            Form {
                Section {
                    SubscriptionHead(name: item.name, icon: SubscriptionWords.icon(for: item.name), color: Theme.brass,
                                     price: SubscriptionWords.price(copy.amount, currency: copy.currency, main: primary),
                                     detail: String(localized: "¿Se anotó dos veces?"))
                }
                Section {
                    fact(String(localized: "Ya estaba anotado"), item.found.copy)
                    fact(String(localized: "Llegó de Wallet"), item.found.payment)
                } footer: {
                    HintText("Si es el mismo, se queda el de Wallet y desde ahora Al día espera tu pago en vez de anotarlo solo.")
                }
                .listRowBackground(Theme.surface)
                // With the largest type, a bar of two answers covered what they are about.
                if typeSize.isAccessibilitySize {
                    answers
                        .listRowBackground(Color.clear)
                        .plainRowInsets()
                }
            }
            .ticketForm()
            .staysUnderItsBar()
            .startsWithItsHead()
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Por verificar")
            .toolbar { CloseItem { dismiss() } }
            .problemAlert(problem: $problem)
            .bottomBar(isShown: !typeSize.isAccessibilitySize) { answers.cardMargins() }
        }
    }

    private func fact(_ title: String, _ row: DoubledCharge.Row) -> some View {
        FactRow(title: "\(title) · \(SubscriptionWords.shortDay(row.date))",
                value: SubscriptionWords.price(row.amount, currency: row.currency, main: primary))
    }

    private var answers: some View {
        VStack(spacing: Theme.Space.none) {
            Button(action: keepOne) { PrimaryButtonLabel("Es el mismo pago") }
                .ticketProminent()
                .accessibilityIdentifier("es-el-mismo")
            SecondaryButton("Son dos pagos distintos", identifier: "son-dos") {
                SubscriptionBook.dismiss(item.id)
                dismiss()
            }
            .multilineTextAlignment(.center)
        }
    }

    private func keepOne() {
        guard !answered else { return }
        // Read again: either may have been deleted meanwhile, and then there is nothing to decide.
        let copyID = item.copy, paymentID = item.payment
        let pair = (try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate {
            $0.persistentModelID == copyID || $0.persistentModelID == paymentID
        }))) ?? []
        guard let copy = pair.first(where: { $0.persistentModelID == copyID }),
              let payment = pair.first(where: { $0.persistentModelID == paymentID }) else {
            dismiss()
            return
        }
        do {
            try RepeatSwitch.keepPayment(payment, insteadOf: copy, in: context, primary: primary)
            answered = true
            dismiss()
        } catch {
            problem = SaveProblem(title: "No se juntaron los pagos", retry: keepOne)
        }
    }
}

/// A new subscription, or one being changed. A change rules from the next charge: the ones already
/// paid keep what they cost.
struct SubscriptionEditorView: View {
    let editing: Subscription?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @State private var amountText: String
    @State private var currency: String
    @State private var name: String
    @State private var estimated: Bool
    @State private var rule: RepeatRule
    @State private var next: Date
    /// The date it opened with: untouched, its days stay as they were.
    @State private var openedNext: Date
    @State private var icon: String
    @State private var color: Int
    /// Picked by hand: the name no longer changes the symbol.
    @State private var pickedLook: Bool
    /// «Solo» makes it one the app writes down (`RepeatSwitch.turnAlone`).
    @State private var how = HowNoted.payment
    @State private var notice: NoticeChoice
    @State private var problem: SaveProblem?
    @State private var opened: [AnyHashable] = []
    @State private var askingDiscard = false
    @State private var savedOnce = false
    @FocusState private var amountFocused: Bool
    @FocusState private var nameFocused: Bool

    init(editing: Subscription?) {
        self.editing = editing
        let terms = editing?.current
        let look = SubscriptionWords.look(for: "", among: SubscriptionBook.saved)
        _amountText = State(initialValue: terms.map { AmountTyping.grouped($0.amount) } ?? "")
        _currency = State(initialValue: terms?.currency ?? CurrencyPreference.current)
        _name = State(initialValue: editing?.name ?? "")
        _estimated = State(initialValue: terms?.estimated ?? false)
        _rule = State(initialValue: terms?.repeatRule ?? .monthly)
        // A cancelled one, as if it went on: with today's date, a new name moved its day.
        var going = editing
        going?.untilDay = nil
        let next = going?.nextDue(from: AppClock.now)?.date ?? Subscription.noon(of: AppClock.now)
        _next = State(initialValue: next)
        _openedNext = State(initialValue: next)
        _icon = State(initialValue: editing?.icon ?? look.icon)
        _color = State(initialValue: editing?.color ?? look.color)
        _pickedLook = State(initialValue: editing != nil)
        _notice = State(initialValue: editing.map { NoticeChoice(id: $0.id.uuidString, rule: $0.current.repeatRule, anchor: next) } ?? NoticeChoice())
    }

    private var snapshot: [AnyHashable] { [amountText, currency, name, estimated, rule.stored ?? "", next, icon, color, how, notice.chosen] }
    private var hasChanges: Bool { !opened.isEmpty && opened != snapshot }

    private var amount: Decimal? {
        guard let value = AmountParser.parseTyped(amountText)?.value, value > 0 else { return nil }
        return value
    }
    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    /// The day asked for («31») while its date is the same.
    private var askedDay: Int? {
        guard let editing, next == openedNext else { return nil }
        return editing.current.day
    }

    private var dates: ClosedRange<Date> {
        let now = AppClock.now, calendar = Calendar.current
        let early = calendar.date(byAdding: .day, value: -31, to: now) ?? now
        return min(early, next)...(calendar.date(byAdding: .month, value: 13, to: now) ?? now)
    }

    /// The same thing twice, of either kind, would be set apart twice.
    private var repeatsFixed: Bool {
        !UserCatalog.same(trimmed, editing?.name ?? "") && RepeatSwitch.isTaken(trimmed, in: context, subscription: editing?.id)
    }

    private var saveSummary: String {
        if amount == nil { return String(localized: "Falta el monto") }
        if trimmed.isEmpty { return String(localized: "Falta el nombre") }
        let when = rule.describe(anchor: next, day: askedDay)
        // The amount first and with its cents, as in the bar of an expense.
        let money = formatMoney(amount ?? 0, isoCode: currency, label: currency, main: CurrencyPreference.resolve(storedCurrency))
        return "\(estimated && how == .payment ? "≈" : "")\(money) · \(trimmed) · \(when.prefix(1).uppercased() + when.dropFirst())"
    }

    private var nextField: NextField? {
        guard amountFocused, amount != nil, trimmed.isEmpty else { return nil }
        return NextField("Ir al nombre") { nameFocused = true }
    }

    private var barTitle: LocalizedStringResource {
        if editing == nil { return "Nuevo cobro" }
        return "Cobro"
    }

    var body: some View {
        NavigationStack {
            Form {
                amountSection
                nameSection
                whenSection
                // Of one no longer charged there is nothing to write down.
                if editing?.isCancelled(now: AppClock.now) != true {
                    HowNotedSection(how: $how, takesEarlier: .constant(false), rule: rule, facts: .init(date: next, day: askedDay))
                    NoticeSection(notice: $notice, rule: rule, anchor: next, day: askedDay)
                }
                // The app writes it down with its category's.
                if how == .payment {
                    IconAndColorSections(icons: SubscriptionWords.icons,
                                         icon: Binding(get: { icon }, set: { icon = $0; pickedLook = true }), color: $color)
                }
            }
            .ticketForm()
            .scrollDismissesKeyboard(.immediately)
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle(barTitle)
            .toolbar { CloseItem { if hasChanges { askingDiscard = true } else { dismiss() } } }
            .saveBar(saveSummary, enabled: amount != nil && !trimmed.isEmpty && !savedOnce, next: nextField, action: save)
            .problemAlert(problem: $problem)
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: how)
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: notice)
            .onAppear {
                guard opened.isEmpty else { return }
                opened = snapshot
                amountFocused = editing == nil
            }
            .onChange(of: name) { _, new in
                guard !pickedLook else { return }
                icon = SubscriptionWords.look(for: new, among: []).icon
            }
        }
        .confirmsDiscard(hasChanges: hasChanges, isAsking: $askingDiscard) { dismiss() }
    }

    private var amountSection: some View {
        Section {
            AmountInputField("Monto", text: $amountText, prompt: "0.00", identifier: "suscripcion-monto",
                             symbol: CurrencySymbol.of(currency))
                .focused($amountFocused)
            TicketMenuPicker("Moneda", selection: $currency, value: CurrencyPreference.flagged(currency)) {
                CurrencyOptions(codes: offeredCurrencies)
            }
            if how == .payment {
                Toggle(isOn: $estimated) { SectionLabel("Cambia cada vez") }
                    .tint(Theme.brass)
                    .accessibilityIdentifier("suscripcion-estimada")
            }
        } header: {
            Text("Monto").ticketCaption()
        } footer: {
            if estimated, how == .payment { HintText("Es un estimado: se muestra con ≈ hasta que llega el pago.") }
        }
        .listRowBackground(Theme.surface)
    }

    private var offeredCurrencies: [String] {
        CurrencyPreference.offered.contains(currency) ? CurrencyPreference.offered : CurrencyPreference.offered + [currency]
    }

    private var nameSection: some View {
        Section {
            TextField("Nombre", text: $name, prompt: Text("Música, nube, gimnasio…").foregroundStyle(Theme.faint))
                .ticketField()
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .focused($nameFocused)
                .submitLabel(.done)
                .accessibilityIdentifier("suscripcion-nombre")
        } header: {
            Text("Nombre").ticketCaption()
        } footer: {
            if repeatsFixed { WarningText("Ya hay otro cobro con ese nombre: lo tendrías dos veces.") }
        }
        .listRowBackground(Theme.surface)
    }

    private var whenSection: some View {
        Section {
            RepeatRulePicker(rule: $rule, offersYear: true)
            DatePicker(selection: $next, in: dates, displayedComponents: .date) { SectionLabel("Próximo cobro") }
                .accessibilityIdentifier("suscripcion-proximo")
        } header: {
            Text("Cada cuándo").ticketCaption()
        } footer: {
            HintText(String(localized: "Siguen: \(SubscriptionWords.following(rule, anchor: next, day: askedDay, after: next))."))
        }
        .listRowBackground(Theme.surface)
    }

    private func save() {
        guard let amount, !savedOnce else { return }
        savedOnce = true
        let now = AppClock.now
        let first = Subscription.noon(of: next)
        let day = askedDay ?? Calendar.current.component(.day, from: next)
        if let editing {
            let primary = CurrencyPreference.resolve(storedCurrency)
            let ledger = SubscriptionLedger.read(SubscriptionBook.saved, primary: primary, in: context).only(editing.id)
            let lastPaid = ledger.charges.last(where: \.isPaid)?.due
            let old = editing.current
            let sameDays = rule == old.repeatRule && next == openedNext
            var terms = Subscription.Terms(from: first, amount: amount, currency: currency, estimated: estimated, rule: rule,
                                           first: sameDays ? old.first : first, day: sameDays ? old.day : day)
            terms.fromDay = old.fromDay
            terms.estimated = estimated && how == .payment
            let edit = { (one: inout Subscription) in
                one.rename(to: trimmed)
                one.icon = icon
                one.color = color
                one.change(to: terms, lastPaid: lastPaid, now: now)
            }
            if how == .alone {
                do { try RepeatSwitch.turnAlone(editing.id, from: first, in: context, primary: primary, now: now, edit: edit) } catch {
                    savedOnce = false
                    problem = SaveProblem(title: "No se guardó el cobro", retry: save)
                    return
                }
            } else {
                SubscriptionBook.change(editing.id, edit)
            }
            if !editing.isCancelled(now: now) { notice.settle(editing.id.uuidString, rule: rule, anchor: next) }
        } else {
            let terms = Subscription.Terms(from: Calendar.current.startOfDay(for: first), amount: amount, currency: currency,
                                           estimated: estimated, rule: rule, first: first, day: day)
            let made = Subscription(name: trimmed, icon: icon, color: color, terms: terms)
            SubscriptionBook.add(made)
            notice.settle(made.id.uuidString, rule: rule, anchor: next)
        }
        dismiss()
    }
}
