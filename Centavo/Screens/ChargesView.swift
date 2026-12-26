import CentavoCore
import SwiftData
import SwiftUI

/// «··· › Cobros»: everything that comes back, in one list (NO2, 2026-12-24): what the app writes
/// down by itself (rent) and what waits for its payment (the gym), when each comes next, and what
/// this month still has coming, which «Hoy puedes gastar» already sets apart.
struct ChargesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// With VoiceOver the swipe is in its actions: the footer says so (2026-11-19).
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Expense> { $0.repeatsMonthly == true }) private var originals: [Expense]
    @AppStorage(FixedPlan.key) private var storedPlans = ""
    @AppStorage(Subscription.key, store: SubscriptionBook.defaults) private var storedSubscriptions = ""
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @AppStorage(ReminderChoice.key, store: SubscriptionBook.defaults) private var storedReminders = ""
    @State private var noticeAccess: ChargeNotices.Access?
    /// The card just answered, while it fades: what is below comes up once it is gone.
    @State private var answered: Answered?
    @AppStorage(BudgetStore.key) private var storedBudget = ""
    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.categoryColorsKey) private var storedCategoryColors = ""
    /// The new charge being written, with the name of a suggestion if one was tapped.
    @State private var adding: NewCharge?
    /// One the app writes down, opened as the expense it started from.
    @State private var editing: Expense?
    /// One still to start, opened to change it.
    @State private var editingPlan: FixedPlan?
    /// One that waits for its payment, opened.
    @State private var opened: SubscriptionRoute?
    /// A charge about to stop or be deleted, waiting for the answer.
    @State private var confirming: Row?
    @State private var saveProblem: SaveProblem?

    private var primary: String { CurrencyPreference.resolve(storedCurrency) }

    private struct Answered {
        let ids: [String]
        /// It was the question; if not, the one that says they can't sound.
        let wasAsked: Bool
    }

    /// One of the two kinds, as a row.
    private struct Row: Identifiable {
        enum Kind { case alone(FixedItem), waiting(Subscription) }
        let id: String
        let kind: Kind
        let name: String
        let amount: Decimal
        let currency: String
        var isEstimated = false
        /// The day it is known by: the one that needs an answer, else the next.
        let day: Date?
        var asks = false
        let ruleText: String
        let icon: String
        let color: Color?
    }

    private struct Lists {
        var running: [Row] = []
        var stopped: [Row] = []
        var arrived: Decimal = 0
        var coming: Decimal = 0
    }

    private func read() -> Lists {
        let now = AppClock.now
        let saved = FixedPlan.decode(storedPlans)
        let plans = saved + ChargeWays.onTheirWay(originals: originals, plans: saved, now: now)
        let subscriptions = Subscription.decode(storedSubscriptions)
        var lists = Lists()
        lists.running = FixedOutlook.items(originals: originals, plans: plans, now: now).map(alone)
        let ledger = SubscriptionLedger.read(subscriptions, primary: primary, in: context)
        // The first charge of each that needs a look: its day is the one to say, not the next one's.
        let asking = Dictionary(ledger.charges.filter(\.isAsk).map { ($0.subscription, $0.due) }, uniquingKeysWith: min)
        for one in subscriptions {
            if one.isCancelled(now: now) {
                lists.stopped.append(waiting(one, day: nil, asks: false))
            } else {
                lists.running.append(waiting(one, day: asking[one.id] ?? ledger.only(one.id).next(of: one)?.date,
                                             asks: asking[one.id] != nil))
            }
        }
        // What needs an answer leads; then, the first to come; the same day, the dearest first.
        let order = { (row: Row) in row.asks ? Date.distantPast : row.day ?? .distantFuture }
        lists.running.sort { (order($0), $1.amount, $0.id) < (order($1), $0.amount, $1.id) }
        lists.stopped.sort { $0.name < $1.name }

        let month = MonthNavigator.bounds(of: now)
        let rows = ledger.rows.filter { $0.date >= month.start && $0.date <= now }
        let part = SubscriptionBook.budgetPart(subscriptions, rows: rows, primary: primary, month: now, now: now, in: context)
        lists.arrived = rows
            .filter { $0.isFixed || part.paid.contains($0.persistentModelID) }
            .filter { CurrencyResolver.isoCode(for: $0.currencyMarker, primary: primary) == primary }
            .reduce(Decimal(0)) { $0 + $1.counted }
        lists.coming = part.reserved + FixedOutlook.reserved(originals: originals, plans: plans, primary: primary, now: now)
        return lists
    }

    private func alone(_ item: FixedItem) -> Row {
        let category = (item.original?.category ?? item.plan?.category).flatMap { $0.isEmpty ? nil : $0 }
        let colors = CatalogColors(categories: storedCategoryColors, sources: "")
        let rule = item.original?.rule ?? item.plan?.repeatRule ?? .monthly
        // The look it had while it waited, unless it was moved to another category since.
        let look = category == SubscriptionBook.category
            ? (item.original?.fixedID ?? item.plan?.id.uuidString).flatMap { Subscription.looks(storedSubscriptions)[$0] } : nil
        return Row(id: item.id, kind: .alone(item), name: item.name, amount: item.amount,
                   currency: CurrencyResolver.isoCode(for: item.currency, primary: primary) ?? item.currency, day: item.next,
                   ruleText: SubscriptionWords.rule(rule),
                   icon: look?.icon ?? category.map { CategoryStyle.icon(for: $0, custom: UserCatalog.decode(storedCategories)) } ?? SubscriptionWords.icon(for: item.name),
                   color: look.map { Self.palette($0.color) } ?? category.map(colors.category))
    }

    private static func palette(_ place: Int) -> Color { Theme.categories[min(max(place, 0), Theme.categories.count - 1)] }

    private func waiting(_ one: Subscription, day: Date?, asks: Bool) -> Row {
        let terms = one.current
        let color = Self.palette(one.color)
        return Row(id: one.id.uuidString, kind: .waiting(one), name: one.name, amount: terms.value, currency: terms.currency,
                   isEstimated: terms.estimated, day: day, asks: asks, ruleText: SubscriptionWords.rule(terms.repeatRule),
                   icon: one.icon, color: day == nil ? nil : color)
    }

    private struct NewCharge: Identifiable {
        let name: String
        var id: String { name }
    }

    /// A common charge offered with one tap: `id` names it for the tests in any
    /// language, `name` is what is shown and written.
    private struct Suggestion: Hashable {
        let id: String
        let name: String
    }

    /// Common ones, one tap each, not already there.
    private func suggestions(besides names: [String]) -> [Suggestion] {
        Self.commonFixed.filter { suggestion in !names.contains { UserCatalog.same($0, suggestion.name) } }
    }

    private static var commonFixed: [Suggestion] {
        [Suggestion(id: "Renta", name: String(localized: "Renta")),
         Suggestion(id: "Luz", name: String(localized: "Luz")),
         Suggestion(id: "Internet", name: "Internet"),
         Suggestion(id: "Celular", name: String(localized: "Celular")),
         Suggestion(id: "Streaming", name: String(localized: "Streaming")),
         Suggestion(id: "Música", name: String(localized: "Música")),
         Suggestion(id: "Gimnasio", name: String(localized: "Gimnasio")),
         Suggestion(id: "Agua", name: String(localized: "Agua")),
         Suggestion(id: "Gas", name: String(localized: "Gas"))]
    }

    var body: some View {
        let lists = read()
        let offered = suggestions(besides: lists.running.map(\.name))
        NavigationStack {
            // In two stages: as one chain the compiler took too long to check its types.
            let list = List {
                // Only while there is nothing: with charges, the list says it by itself (2026-12-24).
                if lists.running.isEmpty, lists.stopped.isEmpty {
                    Section {
                        // The system's own row insets: on the line of the section headers and the
                        // rows' text on every iPhone (16 or 20 pt, depending on its width).
                        explainer
                            .listRowBackground(Color.clear)
                            .listRowInsets(.vertical, Theme.Space.none)
                    }
                }

                if !lists.running.isEmpty {
                    Section {
                        monthSummary(arrived: lists.arrived, coming: lists.coming)
                    } header: {
                        Text("Este mes").ticketCaption()
                    }
                    .listRowBackground(Theme.surface)
                }

                let forgotten = answered.map { $0.wasAsked ? $0.ids : [] } ?? unasked(lists.running)
                if !forgotten.isEmpty { suggestion(forgotten) }
                let quiet = answered.map { $0.wasAsked ? [] : $0.ids } ?? silenced(lists.running)
                if !quiet.isEmpty { silencedNote(quiet) }

                Section {
                    ForEach(lists.running) { row in
                        Button { open(row) } label: { label(row) }
                            .buttonStyle(.plain)
                            .evenRow()
                            // No role: a destructive swipe would take the row out before the question.
                            .swipeActions(edge: .trailing) { swipe(row) }
                    }
                    Button { adding = NewCharge(name: "") } label: {
                        AddRowLabel("Agregar cobro")
                    }
                    .evenRow()
                    .accessibilityIdentifier("agregar-cobro")
                } header: {
                    Text("Se repiten").ticketCaption()
                } footer: {
                    if !lists.running.isEmpty, voiceOver {
                        HintText("Toca uno para cambiarlo. Para que deje de repetirse, usa las acciones de VoiceOver; lo ya anotado se queda.")
                    } else if !lists.running.isEmpty {
                        HintText("Toca uno para cambiarlo. Desliza a la izquierda para que deje de repetirse; lo ya anotado se queda.")
                    }
                }
                .listRowBackground(Theme.surface)

                if !lists.stopped.isEmpty {
                    Section {
                        ForEach(lists.stopped) { row in
                            Button { open(row) } label: { label(row) }.buttonStyle(.plain).evenRow()
                        }
                    } header: {
                        Text("Ya no se cobran").ticketCaption()
                    }
                    .listRowBackground(Theme.surface)
                }

                if !offered.isEmpty {
                    Section {
                        suggestionChips(offered)
                            .listRowBackground(Color.clear)
                    } header: {
                        Text(lists.running.isEmpty ? "Empieza con uno" : "¿Te falta alguno?").ticketCaption()
                    }
                }
            }
            .ticketForm()
            .staysUnderItsBar()
            .startsWithItsHead()
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: lists.running.map(\.id))
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Cobros")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                        .font(.ticket(.footnoteStrong))
                        .accessibilityIdentifier("hoja-listo")
                }
            }
            list
            .confirmsRemoval(of: $confirming, question: removalQuestion, onConfirm: stop)
            .problemAlert(problem: $saveProblem)
            .sheet(item: $adding) { NewChargeSheet(initialName: $0.name) }
            .sheet(item: $editing) { ExpenseEditorView(expense: $0) }
            .sheet(item: $editingPlan) { NewChargeSheet(editing: $0) }
            .sheet(item: $opened) { SubscriptionSheet(route: $0) }
            .onAppear { _ = try? RecurringExpenses.logDue(in: context) }
            .tracksNoticeAccess($noticeAccess)
        }
    }

    /// The yearly ones there already were when the notices came, of which nothing was said. Asked once.
    private func unasked(_ rows: [Row]) -> [String] {
        let said = ReminderChoice.decode(storedReminders)
        return said[ReminderBook.suggestionID] == nil ? yearly(rows).filter { said[$0] == nil } : []
    }

    /// Said yes to, and this iPhone doesn't let them sound: it can't just go away.
    private func silenced(_ rows: [Row]) -> [String] {
        let said = ReminderChoice.decode(storedReminders)
        guard noticeAccess == .denied, said[ReminderBook.suggestionID]?.isOn == true else { return [] }
        return yearly(rows).filter { said[$0]?.isOn == true }
    }

    private func yearly(_ rows: [Row]) -> [String] {
        rows.compactMap { row -> String? in
            let rule: RepeatRule, id: String?
            switch row.kind {
            case .waiting(let one): (rule, id) = (one.current.repeatRule, one.id.uuidString)
            case .alone(let item):
                // Money back is not charged.
                guard item.amount > 0 else { return nil }
                (rule, id) = (item.original?.rule ?? item.plan?.repeatRule ?? .monthly, item.original?.fixedID ?? item.plan?.id.uuidString)
            }
            return id.flatMap { ChargeReminders.isYearly(rule) ? $0 : nil }
        }
    }

    private var cardOpacity: Double { answered == nil ? Theme.Opacity.visible : Theme.Opacity.hidden }

    private func suggestion(_ ids: [String]) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("¿Quieres un aviso antes de los que se cobran cada año?")
                    .font(.ticket(.body))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                NoteText("Son los que más se olvidan. Te avisa una semana antes o, si falta menos, un día antes o esa misma mañana.")
            }
            .padding(.vertical, Theme.Space.s)
            .accessibilityElement(children: .combine)
            .opacity(cardOpacity)
            .fadingRow(isGone: answered != nil)
            Button { answer(ids, wasAsked: true, isOn: true) } label: { LinkActionLabel("Sí, avísame", alignment: .leading) }
                .buttonStyle(.borderless)
                .evenRow()
                .opacity(cardOpacity)
                .fadingRow(isGone: answered != nil)
                .accessibilityIdentifier("avisos-anuales-si")
            Button { answer(ids, wasAsked: true, isOn: false) } label: { LinkActionLabel("No avisarme", alignment: .leading, isQuiet: true) }
                .buttonStyle(.borderless)
                .evenRow()
                .opacity(cardOpacity)
                .fadingRow(isGone: answered != nil, isLast: true)
                .accessibilityIdentifier("avisos-anuales-no")
        } header: {
            Text("Avisos").ticketCaption().opacity(cardOpacity)
        }
    }

    private func silencedNote(_ ids: [String]) -> some View {
        Section {
            NoticesOffText().padding(.vertical, Theme.Space.s).opacity(cardOpacity).fadingRow(isGone: answered != nil)
            NoticesOffLink().evenRow().opacity(cardOpacity).fadingRow(isGone: answered != nil)
            Button { answer(ids, wasAsked: false, isOn: false) } label: { LinkActionLabel("No avisarme", alignment: .leading, isQuiet: true) }
                .buttonStyle(.borderless)
                .evenRow()
                .opacity(cardOpacity)
                .fadingRow(isGone: answered != nil, isLast: true)
                .accessibilityIdentifier("avisos-anuales-no")
        } header: {
            Text("Avisos").ticketCaption().opacity(cardOpacity)
        }
    }

    private func answer(_ ids: [String], wasAsked: Bool, isOn: Bool) {
        guard answered == nil else { return }
        if !reduceMotion {
            withAnimation(Theme.Motion.revealOut) { answered = Answered(ids: ids, wasAsked: wasAsked) }
            Task {
                try? await Task.sleep(for: .seconds(Theme.Motion.revealOutSeconds))
                withAnimation(Theme.Motion.fold) { answered = nil }
            }
        }
        // Said at once: what fades is only the card.
        for id in ids + [ReminderBook.suggestionID] { ReminderBook.set(id, to: isOn) }
        ChargeNotices.refresh()
        if isOn { Task { await ChargeNotices.ask() } }
    }

    @ViewBuilder private func swipe(_ row: Row) -> some View {
        if case .alone(let item) = row.kind, item.original == nil {
            Button("Borrar", systemImage: "trash") { confirming = row }.tint(Theme.danger)
        } else {
            Button("Dejar de repetir", systemImage: "stop.circle") { confirming = row }.tint(Theme.danger)
        }
    }

    /// The same row as the month's list: its tile, the name and the amount; under them when it comes
    /// next and how it is noted.
    private func label(_ row: Row) -> some View {
        let facts = [row.day.map { SubscriptionWords.listDay($0) }, row.ruleText].compactMap { $0 }
        let status = row.asks ? String(localized: "Por verificar") : row.isEstimated && row.day != nil ? String(localized: "Estimado") : nil
        return ExpenseRowLayout(name: row.name, tile: CategoryIconTile(icon: row.icon, color: row.color, background: Theme.raised),
                                amountHasNote: status != nil) {
            VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                ExpenseMetaText(parts: facts.map { Text($0) })
                if let how = howText(row) {
                    Text(how)
                        .font(.ticket(.hint))
                        .foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("como-\(row.name)")
                }
            }
        } amount: {
            Text(SubscriptionWords.price(row.amount, currency: row.currency, main: primary, isEstimated: row.isEstimated))
                .font(.ticket(.rowAmount))
                .foregroundStyle(row.day == nil ? Theme.muted : Theme.ink)
                .underStatus(status, needsLook: row.asks)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("renglon-\(row.name)")
    }

    private func howText(_ row: Row) -> String? {
        switch row.kind {
        case .alone: String(localized: "Se anota solo")
        case .waiting: row.day == nil ? nil : String(localized: "Espera tu pago")
        }
    }

    /// What «Dejar de repetir» or «Borrar» asks first.
    private func removalQuestion(_ row: Row) -> TicketQuestion {
        let figure = SubscriptionWords.price(row.amount, currency: row.currency, main: primary, isEstimated: row.isEstimated)
        if case .alone(let item) = row.kind, item.original == nil {
            return TicketQuestion(title: String(localized: "¿Borrar este cobro?"), figure: figure, name: row.name, detail: row.ruleText,
                                  note: String(localized: "Todavía no se anota nada; ya no empezará."), verb: String(localized: "Borrar"))
        }
        var note = String(localized: "Lo ya anotado se queda; los siguientes ya no llegan.")
        if case .waiting = row.kind {
            note = String(localized: "Al día deja de esperar sus cobros. No lo cancela con la empresa, y lo que ya pagaste se queda.")
        }
        return TicketQuestion(title: String(localized: "¿Dejar de repetir este cobro?"), figure: figure, name: row.name,
                              detail: row.ruleText, note: note, verb: String(localized: "Dejar de repetir"))
    }

    /// What the screen is for, said once at the top: a new person did not know (owner, 2026-10-29).
    private var explainer: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            StepEmblem(systemImage: "repeat")
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Lo que pagas siempre")
                    .font(.ticket(.headline))
                    .foregroundStyle(Theme.ink)
                // With the largest type it filled the screen before the first charge.
                if !typeSize.isAccessibilitySize {
                    Text(explainerText)
                        .font(.ticket(.footnote))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.top, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(String(localized: "Lo que pagas siempre")). \(explainerText)")
    }

    /// Without a budget there is no «Hoy puedes gastar» to set anything apart from (2026-11-18).
    private var explainerText: String {
        if BudgetStore.amount(from: storedBudget) != nil {
            return String(localized: "La renta, la luz, el gimnasio. Al día los anota solos o los reconoce cuando llega tu pago, y aparta desde hoy lo que falta del mes.")
        }
        return String(localized: "La renta, la luz, el gimnasio. Al día los anota solos o los reconoce cuando llega tu pago.")
    }

    private func money(_ amount: Decimal, _ currency: String) -> String {
        SubscriptionWords.price(amount, currency: currency, main: primary)
    }

    /// The month's charges against the budget they come out of (C2, 2026-12-22): «$2,000 de
    /// tus $8,000», what was charged, what is to come and what is left for the rest.
    private func monthSummary(arrived: Decimal, coming: Decimal) -> some View {
        let total = arrived + coming
        let budget = BudgetStore.amount(from: storedBudget)
        return VStack(alignment: .leading, spacing: Theme.Space.sm) {
            FigureTitle(figure: money(total, primary), sentence: summaryTitle(total, budget))
            summaryBar(of: max(total, budget ?? 0), arrived: arrived, coming: coming)
            NoteText(summaryNote(total, budget, arrived: arrived, coming: coming), color: Theme.muted)
            if budget == nil {
                NoteText("Con un presupuesto, Al día aparta lo que falta de tus cobros.", color: Theme.faint)
            }
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cobros-resumen")
    }

    /// The month's total, and what it comes out of.
    private func summaryTitle(_ total: Decimal, _ budget: Decimal?) -> String {
        let figure = money(total, primary)
        guard let budget else { return String(localized: "\(figure) en cobros") }
        return String(localized: "\(figure) de tus \(money(budget, primary))")
    }

    private func summaryNote(_ total: Decimal, _ budget: Decimal?, arrived: Decimal, coming: Decimal) -> String {
        let charged = money(arrived, primary)
        let toCome = money(coming, primary)
        var note = coming > 0 ? String(localized: "\(charged) ya se cobraron, \(toCome) por venir.")
            : String(localized: "Este mes ya no falta ninguno.")
        guard let budget else { return note }
        if total > budget {
            note += " " + String(localized: "Pasan tu presupuesto por \(money(total - budget, primary)).")
        } else {
            note += " " + String(localized: "Te quedan \(money(budget - total, primary)) para lo demás.")
        }
        return note
    }

    /// Charged in brass, still to come in a darker one, the rest of the budget in grey.
    private func summaryBar(of whole: Decimal, arrived: Decimal, coming: Decimal) -> some View {
        func share(_ part: Decimal) -> CGFloat {
            whole > 0 ? CGFloat(NSDecimalNumber(decimal: max(part, 0) / whole).doubleValue) : Theme.Space.none
        }
        let charged = share(arrived)
        let toCome = share(coming)
        return GeometryReader { proxy in
            HStack(spacing: Theme.Space.none) {
                Theme.brass.frame(width: proxy.size.width * charged)
                Theme.brassLow.frame(width: proxy.size.width * toCome)
                Theme.raised
            }
        }
        .frame(height: Theme.Size.legendDot)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func suggestionChips(_ suggestions: [Suggestion]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(suggestions, id: \.self) { suggestion in
                    TicketChip(suggestion.name, systemImage: "plus", identifier: "sugerencia-fijo-\(suggestion.id)") {
                        adding = NewCharge(name: suggestion.name)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        // The first chip on the headers' line (the row's own inset); they scroll to the edge.
        .scrollClipDisabled()
    }

    /// One already running opens as an expense; one still to start, in its own sheet; one that waits,
    /// with its payments.
    private func open(_ row: Row) {
        switch row.kind {
        case .alone(let item):
            if let original = item.original { editing = original } else { editingPlan = item.plan }
        case .waiting(let one):
            opened = row.asks ? row.day.map { .verify(one.id, due: $0) } : .detail(one.id)
        }
    }

    /// What is already noted stays; only what is to come stops.
    private func stop(_ row: Row) {
        switch row.kind {
        case .waiting(let one):
            RepeatSwitch.cancel(one.id, in: context, primary: primary)
        case .alone(let item):
            if let original = item.original {
                RecurringExpenses.stopRepeating(original)
                do { try PairedSave.save(context, after: original) {
                    SubscriptionBook.choose(.none, for: original.fixedID, like: original)
                    RecurringExpenses.answer(stopped: original)
                } } catch {
                    context.rollback()
                    saveProblem = SaveProblem(title: "No se dejó de repetir", retry: { stop(row) })
                }
            } else if let plan = item.plan {
                FixedPlan.save(FixedPlan.decode(storedPlans).filter { $0.id != plan.id })
                SubscriptionBook.choose(.none, for: plan)
            }
        }
    }
}
