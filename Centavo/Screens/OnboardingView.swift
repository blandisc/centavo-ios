import CentavoCore
import SwiftData
import SwiftUI

/// How the welcome ends: on the main screen, straight into the Wallet guide, or into «Cómo
/// funciona» (2026-11-01).
/// Where the welcome goes when it closes. `restore`: «¿Ya usabas Al día? Restaurar un
/// respaldo» on its first page, to Ajustes › Respaldo with nothing saved (2026-11-19).
enum OnboardingExit { case home, guide, tutorial, restore }

/// The first time Al día opens empty (redone 2026-11-01 in «Mi dinero»'s language): a step bar
/// with its name, a question for a title, a drawing that shows instead of telling, and the least
/// to fill in.
///
/// 1. Bienvenida: a Wallet notice lands, the figure goes down and today's cell fills.
/// 2. Tu mes: currency by its symbol, the budget, and the boleto split into the month's days.
/// 3. Gastos fijos: a calendar where each one is stamped on its day.
/// 4. Conecta Wallet: «pagas → Atajos → Al día». Setting it up goes to the guide, as before.
/// 5. The end: «Listo», what each day gets and the three things «Hoy» will show. Every way out
///    passes here, «Omitir» and «Configurar ahora» too (2026-11-18).
///
/// Every step can be skipped and whatever was filled in is kept, saved once.
struct OnboardingView: View {
    let finish: (OnboardingExit) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(BudgetStore.key) private var storedBudget = ""
    /// The same flag «Hoy» reads to decide whether to open the welcome (`ExpenseListView`).
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    @State private var page = Self.firstPage
    /// Which way the last move went, so the pages slide the right way.
    @State private var forward = true
    @State private var currency = CurrencyPreference.current
    /// A currency tile was tapped here. Until then the one shown follows what is saved, so a
    /// currency iCloud brings while the welcome is open is kept, not overwritten with pesos
    /// (2026-11-18: a second phone turned the first one's dollars into pesos).
    @State private var pickedCurrency = false
    @State private var budgetText = ""
    @State private var fixed: [FixedDraft] = []
    @State private var draftName = ""
    @State private var draftAmount = ""
    @State private var draftDay = 1
    @State private var added = 0
    /// Saved once, whichever way it ends: saving twice would log the fixed expenses twice.
    @State private var saved = false
    /// The save at the end didn't go through: said on the last page.
    @State private var saveFailed = false
    /// iCloud brought another iPhone's setup while this welcome was open: nothing typed here
    /// was saved over it (2026-11-19).
    @State private var foundInICloud = false
    /// «Configurar ahora» on Wallet's page: «Listo» first, so everyone sees what «Hoy» will say,
    /// and then the guide (2026-11-18, owner).
    @State private var thenGuide = false
    /// A page is sliding in: a second tap on the same button waits for it (2026-11-18: a quick
    /// double tap on «Empezar» skipped «Tu mes», because the button stays put between pages).
    @State private var moving = false
    /// Whether a page goes on under the bottom bar, by page: the bar then shows its top edge.
    @State private var moreBelow: [Int: Bool] = [:]
    @FocusState private var focused: Field?
    /// VoiceOver lands on the new page's title (2026-11-18): the bottom button kept the focus
    /// and only changed its name, so nobody heard what the new page asked.
    @AccessibilityFocusState private var titleFocused: Bool

    private enum Field { case budget, name, amount }
    /// The four steps and the end.
    private let pages = 5
    private let steps = 4

    /// Debug only: open on a given page (`-centavo-bienvenida-pagina 2`) for screenshots.
    private static var firstPage: Int {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let at = args.firstIndex(of: "-centavo-bienvenida-pagina"), at + 1 < args.count {
            return Int(args[at + 1]) ?? 0
        }
        #endif
        return 0
    }

    var body: some View {
        NavigationStack {
            // One page at a time, moved only by the buttons. A swipeable TabView let a tap in
            // the middle of its animation leave it on one page while the counter said another.
            Group {
                switch page {
                case 0: welcome
                case 1: budgetPage
                case 2: fixedPage
                case 3: walletPage
                default: donePage
                }
            }
            .id(page)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            // The step bar stays put while the pages slide under it, and only fills its next part
            // (audit 2026-11-02: it slid away with each page).
            .safeAreaInset(edge: .top, spacing: Theme.Space.none) {
                let label: String = Self.labels[min(page, Self.labels.count - 1)]
                let current: Int = min(page + 1, steps)
                StepBar(step: current, of: steps, label: label, done: page >= steps)
                    .padding(.horizontal, Theme.Space.screen)
                    .padding(.top, Theme.Space.xl)
                    .background(Theme.background)
            }
            .background(Theme.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Signature("al día", spoken: "Al día")
                }
                // The condition outside the item (2026-11-19): an item left empty may keep its
                // glass capsule in iOS 26.
                if page > 0 && page < pages - 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Anterior", systemImage: "chevron.left") {
                            focused = nil
                            go(to: page - 1)
                        }
                        .accessibilityIdentifier("bienvenida-anterior")
                    }
                }
                if page < 3 {
                    ToolbarItem(placement: .topBarTrailing) {
                        // Not while a page slides in (2026-11-18): «go» would turn it down after
                        // the save had already marked the welcome done, and what was typed
                        // afterwards was never saved.
                        // «Ahora no», not «Omitir» (X1-B, 2026-11-20): it says what it does.
                        Button("Ahora no") {
                            guard !moving else { return }
                            save(); focused = nil; go(to: pages - 1)
                        }
                            .font(.ticket(.footnote))
                            .accessibilityIdentifier("bienvenida-omitir")
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: page)
            .sensoryFeedback(.success, trigger: added)
        }
        .interactiveDismissDisabled()
        .onChange(of: storedCurrency) { _, code in
            if followsStoredCurrency { currency = CurrencyPreference.resolve(code) }
        }
    }

    /// Whether the currency shown still follows the saved one (iCloud's, while the welcome is
    /// open). Not once a tile was tapped, and not once something was typed in it: a budget and a
    /// rent written in pesos would be saved as dollars (independent review, 2026-11-19).
    private var followsStoredCurrency: Bool {
        guard !pickedCurrency else { return false }
        return budgetText.isEmpty && fixed.isEmpty && draftAmount.isEmpty
    }

    /// The one wide button that moves on, and under it the other way. Wallet's page: set it up
    /// or «Ahora no», down here like every page so they never fall under the fold with large
    /// text. The end: «Ver mi día» (or the guide, when that was chosen) and «Cómo funciona».
    private var bottomBar: some View {
        VStack(spacing: Theme.Space.m) {
            Button {
                guard !moving else { return }
                focused = nil
                primaryAction()
            } label: {
                PrimaryButtonLabel(primaryTitle, systemImage: page == 3 || (page == pages - 1 && thenGuide) ? "wallet.pass" : nil)
            }
            .ticketProminent()
            .accessibilityIdentifier(page == 3 ? "bienvenida-configurar" : "bienvenida-siguiente")
            if page == 3 {
                SecondaryButton("Ahora no", identifier: "bienvenida-despues") {
                    guard !moving else { return }
                    save(); go(to: pages - 1)
                }
            } else if page == pages - 1 {
                if thenGuide {
                    SecondaryButton("Ahora no", identifier: "bienvenida-despues") { finish(.home) }
                } else {
                    SecondaryButton("Cómo funciona · 1 min", identifier: "bienvenida-tutorial") { finish(.tutorial) }
                }
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.background)
        // While the page goes on under the bar, its edge shows: on an iPhone SE the fixed
        // expenses' calendar was cut by the bar with nothing saying there was more (2026-11-18).
        .overlay(alignment: .top) {
            if moreBelow[page] == true { Divider().overlay(Theme.hairline) }
        }
    }

    private var setUpTitle: String {
        if ShortcutsVersion.isIOS27 { return String(localized: "Agregar a Atajos") }
        return String(localized: "Configurar ahora")
    }

    private var primaryTitle: String {
        switch page {
        case 0: return String(localized: "Empezar")
        case 3: return setUpTitle
        case pages - 1:
            // Not «Configurar ahora» again (2026-11-19): the same button two pages in a row read
            // as if the first tap had done nothing.
            if thenGuide { return String(localized: "Abrir la guía") }
            return String(localized: "Ver mi día")
        // Never a bare «Continuar» (X1-B, 2026-11-20).
        default: return String(localized: "Ver el siguiente paso")
        }
    }

    private func primaryAction() {
        switch page {
        case 3:
            save(); thenGuide = true; go(to: pages - 1)
        case pages - 1:
            finish(thenGuide ? .guide : .home)
        default:
            // A fixed expense typed in but not «Agregar»-ed goes in the list before moving on
            // (2026-11-18): with the number pad up only «Continuar» shows, and coming back to
            // the fields still full led to adding it twice.
            if page == 2 { commitDraft() }
            go(to: page + 1)
        }
    }

    /// Each page's name on the step bar; the end is «Listo».
    private static let labels: [String] = [
        String(localized: "Bienvenida"), String(localized: "Tu mes"), String(localized: "Gastos fijos"),
        String(localized: "Conecta Wallet"), String(localized: "Listo"),
    ]

    private func go(to target: Int) {
        guard !moving, (0..<pages).contains(target), target != page else { return }
        moving = true
        titleFocused = false
        // The way first, in its own update, so the page leaving already knows which side to go:
        // set together with the page, going back slid both pages the same way and they crossed.
        forward = target > page
        Task { @MainActor in
            guard let slide = Theme.Motion.animation(Theme.Motion.page, reduceMotion: reduceMotion) else {
                // No animation to wait for: just the update that draws the new page.
                page = target
                try? await Task.sleep(for: .seconds(Theme.Motion.Onboarding.pageSettle))
                arrived()
                return
            }
            withAnimation(slide) { page = target } completion: { arrived() }
        }
    }

    /// The new page is in place: the buttons answer again and VoiceOver reads its title.
    private func arrived() {
        moving = false
        titleFocused = true
    }

    // MARK: Pages

    private var welcome: some View {
        page(title: "¿Cuánto puedes gastar hoy?") {
            WelcomeDemo(currency: currency)
                .onboardingRise(2)
            // One line that doesn't lose cash (user research, 2026-10-29).
            // iOS 26's automation fires only for payments made by holding the iPhone up.
            Text(welcomeLine)
                .font(.ticket(.callout))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .onboardingRise(3)
            restoreLink
                .onboardingRise(4)
        }
    }

    /// Whoever already used Al día (a new iPhone without iCloud, a reinstall) goes straight to
    /// restoring their backup (2026-11-19). Nothing is saved: there is nothing typed on this
    /// page, and a budget, a currency or a fixed expense written now is what a restore would
    /// then have to weigh against the backup's. The welcome counts as done only once the restore
    /// works (`finishWelcomeRestore`); cancelled or failed, it comes back on the next launch.
    private var restoreLink: some View {
        Button {
            guard !moving else { return }
            focused = nil
            finish(.restore)
        } label: {
            Text("¿Ya usabas Al día? Restaurar un respaldo")
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.brass)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.tapTarget)
        .accessibilityIdentifier("bienvenida-restaurar")
        .accessibilityHint("Cierra la bienvenida y abre Respaldo en Ajustes")
    }

    /// iOS 26's automation fires only for payments made by holding the iPhone up.
    private var welcomeLine: String {
        if ShortcutsVersion.isIOS27 {
            return String(localized: "Cada compra con Apple Pay se anota sola; lo demás, con «+». Tú solo miras la cifra.")
        }
        return String(localized: "Cada pago que haces acercando el iPhone se anota solo; lo demás, con «+». Tú solo miras la cifra.")
    }

    private var budgetPage: some View {
        page(title: "¿Cuánto quieres gastar al mes?") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                currencyPills
                // Over the field, not under it (owner, 2026-11-11): with the keyboard up they
                // were cut in half behind «Continuar».
                quickAmounts
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    AmountInputField("Presupuesto", text: $budgetText, prompt: suggestions[1].formatted(),
                                     size: .compact, identifier: "bienvenida-presupuesto")
                        .focused($focused, equals: .budget)
                    dailyAnswer
                }
                .padding(Theme.Space.ml)
                .selectableCard(selected: focused == .budget)
            }
            .onboardingRise(2)
            NoteText(Self.budgetNote, color: Theme.faint)
                .spokenMenuPath(Self.budgetNote)
                .onboardingRise(3)
        }
        .sensoryFeedback(.selection, trigger: currency)
    }

    /// The currency by its symbol, as in «Mi dinero»: the three the app adds up in.
    private var currencyPills: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(CurrencyPreference.offered, id: \.self) { code in
                Button { currency = code; pickedCurrency = true } label: {
                    CurrencyTile(code: code, selected: currency == code, fills: true)
                }
                .buttonStyle(.plain)
                .currencyTileAccessibility(code: code, selected: currency == code)
                .accessibilityIdentifier(code == CurrencyPreference.offered.first ? "bienvenida-moneda" : "bienvenida-moneda-\(code)")
            }
        }
    }

    /// Common budgets for the currency, one tap each.
    private var suggestions: [Decimal] {
        currency == "MXN" ? [5_000, 8_000, 12_000, 20_000] : [1_000, 2_000, 3_000, 5_000]
    }

    private var quickAmounts: some View {
        // They wrap to a second line with a large text size instead of running off the edge.
        WrapLayout(spacing: Theme.Space.s) {
            ForEach(suggestions, id: \.self) { value in
                TicketChip("\((value / 1_000).formatted()) mil", selected: budget == value) {
                    withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                        budgetText = NSDecimalNumber(decimal: value).stringValue
                    }
                }
                .accessibilityLabel(value.formatted(currencyStyle(currency).precision(.fractionLength(0))))
            }
        }
        .sensoryFeedback(.selection, trigger: budget)
    }

    private var budget: Decimal? {
        guard let value = AmountParser.parse(budgetText)?.value, value > 0 else { return nil }
        return value
    }

    /// What each day gets, as «Hoy» counts it: (budget − fixed) ÷ the month's days, rounded down.
    /// Not today's carried figure, which mid-month would add up the days already gone.
    private var pace: BudgetPace? { BudgetPace(budget: budget, spent: 0, reserved: fixedTotal, on: AppClock.now) }

    private func whole(_ value: Decimal) -> String {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }

    /// The answer the whole app is about: the month split into its days, as the boleto.
    @ViewBuilder private var dailyAnswer: some View {
        if let pace, let budget, pace.dailyBase > 0 {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                    Text(dailySum(budget: budget, days: pace.daysInMonth))
                        .font(.ticket(.footnote))
                        .foregroundStyle(Theme.muted)
                    Text(whole(pace.dailyBase))
                        .font(.ticket(.heading))
                        .foregroundStyle(Theme.brass)
                        .contentTransition(.numericText(value: NSDecimalNumber(decimal: pace.dailyBase).doubleValue))
                        .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: budgetText)
                        .accessibilityIdentifier("bienvenida-por-dia")
                }
                WelcomeDaysStrip(days: pace.daysInMonth, filled: true)
            }
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                // It can stay empty (2026-11-18): said here, so nobody thinks it's required.
                Text("Escribe un monto o elige uno arriba. Si no quieres presupuesto, toca «Ver el siguiente paso».")
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.faint)
                WelcomeDaysStrip(days: Calendar.current.range(of: .day, in: .month, for: AppClock.now)?.count ?? 30, filled: false)
            }
        }
    }

    /// The sum over the daily figure: «(budget − fijos) ÷ N días =», or without fixed expenses.
    private func dailySum(budget: Decimal, days: Int) -> String {
        let amount = whole(budget)
        if fixedTotal > 0 { return String(localized: "(\(amount) − fijos) ÷ \(days) días =") }
        return String(localized: "\(amount) ÷ \(days) días =")
    }

    private var fixedTotal: Decimal { fixed.reduce(0) { $0 + $1.amount } }

    /// Common fixed expenses not added yet: a tap fills the name and asks for the amount.
    private var fixedSuggestions: [String] {
        let taken = Set(fixed.map { $0.name.lowercased() })
        return Self.commonFixed.filter { !taken.contains($0.lowercased()) }
    }

    /// Shown in the person's language: a tap only fills the name, which they can change.
    private static let commonFixed: [String] = [
        String(localized: "Renta"), String(localized: "Luz"), "Internet", String(localized: "Celular"),
        "Netflix", "Spotify", String(localized: "Gimnasio"), String(localized: "Agua"),
    ]

    private var fixedPage: some View {
        page(title: "¿Qué pagas cada mes?") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                // Without a budget there is nothing to set them apart from (2026-11-18).
                Text(fixedIntro)
                    .font(.ticket(.callout))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                // Out of the way while typing: they pushed «Agregar» under the keyboard.
                if focused != .name && focused != .amount {
                    WrapLayout {
                        ForEach(fixedSuggestions, id: \.self) { name in
                            TicketChip(name, selected: draftName == name) {
                                withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                                    draftName = name
                                }
                                focused = .amount
                            }
                        }
                    }
                    .transition(.opacity)
                }
                VStack(spacing: Theme.Space.s) {
                    TextField("Qué es", text: $draftName,
                              prompt: Text("Renta, Netflix…").foregroundStyle(Theme.faint))
                        .ticketField()
                        .textInputAutocapitalization(.words)
                        // Names like «Netflix» or «Totalplay» are not in the dictionary (2026-11-18).
                        .autocorrectionDisabled()
                        .focused($focused, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focused = .amount }
                        .accessibilityIdentifier("bienvenida-fijo-nombre")
                    Divider().overlay(Theme.hairline)
                    // Stacked with accessibility text (2026-11-18): «el día 15» beside it left
                    // the amount a digit or two wide.
                    AdaptiveStack {
                        TextField("Cuánto", text: $draftAmount,
                                  prompt: Text("Monto").foregroundStyle(Theme.faint))
                            .ticketField()
                            .keyboardType(.decimalPad)
                            .focused($focused, equals: .amount)
                            .groupsThousands($draftAmount)
                            .accessibilityIdentifier("bienvenida-fijo-monto")
                        Text(onDayText(draftDay)).foregroundStyle(Theme.muted)
                    }
                }
                .font(.ticket(.field))
                .padding(Theme.Space.ml)
                .selectableCard(selected: focused == .name || focused == .amount)
                // The day before «Agregar» (Fable review, 2026-11-18): under it, on a small
                // phone the calendar fell below the fold and everything was saved on the 1st.
                Text("¿Qué día te lo cobran? Tócalo en el calendario.")
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                WelcomeFixedCalendar(stamped: Set(fixed.map(\.day)), chosen: $draftDay)
                Button(action: addFixed) {
                    LinkActionLabel("Agregar", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .disabled(!draftIsReady)
                .accessibilityIdentifier("bienvenida-fijo-agregar")
            }
            .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: focused)
            .onboardingRise(2)
            if !fixed.isEmpty {
                VStack(spacing: Theme.Space.none) {
                    ForEach(Array(fixed.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { pointDivider }
                        fixedRow(item)
                            .transition(.opacity)
                    }
                    if budget != nil {
                        pointDivider
                        fixedEffect
                    }
                }
                .padding(.horizontal, Theme.Space.ml)
                .padding(.vertical, Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ticketPanel()
            }
        }
    }

    private var fixedIntro: String {
        if budget != nil { return String(localized: "Se anotan solos cada mes y se apartan de lo que puedes gastar.") }
        return String(localized: "Se anotan solos cada mes.")
    }

    /// What the fixed expenses leave each day, or by how much they pass the budget: never a bare $0.
    @ViewBuilder private var fixedEffect: some View {
        if let pace, let budget {
            HStack(alignment: .firstTextBaseline) {
                if pace.dailyBase > 0 {
                    Text("Cada día tienes").font(.ticket(.footnote)).foregroundStyle(Theme.muted)
                    Spacer(minLength: Theme.Space.s)
                    Text(whole(pace.dailyBase))
                        .font(.ticket(.bodyStrong))
                        .foregroundStyle(Theme.brass)
                        .contentTransition(.numericText())
                } else {
                    Text("Tus fijos pasan el presupuesto por \(whole(fixedTotal - budget)).")
                        .font(.ticket(.footnote)).foregroundStyle(Theme.danger)
                }
            }
            .padding(.vertical, Theme.Space.xxs)
            .accessibilityElement(children: .combine)
        }
    }

    private var walletPage: some View {
        page(title: "¿Y si cada pago se anota solo?") {
            WalletChain()
                .onboardingRise(2)
            Text(walletLine)
                .font(.ticket(.callout))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .onboardingRise(3)
            // The two buttons are in the bottom bar, like every page's.
            HintText(Self.walletLater)
                .spokenMenuPath(Self.walletLater)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onboardingRise(4)
        }
    }

    private var walletLine: String {
        if ShortcutsVersion.isIOS27 {
            return String(localized: "Atajos, la app de Apple que ya viene en tu iPhone, le avisa a Al día. El atajo ya viene armado: lo agregas una vez y lo enciendes.")
        }
        // iOS 26's «Wallet» trigger fires only when paying contactless: said here too (2026-11-19).
        return String(localized: "Cuando pagas acercando el iPhone, Atajos, la app de Apple que ya viene en tu iPhone, le avisa a Al día. La guía te lleva toque por toque, en unos 5 minutos.")
    }

    /// The end: «Listo», and what each day gets — never «Hoy puedes gastar», which mid-month
    /// would add up the days already gone. Wallet isn't called connected: the shortcut arrives
    /// off, and only a payment proves it.
    private var donePage: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                Text("Listo")
                    .font(.ticket(.pageTitle))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .padding(.top, Theme.Space.l)
                // iCloud's setup stayed and nothing typed here was saved (2026-11-19): said in
                // place of the figure, which was this page's and not the one «Hoy» will show.
                if foundInICloud {
                    Text("Tu configuración llegó de iCloud: se quedan el presupuesto y los gastos fijos de tu otro iPhone.")
                        .font(.ticket(.callout))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                } else {
                    doneFigure
                }
                // What «Hoy» will show, said once before seeing it (2026-11-18, owner: in place
                // of the check mark).
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(doneLines, id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Image(systemName: "circle.fill")
                                .imageScale(.small)
                                .font(.ticket(.caption))
                                .foregroundStyle(Theme.brass)
                                .accessibilityHidden(true)
                            Text(line)
                                .font(.ticket(.callout))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Space.m)
                .ticketPanel()
                if saveFailed {
                    HintText(Self.fixedNotSaved)
                        .spokenMenuPath(Self.fixedNotSaved)
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.xxl)
        }
        // Like every page (2026-11-18): with large text the panel and the save notice went on
        // under the bar with nothing saying so.
        .tellsMoreBelow(on: page, flagging: $moreBelow)
        .onAppear { save() }
    }

    /// The figure and what carries over only when «Hoy» will show a figure (2026-11-18): with no
    /// budget, or fixed expenses past it, «Hoy» has no brass figure and they said otherwise.
    /// With iCloud's setup, only what holds whatever it is: the figure was this page's
    /// (2026-11-19). On the way to the guide, first that Wallet is still to connect: «Listo» read
    /// as if «Configurar ahora» had already done it (2026-11-19).
    private var doneLines: [String] {
        let figure = pace.map { $0.dailyBase > 0 } ?? false
        let month: [String] = foundInICloud ? [] : (figure ? Self.figureLines : Self.noFigureLines)
        let next: [String] = thenGuide ? [Self.guideLine] : []
        return next + month + Self.alwaysLines
    }

    static let guideLine = String(localized: "Falta conectar Wallet: la guía te lleva toque por toque.")

    // Without design names or a «Hoy» nobody sees (2026-11-18): with «Mi dinero» off there is
    // no tab called «Hoy», and «latón» is the name of a color token.
    static let figureLines: [String] = [
        String(localized: "La cifra grande es lo que puedes gastar hoy."),
        String(localized: "Lo que te sobre pasa a mañana."),
    ]
    static let noFigureLines: [String] = [String(localized: "Cada gasto que anotes aparece en tu lista, con el total del mes.")]
    /// The gesture said as it is done, without «pago» or a press nobody names (2026-11-19).
    static let alwaysLines: [String] = [
        String(localized: "Si un gasto no debe contar, mantén el dedo sobre él y toca «No cuenta»."),
    ]

    @ViewBuilder private var doneFigure: some View {
        if let pace, let budget {
            if pace.dailyBase > 0 {
                VStack(spacing: Theme.Space.s) {
                    Text("Cada día tienes").ticketCaption(strong: true)
                    // No ring to wait for here (2026-11-18): it counts as the page arrives, not
                    // after showing «$0» for most of a second.
                    MoneyCountUp(value: wholeDecimal(pace.dailyBase), currency: currency, waitsForRing: false)
                        .accessibilityIdentifier("bienvenida-cada-dia")
                    Text(doneSum(budget: budget))
                        .font(.ticket(.detail))
                        .foregroundStyle(Theme.muted)
                }
            } else {
                let over = overBudgetText(budget: budget)
                Text(over)
                    .spokenMenuPath(over)
                    .font(.ticket(.callout))
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
            }
        } else {
            Text(Self.noBudgetText)
                .spokenMenuPath(Self.noBudgetText)
                .font(.ticket(.callout))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
    }

    // The texts that name a way through «···», kept as strings so VoiceOver can be told the
    // same one with the button's spoken name (`MenuPath`, 2026-11-19).
    private static var budgetNote: String {
        String(localized: "Sin lo que vas a ahorrar. Lo que no gastes un día pasa al siguiente; lo cambias cuando quieras en «··· › Presupuesto».")
    }
    private static var walletLater: String {
        String(localized: "¿No pagas con el iPhone? Toca «Ahora no» y anota cada gasto con «+». Puedes conectar Wallet cuando quieras en «··· › Conectar Wallet».")
    }
    private static var fixedNotSaved: String {
        String(localized: "Al día no pudo guardar tus gastos fijos todavía. Revísalos en «··· › Gastos fijos».")
    }
    private static var noBudgetText: String {
        String(localized: "Fija tu presupuesto cuando quieras en «··· › Presupuesto» y Al día te dirá cuánto puedes gastar cada día.")
    }
    private func overBudgetText(budget: Decimal) -> String {
        let over = whole(fixedTotal - budget)
        return String(localized: "Tus fijos pasan el presupuesto por \(over). Ajústalo en «··· › Presupuesto».")
    }

    /// «Presupuesto $8,000 · fijos $2,000», or the budget alone.
    private func doneSum(budget: Decimal) -> String {
        let total = whole(budget)
        if fixedTotal > 0 {
            let reserved = whole(fixedTotal)
            return String(localized: "Presupuesto \(total) · fijos \(reserved)")
        }
        return String(localized: "Presupuesto \(total)")
    }

    private func wholeDecimal(_ value: Decimal) -> Decimal {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output
    }

    // MARK: Pieces

    /// Every step's shell under the step bar: the question as the title, then the content, each
    /// block rising in after the one above it.
    private func page<Content: View>(title: LocalizedStringResource, @ViewBuilder content: () -> Content) -> some View {
        let shown = page
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                Text(title)
                    .font(.ticket(.pageTitle))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .onboardingRise(1)
                content()
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .tellsMoreBelow(on: shown, flagging: $moreBelow)
    }

    private var pointDivider: some View {
        Divider()
            .overlay(Theme.hairline)
            .padding(.vertical, Theme.Space.xxs)
    }

    private func fixedRow(_ item: FixedDraft) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                // Written as in the month's list.
                Text(item.name)
                    .rowName()
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                // Two pieces that stack with accessibility text, so the amount is never cut in
                // half by the line break (2026-11-18).
                AdaptiveStack(spacing: Theme.Space.xs) {
                    Text(item.amount.formatted(currencyStyle(currency).precision(.fractionLength(2))))
                    Text(dayText(item.day))
                }
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: Theme.Space.s)
            Button("Quitar \(item.name)", systemImage: "xmark.circle.fill") {
                withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                    fixed.removeAll { $0.id == item.id }
                }
                let name = item.name
                say(String(localized: "Gasto fijo quitado: \(name)."))
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Theme.faint)
            .buttonStyle(.tapTarget)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.xxs)
    }

    /// «día 15», after the amount with «·», or on its own line with accessibility text.
    private func dayText(_ day: Int) -> String {
        let last = day >= RepeatRule.lastDayOfMonth
        if typeSize.isAccessibilitySize {
            if last { return String(localized: "el último día del mes") }
            return String(localized: "día \(day)")
        }
        if last { return String(localized: "· el último día del mes") }
        return String(localized: "· día \(day)")
    }

    /// «el día 15» beside the amount; the 31st is «el último día», as it repeats (2026-11-19).
    private func onDayText(_ day: Int) -> String {
        if day >= RepeatRule.lastDayOfMonth { return String(localized: "el último día") }
        return String(localized: "el día \(day)")
    }

    // MARK: Saving

    private var draftValue: Decimal? {
        guard let value = AmountParser.parse(draftAmount)?.value, value > 0 else { return nil }
        return value
    }

    /// A name and an amount: enough to add it.
    private var draftIsReady: Bool {
        draftValue != nil && !draftName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The fixed expense typed in, if it can be added.
    private func commitDraft() {
        if draftIsReady { addFixed() }
    }

    private func addFixed() {
        guard let value = draftValue else { return }
        let item = FixedDraft(name: draftName.trimmingCharacters(in: .whitespaces), amount: value, day: draftDay)
        withAnimation(Theme.Motion.animation(Theme.Motion.settle, reduceMotion: reduceMotion)) {
            fixed.append(item)
        }
        added += 1
        draftName = ""; draftAmount = ""; draftDay = 1
        focused = nil
        // The new row lands under the calendar, out of VoiceOver's way: said (2026-11-18).
        let amount = item.amount.formatted(currencyStyle(currency).precision(.fractionLength(2)))
        let name = item.name
        let day = item.day
        if day >= RepeatRule.lastDayOfMonth {
            say(String(localized: "Gasto fijo agregado: \(name), \(amount), el último día del mes."))
        } else {
            say(String(localized: "Gasto fijo agregado: \(name), \(amount), el día \(day)."))
        }
    }

    /// Spoken with VoiceOver on only.
    private func say(_ text: String) {
        if voiceOver { AccessibilityNotification.Announcement(text).post() }
    }

    /// Whatever was filled in is kept, even when the rest is skipped.
    private func save() {
        guard !saved else { return }
        saved = true
        // A fixed expense typed in but never «Agregar»-ed still counts.
        commitDraft()
        // Someone's second phone, whose setup came from iCloud while the welcome was open: what
        // is there stays (2026-11-19). The currency, budget and fixed expenses typed here would
        // go up and replace the first phone's, and its fixed expenses may not have come down
        // yet: a rent typed again would be charged twice. Only iCloud's setup says so: this
        // month's rows alone can be this phone's own first Wallet payment.
        if Store.syncsBudget && BudgetSync.hasSetupElsewhere {
            foundInICloud = true
            finishSave()
            return
        }
        if let code = Self.currencyToSave(currency, picked: pickedCurrency, stored: storedCurrency) {
            storedCurrency = code
        }
        if let budget {
            // With its day, so «Hoy» counts from today and says the «Cada día tienes» shown here,
            // not every day of the month so far (`BudgetHistory`). Not when this is someone's
            // second phone (iCloud already has their setup, or this month's expenses are here):
            // the list would go up saying the budget began today, and the first phone would
            // lose what it had carried (independent review, 2026-11-11).
            let known = (Store.syncsBudget && BudgetSync.hasSetupElsewhere)
                || ((try? context.fetchCount(HomeModel.monthRows(of: AppClock.now))) ?? 0) > 0
            if !known { BudgetStore.noteChange(from: storedBudget, to: BudgetStore.stored(budget)) }
            storedBudget = BudgetStore.stored(budget)
        }
        // Like «Nuevo gasto fijo»: one whose day already came this month starts now, with its
        // date; one whose day is still to come waits for it (a plan), and is never logged as a
        // charge of the month before.
        var plans: [FixedPlan] = []
        // What was already running before this save, read once: compared inside the loop, two
        // twins typed in this same welcome (two «Colegiatura» of 3000 on the 5th) found each
        // other and the second was dropped (independent review, 2026-11-18).
        let running = runningFixed()
        for item in fixed {
            let first = Self.firstCharge(day: item.day)
            let plan = FixedPlan(merchant: item.name, amount: "\(item.amount)", currency: currency,
                                 category: MerchantCatalog.category(for: item.name), rule: nil, firstDate: first,
                                 day: item.day)
            if first <= AppClock.now {
                // Started by an earlier run of the welcome: not a second rent.
                guard !Self.isRunning(plan, in: running) else { continue }
                let expense = RecurringExpenses.original(from: plan)
                expense.repeatDay = item.day
                context.insert(expense)
            } else {
                plans.append(plan)
            }
        }
        // A welcome started over (the app closed before «Ver mi día») never stores the same
        // plan twice (2026-11-18): it would be charged twice a month.
        let current = FixedPlan.saved
        let fresh = Self.notSaved(plans, in: current)
        if !fresh.isEmpty { FixedPlan.save(current + fresh) }
        finishSave()
    }

    /// Writes what the welcome left in the context, and only then marks it done.
    private func finishSave() {
        do {
            try context.save()
            // Saved: closing the app now doesn't bring the welcome back from the start
            // (2026-11-18). Only once it is on disk, or what didn't save would be lost with it.
            onboarded = true
            // And iCloud knows, so a second phone doesn't start the welcome over (and type the
            // same rent again) when the app closed here before «Ver mi día».
            if Store.syncsBudget { BudgetSync.markOnboarded() }
        } catch {
            // Left in the context: the next autosave tries again, and the welcome can't hold
            // the person back for it. Nothing is rolled back, so nothing typed is lost.
            saveFailed = true
        }
    }

    /// The fixed expenses already running, as (name, amount, day). A fetch that fails answers
    /// «none»: starting one twice can be undone, not starting it can't be seen.
    private func runningFixed() -> [(merchant: String, amount: Decimal, day: Int?)] {
        let running = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true }))
        return (running ?? []).map { ($0.merchant, $0.amount, $0.repeatDay) }
    }

    /// The currency the save writes, or `nil` to keep the saved one: only one chosen here, or
    /// pesos when nothing valid is saved yet. One that iCloud brought while the welcome was open
    /// stays (2026-11-18); writing pesos over it went up to iCloud and changed the other phone.
    static func currencyToSave(_ shown: String, picked: Bool, stored: String) -> String? {
        if picked || !CurrencyPreference.offered.contains(stored) { return shown }
        return nil
    }

    /// Started by an earlier run of the welcome: same name, amount and day.
    static func isRunning(_ plan: FixedPlan, in running: [(merchant: String, amount: Decimal, day: Int?)]) -> Bool {
        running.contains { $0.merchant == plan.merchant && $0.amount == plan.value && $0.day == plan.day }
    }

    /// The plans not stored yet: same name, amount and day is the same fixed expense.
    static func notSaved(_ plans: [FixedPlan], in saved: [FixedPlan]) -> [FixedPlan] {
        plans.filter { plan in
            !saved.contains { $0.merchant == plan.merchant && $0.value == plan.value && $0.day == plan.day }
        }
    }

    /// This month's day (the last one in a shorter month), at 9:00.
    static func firstCharge(day: Int, now: Date = AppClock.now, calendar: Calendar = .current) -> Date {
        let length = calendar.range(of: .day, in: .month, for: now)?.count ?? 28
        var parts = calendar.dateComponents([.year, .month], from: now)
        parts.day = min(max(day, 1), length)
        parts.hour = 9
        return calendar.date(from: parts) ?? now
    }
}

/// A fixed expense typed on the welcome, saved as a repeating expense when it closes.
private struct FixedDraft: Identifiable {
    let id = UUID()
    let name: String
    let amount: Decimal
    let day: Int
}

private extension View {
    /// A page longer than the screen says so: the scroll bar flashes as it opens, and the
    /// bottom bar shows its top edge while some of it is still under it (`flagging[shown]`).
    func tellsMoreBelow(on shown: Int, flagging moreBelow: Binding<[Int: Bool]>) -> some View {
        scrollIndicatorsFlash(onAppear: true)
            .onScrollGeometryChange(for: Bool.self, of: goesOnBelow) { _, more in
                if moreBelow.wrappedValue[shown] != more { moreBelow.wrappedValue[shown] = more }
            }
    }
}

/// Whether some of the page is still under the bottom bar.
private func goesOnBelow(_ geometry: ScrollGeometry) -> Bool {
    let seen = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
    return seen.rounded() < geometry.contentSize.height.rounded()
}

#Preview { OnboardingView { _ in }.ticketPreview() }
