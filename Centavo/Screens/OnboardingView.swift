import CentavoCore
import SwiftData
import SwiftUI

/// Where the welcome goes when it closes. `landed`: it already turned into «Hoy», which is under
/// it. `restore`: «¿Ya usabas Al día? Restaurar un respaldo» on its first page, to Ajustes ›
/// Respaldo with nothing saved (2026-11-19).
enum OnboardingExit { case home, landed, tutorial, restore }

/// The first time Al día opens empty. One boleto goes along the whole way (O1 to O8, 2026-12-23):
/// the caption, the figure and the month's days stay in their place, as «Hoy» has them, and only
/// what they say changes.
///
/// 1. Bienvenida: an example's payments drop into today, the figure goes down and they join the list.
/// 2. Tu mes: the figure is the budget being typed, and the boleto is shared out as it is.
/// 3. Gastos fijos: one at a time, in a sheet; each one is marked on its day.
/// 4. Conecta Wallet: a payment from beginning to end. «Conectar Wallet» opens the guide right there.
/// 5. The end: the figure and the boleto go up to their place and the welcome is «Hoy».
///
/// Every step can be skipped and whatever was filled in is kept, saved once.
struct OnboardingView: View {
    /// It looks like «Hoy» now and is about to fade: «Hoy» gets drawn under it.
    var becameHome: () -> Void = {}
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
    @State private var currency = CurrencyPreference.current
    /// A currency was picked here. Until then the one shown follows what is saved, so a
    /// currency iCloud brings while the welcome is open is kept, not overwritten with pesos
    /// (2026-11-18: a second phone turned the first one's dollars into pesos).
    @State private var pickedCurrency = false
    @State private var budgetText = Self.sampleBudget
    @State private var fixed: [FixedDraft] = Self.sampleFixed
    /// The ones whose chip already landed on its day: what the line and the chips under the boleto
    /// go by, so both change at once with the figure (2026-12-24).
    @State private var landedFixed: [FixedDraft] = Self.sampleFixed
    /// The fixed expense being added, in its sheet.
    @State private var adding: FixedStart?
    @State private var added = 0
    /// Saved once, whichever way it ends: saving twice would log the fixed expenses twice.
    @State private var saved = false
    /// The save at the end didn't go through: said on the last page.
    @State private var saveFailed = false
    /// iCloud brought another iPhone's setup while this welcome was open: nothing typed here
    /// was saved over it (2026-11-19).
    @State private var foundInICloud = false
    /// The budget saved here begins today, so the last page's figure is the one «Hoy» shows. Not
    /// on a phone that already has payments this month.
    @State private var countsToday = false
    /// This month's payments right after saving: more of them once the guide closes means its test
    /// payment came in, and the last page no longer promises the figure «Hoy» will show.
    @State private var rowsSaved = 0
    @State private var showingGuide = false
    /// A page is coming in: a second tap on the same button waits for it (2026-11-18: a quick
    /// double tap on «Empezar» skipped «Tu mes», because the button stays put between pages).
    @State private var moving = false
    @State private var scroll = ScrollPosition(edge: .top)
    /// Where the title and the boleto end in the page, and how much of the page is in sight.
    @State private var headingEnd: CGFloat = 0
    @State private var stageEnd: CGFloat = 0
    @State private var inSight: CGFloat = 0
    /// The closed iPhone Duo: a little less air on every step, so nothing to tap ends under the
    /// button. Read without the keyboard, or the page would jump as it comes and goes.
    @State private var isShort = false
    /// Where the open iPhone Duo folds: the drawing on one side, the words and the button on the
    /// other (D3, 2026-12-23). `nil`, one column.
    @State private var fold: CGFloat?
    /// Where the page's example is.
    @State private var scene = Example()
    @State private var landings = 0
    /// Counts the times the budget was shared out with a tap: light goes over the days (O12).
    @State private var glints = 0
    /// The budget rolling to the amount picked with a tap; `nil`, the field shows it.
    @State private var rolling: Decimal?
    @State private var rollTask: Task<Void, Never>?
    /// The fixed expense going from its sheet to its day (O11), and the day it lands on.
    @State private var flying: FixedDraft?
    @State private var fixedFlies = false
    /// The day's head has printed (O13).
    @State private var printed = false
    /// The boleto waits this long to change: a fixed expense's sheet is still going.
    @State private var ticketWait: Double = 0
    /// Turning into «Hoy»: its pieces go to their place, and then the welcome gives way.
    @State private var becoming = false
    @State private var gone = false
    @FocusState private var budgetFocused: Bool
    /// VoiceOver lands on the new page's title (2026-11-18): the bottom button kept the focus
    /// and only changed its name, so nobody heard what the new page asked.
    @AccessibilityFocusState private var titleFocused: Bool

    /// What the example has played so far.
    private struct Example {
        var opened = false
        var landed = 0
        var notice: SamplePayment?
        var flies = false
    }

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

    /// Debug only: a budget and two fixed expenses already typed (`-centavo-bienvenida-ejemplo`),
    /// so a page opened by itself shows what it shows on the way.
    private static var showsSample: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-centavo-bienvenida-ejemplo")
        #else
        false
        #endif
    }
    private static var sampleBudget: String { showsSample ? AmountTyping.grouped("12000") : "" }
    private static var sampleFixed: [FixedDraft] {
        guard showsSample else { return [] }
        return [FixedDraft(name: "Renta", amount: 6_500, day: 1), FixedDraft(name: "Streaming", amount: 219, day: 12)]
    }

    private var still: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) }

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .sensoryFeedback(.selection, trigger: page)
                .sensoryFeedback(.success, trigger: added)
                .sensoryFeedback(.impact(weight: .light), trigger: landings)
        }
        .opacity(gone ? Theme.Opacity.hidden : Theme.Opacity.visible)
        // «Hoy» is under it when the welcome gives way.
        .presentationBackground(.clear)
        .interactiveDismissDisabled()
        .onChange(of: storedCurrency) { _, code in
            if followsStoredCurrency { currency = CurrencyPreference.resolve(code) }
        }
        .sheet(item: $adding) { start in
            FixedDraftSheet(start: start, currency: currency, stamped: Set(fixed.map(\.day)), add: addFixed)
        }
        // The guide right here (O6): it closes on the welcome's end, connected or not.
        .sheet(isPresented: $showingGuide, onDismiss: guideClosed) { SetupGuideView() }
    }

    private var content: some View {
        // A stack, so folding the phone doesn't play the page over (`task`).
        VStack(spacing: Theme.Space.none) {
            if let fold { columns(fold) } else { onePage }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The step bar stays put and only fills its next part (audit 2026-11-02).
        .safeAreaInset(edge: .top, spacing: Theme.Space.none) {
            if !becoming { stepBar }
        }
        .readsFold($fold)
        .background(Theme.background.ignoresSafeArea())
        .task(id: page) { await play() }
    }

    private var onePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.none) {
                heading
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxY } action: { headingEnd = $0 }
                if showsStage {
                    stage
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxY } action: { stageEnd = $0 }
                }
                below
            }
            .walletNotice(still ? nil : scene.notice, currency: currency, flies: scene.flies)
            .fixedFlight(flying.map { "\($0.name) \(whole($0.amount))" }, flies: fixedFlies)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, becoming ? Theme.Space.s : isShort ? Theme.Space.l : Theme.Space.xl)
            .padding(.bottom, Theme.Space.xl)
            .coordinateSpace(.named(Self.space))
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: CGFloat.self, of: roomInSight) { _, room in
            inSight = room
            if !budgetFocused, room > 0 { isShort = room < Theme.Size.shortWelcome }
        }
        .onChange(of: figureLeads) { _, leads in leadWithFigure(leads) }
        // Going up hides the system bar, and what it gave back stayed empty over the figure while
        // the button cut the amounts in half (2026-12-23): up again by that much.
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, _ in
            if figureLeads { leadWithFigure(true) }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicatorsFlash(onAppear: true)
        // «Ahora no» was gone from «Tu mes» on (2026-12-23). The bar gives way only before, where
        // the page goes up to the figure over the keyboard and needs its room.
        .keepsNavigationBar(page > 1)
        .safeAreaInset(edge: .bottom) {
            bottomBar.opacity(becoming ? Theme.Opacity.hidden : Theme.Opacity.visible)
        }
    }

    /// The open iPhone Duo: on the left what «Hoy» has on its left, in its place, and on the
    /// right what the page says and asks.
    private func columns(_ fold: CGFloat) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.none) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.none) {
                    // Wallet's notice comes in here, over the figure.
                    if becoming { homeHead.padding(.bottom, Theme.Space.xxl) } else { Color.clear.frame(height: Theme.Size.noticeRoom) }
                    if showsStage { stage }
                    if page == 0 { exampleRows.padding(.top, Theme.Space.l).opacity(asideOpacity) }
                    if page == 3 { payArt.padding(.top, Theme.Space.l).opacity(asideOpacity) }
                }
                .walletNotice(still ? nil : scene.notice, currency: currency, flies: scene.flies)
                .fixedFlight(flying.map { "\($0.name) \(whole($0.amount))" }, flies: fixedFlies)
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, becoming ? Theme.Space.s : Theme.Space.m)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: fold)
            VStack(spacing: Theme.Space.none) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.none) {
                        heading
                        below
                    }
                    .padding(.horizontal, Theme.Space.screen)
                    .padding(.top, Theme.Space.xxxl)
                    .padding(.bottom, Theme.Space.xl)
                }
                .scrollPosition($scroll)
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
                bottomBar
            }
            .opacity(asideOpacity)
        }
    }

    private var showsStage: Bool { !(page == pages - 1 && foundInICloud) }
    /// What «Hoy» doesn't have goes as the welcome turns into it.
    private var asideOpacity: Double { becoming ? Theme.Opacity.hidden : Theme.Opacity.visible }

    private nonisolated static let space = "bienvenida"

    /// On a short iPhone the keypad covered the amounts to tap: the page goes up to the figure.
    private var figureLeads: Bool {
        fold == nil && page == 1 && budgetFocused && inSight > 0
            && stageEnd + Theme.Space.l + Theme.Size.tapTarget + Theme.Space.s > inSight
    }

    private func leadWithFigure(_ leads: Bool) {
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            scroll.scrollTo(y: leads ? headingEnd - airOverFigure : Theme.Space.none)
        }
    }

    /// Between the steps and the figure, what the amounts to tap leave: 16 on an iPhone SE, 4 on the
    /// closed iPhone Duo.
    private var airOverFigure: CGFloat {
        let left = inSight - (stageEnd - headingEnd) - Theme.Space.s - Theme.Size.tapTarget - Theme.Space.xxs
        return min(max(left, Theme.Space.xxs), Theme.Space.l)
    }

    /// What the page has left for the drawing of a payment and its line; `nil`, as tall as it is.
    private var artRoom: CGFloat? {
        guard fold == nil, !typeSize.isAccessibilitySize, inSight > 0, stageEnd > 0 else { return nil }
        return max(inSight - stageEnd - Theme.Space.l - Theme.Space.xl, Theme.Size.tapTarget)
    }

    private var stepBar: some View {
        let label: String = Self.labels[min(page, Self.labels.count - 1)]
        return StepBar(step: min(page + 1, steps), of: steps, label: label, done: page >= steps)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.l)
            .background(Theme.background)
            .transition(.opacity)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Signature("al día", spoken: "Al día").clearOfFold(fold)
        }
        // The condition outside the item (2026-11-19): an item left empty may keep its
        // glass capsule in iOS 26.
        if page > 0 && page < pages - 1 {
            ToolbarItem(placement: .topBarLeading) {
                Button("Anterior", systemImage: "chevron.left") {
                    budgetFocused = false
                    go(to: page - 1)
                }
                .accessibilityIdentifier("bienvenida-anterior")
            }
        }
        if page < 3 {
            ToolbarItem(placement: .topBarTrailing) {
                // Not while a page comes in (2026-11-18): «go» would turn it down after
                // the save had already marked the welcome done, and what was typed
                // afterwards was never saved.
                // «Ahora no», not «Omitir» (X1-B, 2026-11-20): it says what it does.
                Button("Ahora no") {
                    guard !moving, adding == nil else { return }
                    save(); budgetFocused = false; go(to: pages - 1)
                }
                .font(.ticket(.footnote))
                .accessibilityIdentifier("bienvenida-omitir")
            }
        }
    }

    /// Whether the currency shown still follows the saved one (iCloud's, while the welcome is
    /// open). Not once one was picked, and not once something was typed in it: a budget and a
    /// rent written in pesos would be saved as dollars (independent review, 2026-11-19).
    private var followsStoredCurrency: Bool {
        guard !pickedCurrency else { return false }
        return budgetText.isEmpty && fixed.isEmpty && adding == nil
    }

    // MARK: The bottom bar

    /// The one wide button that moves on, and under it the other way. The first page: restoring a
    /// backup. Wallet's page: «Ahora no», down here like every page so it never falls under the
    /// fold with large text. The end: «Cómo funciona».
    private var bottomBar: some View {
        VStack(spacing: Theme.Space.xxs) {
            Button {
                guard !moving, adding == nil else { return }
                budgetFocused = false
                primaryAction()
            } label: {
                PrimaryButtonLabel(primaryTitle, systemImage: page == 3 ? "wallet.pass" : nil)
            }
            .ticketProminent()
            .accessibilityIdentifier(page == 3 ? "bienvenida-configurar" : "bienvenida-siguiente")
            // One goes before the other comes: «Ahora no» was read over «Cómo funciona» (2026-12-24).
            secondary
                .id(page)
                .transition(still ? .identity : .storyChange)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
        // What goes on under the bar fades into it, as over «Guardar»: a straight cut had nothing
        // saying there was more (2026-11-18, 2026-12-23).
        // Not over the keyboard: the line right above it is all there is to read.
        .background { BottomBarBacking(fades: !budgetFocused) }
    }

    @ViewBuilder private var secondary: some View {
        switch page {
        case 0:
            // Whoever already used Al día (a new iPhone without iCloud, a reinstall) goes straight
            // to restoring their backup (2026-11-19). Nothing is saved: a budget, a currency or a
            // fixed expense written now is what a restore would then have to weigh against the
            // backup's. The welcome counts as done only once the restore works
            // (`finishWelcomeRestore`); cancelled or failed, it comes back on the next launch.
            SecondaryButton("¿Ya usabas Al día? Restaurar un respaldo", identifier: "bienvenida-restaurar") {
                guard !moving else { return }
                finish(.restore)
            }
            .accessibilityHint("Cierra la bienvenida y abre Respaldo en Ajustes")
        case 3:
            SecondaryButton("Ahora no", identifier: "bienvenida-despues") {
                guard !moving else { return }
                save(); go(to: pages - 1)
            }
        case pages - 1:
            SecondaryButton("Cómo funciona", identifier: "bienvenida-tutorial") { finish(.tutorial) }
        default:
            // Its room, so the wide button stays under the thumb from page to page (2026-12-23).
            // Not over the keyboard, where there is none to spare.
            if !budgetFocused, !typeSize.isAccessibilitySize { SecondaryButton("Ahora no", identifier: "bienvenida-hueco") {}.hidden() }
        }
    }

    private var primaryTitle: String {
        switch page {
        case 0: return String(localized: "Empezar")
        case 3: return String(localized: "Conectar Wallet")
        case pages - 1: return String(localized: "Ver mi día")
        // Never a bare «Continuar» (X1-B, 2026-11-20).
        default: return String(localized: "Ver el siguiente paso")
        }
    }

    private func primaryAction() {
        switch page {
        case 3:
            // Saved before the guide: the first payment can arrive while it is open.
            save(); showingGuide = true
        case pages - 1: becomeHome()
        default: go(to: page + 1)
        }
    }

    private var monthRows: Int { (try? context.fetchCount(HomeModel.monthRows(of: AppClock.now))) ?? 0 }

    private func guideClosed() {
        if monthRows > rowsSaved { countsToday = false }
        go(to: pages - 1)
    }

    // MARK: Moving

    /// Each page's name on the step bar; the end is «Listo».
    private static let labels: [String] = [
        String(localized: "Bienvenida"), String(localized: "Tu mes"), String(localized: "Gastos fijos"),
        String(localized: "Conecta Wallet"), String(localized: "Listo"),
    ]

    private func go(to target: Int) {
        guard !moving, (0..<pages).contains(target), target != page else { return }
        moving = true
        titleFocused = false
        ticketWait = 0
        // A chip still flying would cross the next page.
        flying = nil
        fixedFlies = false
        // Before the last page is drawn: it says what was saved.
        if target == pages - 1 { save() }
        scroll.scrollTo(edge: .top)
        guard let slide = Theme.Motion.animation(Theme.Motion.page, reduceMotion: reduceMotion) else {
            // No animation to wait for: just the update that draws the new page.
            Task { @MainActor in
                page = target; scene = Example()
                try? await Task.sleep(for: .seconds(Theme.Motion.Onboarding.pageSettle))
                arrived()
            }
            return
        }
        withAnimation(slide) { page = target; scene = Example() } completion: { arrived() }
    }

    /// The new page is in place: the buttons answer again and VoiceOver reads its title.
    private func arrived() {
        moving = false
        titleFocused = true
    }

    /// The figure and the boleto go up to where «Hoy» has them, and the welcome gives way to it
    /// (O7). Only when «Hoy» will show that same figure; otherwise it closes like any cover.
    private func becomeHome() {
        guard !still, showsHomeFigure else { return finish(.home) }
        moving = true
        withAnimation(Theme.Motion.Onboarding.become) { becoming = true } completion: {
            becameHome()
            withAnimation(Theme.Motion.Onboarding.giveWay) { gone = true } completion: { finish(.landed) }
        }
    }

    // MARK: The example

    /// Plays the page's example once. Still (reduced motion, Low Power Mode, tests), its end is
    /// what is drawn from the first frame (`landed`), and nothing plays.
    private func play() async {
        // The last page can be the first one drawn (screenshots): saved all the same.
        if page == pages - 1 { save() }
        let step = page
        guard await pause(Theme.Motion.Onboarding.start, on: step) else { return }
        // The keyboard from the start (O5); with VoiceOver the title is read first.
        if page == 1, !voiceOver { budgetFocused = true }
        guard !still else { return }
        switch page {
        case 0:
            withAnimation(Theme.Motion.countUp) { scene.opened = true }
            guard await pause(Theme.Motion.Onboarding.filling, on: step) else { return }
            for payment in WelcomeSample.coming {
                guard await land(payment, on: step), await pause(Theme.Motion.Onboarding.afterLanding, on: step) else { return }
            }
        case 3:
            guard await pause(Theme.Motion.Onboarding.paid, on: step) else { return }
            _ = await land(WelcomeSample.coming[0], on: step)
        default: break
        }
    }

    /// Wallet's notice drops in, flies into today, the figure goes down.
    private func land(_ payment: SamplePayment, on step: Int) async -> Bool {
        guard !still else { return false }
        withAnimation(Theme.Motion.Onboarding.noticeIn) { scene.notice = payment }
        guard await pause(Theme.Motion.Onboarding.noticeShown, on: step) else { return false }
        withAnimation(Theme.Motion.Onboarding.fly) { scene.flies = true }
        guard await pause(Theme.Motion.Onboarding.flight, on: step) else { return false }
        Theme.Motion.instantly { scene.notice = nil; scene.flies = false }
        withAnimation(Theme.Motion.Onboarding.land) { scene.landed += 1 }
        landings += 1
        return true
    }

    /// False once the welcome is on another step. The cancellation comes a moment after the page
    /// changes: a notice that came in between stayed over the next title (2026-12-23).
    private func pause(_ seconds: Double, on step: Int) async -> Bool {
        await pause(seconds) && page == step
    }

    private func pause(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }

    /// How many payments of the page's example have landed: all of them when still.
    private var landed: Int {
        guard still else { return scene.landed }
        return page == 0 ? WelcomeSample.coming.count : 1
    }
    private var opened: Bool { still || scene.opened }

    // MARK: The stage

    private var heading: some View {
        ZStack(alignment: .topLeading) {
            if becoming, fold == nil {
                homeHead
            } else {
                // The tallest title holds the room, so the figure under it never moves between
                // steps. Not with accessibility text, where it would only push things down.
                if !typeSize.isAccessibilitySize {
                    ForEach(0..<pages, id: \.self) { titleText(Self.titles[$0]).hidden() }
                }
                titleText(Self.titles[page])
                    // The example's notice comes in over it.
                    // The page went up to the figure: half a line showed under the steps.
                    .opacity(noticeCoversTitle || figureLeads ? Theme.Opacity.hidden : Theme.Opacity.visible)
                    // Back in as it went: the notice lands at once, and the title popped in with it.
                    .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: noticeCoversTitle || figureLeads)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .id(page)
                    .transition(still ? .identity : .storyChange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.bottom, isShort ? Theme.Space.l : Theme.Space.xxl)
    }

    /// «Hoy»'s own head, in its place.
    private var homeHead: some View {
        TicketHead(title: TicketHead.day(AppClock.now), number: charged.count, spoken: String())
            .mask(alignment: .leading) {
                Rectangle().scaleEffect(x: printed ? Theme.Size.barFullScale : Theme.Size.landingRingFrom, anchor: .leading)
            }
            .onAppear { withAnimation(Theme.Motion.Onboarding.print) { printed = true } }
            .transition(.opacity)
    }

    private var noticeCoversTitle: Bool { fold == nil && page == 0 && scene.notice != nil }

    private static let titles: [String] = [
        String(localized: "¿Cuánto puedes gastar hoy?"), String(localized: "¿Cuánto quieres gastar al mes?"),
        String(localized: "¿Qué pagas cada mes?"), String(localized: "¿Y si cada pago se anota solo?"),
        String(localized: "Tu mes está listo"),
    ]

    private func titleText(_ title: String) -> some View {
        Text(title)
            .font(.ticket(.pageTitle))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var stage: some View {
        MonthStage(caption: caption, days: days, outlined: today, wait: ticketWait,
                   landing: flying.map { min($0.day, Self.daysInMonth) }, landings: landings, glints: glints) {
            corner
        } figure: {
            if page == 1 {
                budgetField
            } else {
                stageFigure
            }
        } phrase: {
            if becoming, let homePace {
                HeroPhrase(pace: homePace, isCurrentMonth: true, wholeMoney: whole)
                    .transition(.opacity)
            }
        }
    }

    /// What is typed; picked with a tap, the digits roll to it first (O12).
    private var budgetField: some View {
        AmountInputField("Presupuesto", text: $budgetText, size: .hero,
                         identifier: "bienvenida-presupuesto", symbol: CurrencySymbol.of(currency))
            .focused($budgetFocused)
            .opacity(rolling == nil ? Theme.Opacity.visible : Theme.Opacity.hidden)
            // At once: fading, what was typed showed through the figure that rolls.
            .transaction(value: rolling == nil) { $0.animation = nil }
            .overlay(alignment: .leading) {
                if let rolling {
                    StageFigure(value: rolling, currency: currency)
                        .lineLimit(1)
                        .minimumScaleFactor(Theme.MinimumScale.figure)
                        .accessibilityHidden(true)
                        .transition(.identity)
                }
            }
            // One figure out, then the other in: «$12,000» and «$387» never one over the other.
            .transition(.storyChange)
    }

    /// Common budgets are picked with a tap: the figure rolls and the light goes over the month.
    private func pick(_ value: Decimal) {
        let before = budget ?? 0
        budgetText = AmountTyping.grouped(NSDecimalNumber(decimal: value).stringValue)
        // The keypad covers what the tap changes.
        budgetFocused = false
        guard !still, before != value else { return }
        rolling = before
        glints += 1
        rollTask?.cancel()
        rollTask = Task { @MainActor in
            withAnimation(Theme.Motion.Onboarding.land) { rolling = value }
            try? await Task.sleep(for: .seconds(Theme.Motion.Onboarding.rolled))
            guard !Task.isCancelled else { return }
            Theme.Motion.instantly { rolling = nil }
        }
    }

    private var stageFigure: some View {
        StageFigure(value: figure, currency: currency, tint: figureTint)
            .accessibilityLabel(spokenFigure)
            .accessibilityIdentifier("bienvenida-cada-dia")
            .transition(.storyChange)
    }

    /// Beside the caption: the currency while the budget is typed, or that this is an example.
    @ViewBuilder private var corner: some View {
        if page == 1 {
            Menu {
                Picker("Moneda", selection: Binding(get: { currency }, set: { currency = $0; pickedCurrency = true })) {
                    CurrencyOptions(codes: CurrencyPreference.offered)
                }
            } label: {
                CurrencyMenuLabel(code: currency)
                    .padding(.leading, Theme.Space.m)
                    .contentShape(Rectangle().inset(by: -Theme.Space.m))
            }
            .accessibilityLabel("Moneda")
            .accessibilityValue(CurrencyPreference.spoken(currency))
            .accessibilityIdentifier("bienvenida-moneda")
            // One out, then the other in: «Ejemplo» and «MXN» were read one over the other.
            .transition(.storyChange)
        } else if isExample {
            Text("Ejemplo").ticketCaption()
                .transition(.storyChange)
        }
    }

    private var isExample: Bool { page == 0 || page == 3 }

    private var caption: String {
        switch page {
        case 0, 3: return String(localized: "Hoy puedes gastar")
        case 1: return String(localized: "Presupuesto con todo y renta")
        default: break
        }
        if excess != nil { return String(localized: "Tus fijos pasan el presupuesto por") }
        if budget == nil {
            if page == 2 { return String(localized: "Tus fijos al mes") }
            let month = AppClock.now.formatted(.dateTime.month(.wide).locale(Locale.current))
            return String(localized: "Llevas en \(month)")
        }
        if page == pages - 1, countsToday { return String(localized: "Hoy puedes gastar") }
        return String(localized: "Cada día tienes")
    }

    private var figure: Decimal {
        switch page {
        case 0:
            guard opened else { return 0 }
            return WelcomeSample.coming.prefix(landed).reduce(WelcomeSample.figure) { $0 - $1.amount }
        case 3: return walletStart - (landed > 0 ? WelcomeSample.coming[0].amount : 0)
        default: break
        }
        if let excess { return excess }
        if budget == nil { return page == 2 ? fixedTotal : charged.reduce(0) { $0 + $1.amount } }
        return daily
    }

    private var figureTint: Color {
        if budget == nil, !isExample { return Theme.ink }
        return Theme.brass
    }

    private var spokenFigure: String {
        if page == 0 {
            return String(localized: "Ejemplo: llega un pago de Wallet, se anota solo y baja lo que puedes gastar hoy.")
        }
        return "\(caption) \(whole(figure))"
    }

    /// The example of a payment starts from the person's own figure, if a payment fits in it.
    private var walletStart: Decimal {
        daily > WelcomeSample.coming[0].amount ? daily : WelcomeSample.figure
    }

    // MARK: The boleto

    private var today: Int { Calendar.current.component(.day, from: AppClock.now) }
    private static var daysInMonth: Int { Calendar.current.range(of: .day, in: .month, for: AppClock.now)?.count ?? 30 }

    private var days: [MonthTicket.Day] {
        let count = Self.daysInMonth
        let marks: Set<Int> = page >= 2 && !becoming ? Set(fixed.map { min($0.day, count) }) : []
        return (1...count).map { number in
            MonthTicket.Day(spent: spent(on: number), share: share(on: number),
                            isMarked: marks.contains(number), isAhead: number > today)
        }
    }

    private func spent(on day: Int) -> CGFloat {
        switch page {
        case 0:
            if day == today { return WelcomeSample.today[min(landed, WelcomeSample.today.count - 1)] }
            return opened && day < today ? WelcomeSample.spent(on: day) : 0
        case 3:
            guard day == today, landed > 0 else { return 0 }
            return CGFloat(NSDecimalNumber(decimal: WelcomeSample.coming[0].amount / walletStart).doubleValue)
        default: return 0
        }
    }

    /// What the budget gives each day, lowered by the fixed expenses. From Wallet's page on, only
    /// today and the days to come: the budget begins today.
    private func share(on day: Int) -> CGFloat {
        guard page > 0, !becoming, let budget, let pace else { return 0 }
        if page >= 3, day < today { return 0 }
        guard page > 1 else { return 1 }
        let whole = budget / Decimal(pace.daysInMonth)
        return CGFloat(NSDecimalNumber(decimal: max(0, pace.dailyBase) / whole).doubleValue)
    }

    // MARK: Under the stage

    private var below: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            switch page {
            case 0:
                line(welcomeLine)
                if fold == nil { exampleRows.padding(.top, -Theme.Space.s) }
            case 1: budgetChoices
            case 2: fixedChoices
            case 3:
                if fold == nil { walletArt } else { walletLine }
            default: doneNotes
            }
        }
        .padding(.top, figureLeads || isShort ? Theme.Space.s : Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(becoming ? Theme.Opacity.hidden : Theme.Opacity.visible)
        .id(page)
        .transition(still ? .identity : .storyChange)
    }

    /// The one line under the boleto.
    private func line(_ text: AttributedString) -> some View {
        Text(text.keepingNameWhole())
            .font(.ticket(.callout))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ text: String) -> some View { line(AttributedString(text)) }

    private var exampleRows: some View {
        VStack(spacing: Theme.Space.none) {
            // On a short page the day gives its room to the payment under it, or neither was read.
            if fold != nil || !isShort {
                SampleDay(payments: landedPayments, currency: currency)
            }
            ForEach(landedPayments) { payment in
                SampleRow(payment: payment, currency: currency, perforated: payment != landedPayments.first)
                    .movesAsOne()
                    // Once the row below has made room, as everything that unfolds.
                    .transition(.unfold)
            }
        }
    }

    /// The newest on top, as in the list.
    private var landedPayments: [SamplePayment] {
        WelcomeSample.coming.prefix(landed).reversed() + [WelcomeSample.first]
    }

    /// iOS 26's automation fires only for payments made by holding the iPhone up.
    private var welcomeLine: String {
        if ShortcutsVersion.isIOS27 {
            return String(localized: "Cada pago con Apple Pay se anota solo. Tú solo miras la cifra.")
        }
        return String(localized: "Cada pago que haces acercando el iPhone se anota solo. Tú solo miras la cifra.")
    }

    private var budgetChoices: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            // The keypad leaves room for one of the two: the amounts to tap while nothing is
            // written, and what each day gets as it is typed. On a short iPhone only that one:
            // the other showed cut in half behind the button.
            if budgetFocused, budget != nil {
                perDay
                if !figureLeads { quickAmounts }
            } else {
                quickAmounts
                perDay
            }
        }
        .sensoryFeedback(.selection, trigger: currency)
    }

    private var perDay: some View {
        line(budgetLine).accessibilityIdentifier("bienvenida-por-dia")
    }

    /// What each day gets, as «Hoy» counts it: (budget − fixed) ÷ the month's days, rounded down.
    /// Not today's carried figure, which mid-month would add up the days already gone.
    private var budgetLine: AttributedString {
        guard budget != nil else {
            // It can stay empty (2026-11-18): said here, so nobody thinks it's required.
            return AttributedString(localized: "No tiene que ser exacto, lo cambias cuando quieras.")
        }
        if let excess {
            let over = whole(excess)
            return AttributedString(localized: "Tus fijos pasan el presupuesto por \(over).")
        }
        let text = AttributedString(localized: "Son **\(whole(daily))** al día. Incluye tu renta y tus otros pagos fijos.")
        return text.strongParts()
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
                    pick(value)
                }
                .accessibilityLabel(value.formatted(currencyStyle(currency).precision(.fractionLength(0))))
            }
        }
        .sensoryFeedback(.selection, trigger: budget)
    }

    /// Common fixed expenses not added yet, six at a time.
    private var fixedSuggestions: [String] {
        let taken = Set(landedFixed.map { $0.name.lowercased() })
        return Array(Self.commonFixed.filter { !taken.contains($0.lowercased()) }.prefix(6))
    }

    /// Shown in the person's language.
    private static let commonFixed: [String] = [
        String(localized: "Renta"), String(localized: "Luz"), "Internet", String(localized: "Celular"),
        String(localized: "Streaming"), String(localized: "Música"), String(localized: "Gimnasio"), String(localized: "Agua"),
    ]

    private var fixedChoices: some View {
        VStack(alignment: .leading, spacing: isShort ? Theme.Space.s : Theme.Space.l) {
            line(fixedLine)
                .id(fixedLine)
                .transition(still ? .identity : .storyChange)
            WrapLayout {
                ForEach(fixedSuggestions, id: \.self) { name in
                    TicketChip(name, systemImage: "plus") {
                        // Its chip stays until it lands: a second tap must not write it twice.
                        guard !fixed.contains(where: { $0.name.lowercased() == name.lowercased() }) else { return }
                        adding = FixedStart(name: name)
                    }
                }
                TicketChip("Otro", systemImage: "plus", identifier: "bienvenida-fijo-otro") {
                    adding = FixedStart(name: "")
                }
            }
            // They go and come back in their new place: moving there, they crossed each other.
            .id(fixedSuggestions)
            .transition(still ? .identity : .storyChange)
            VStack(spacing: Theme.Space.none) {
                ForEach(fixed) { item in
                    fixedRow(item)
                        .transition(.opacity)
                }
            }
        }
    }

    /// Where the figure comes from (O16): seeing it drop with each fixed expense raised «why?».
    private var fixedLine: AttributedString {
        guard !landedFixed.isEmpty else { return AttributedString(localized: "Tócalos uno por uno. Se anotan solos cada mes.") }
        let sum = landedFixed.reduce(Decimal(0)) { $0 + $1.amount }
        guard let budget, sum <= budget else { return AttributedString(localized: "Se anotan solos cada mes.") }
        let total = whole(budget), taken = whole(sum), days = Self.daysInMonth
        return AttributedString(localized: "\(total) menos **\(taken)** de fijos, entre \(days) días.").strongParts()
    }

    /// The drawing takes the room there is, so the bar never cuts it; with too little, only the line.
    private var walletArt: some View {
        ViewThatFits(in: .vertical) {
            walletPlay
            walletLine
        }
        .frame(height: artRoom, alignment: .top)
    }

    private var walletLine: some View {
        line(AttributedString(localized: "Acercas el iPhone y se anota solo. Al día **no entra a tu banco**.").strongParts())
    }

    private var payArt: some View {
        PlayOnceClock(until: Theme.Motion.Onboarding.pay) { seconds in
            PayArt(amount: whole(WelcomeSample.coming[0].amount), seconds: seconds)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: Theme.Size.stageArtLeast,
               idealHeight: artRoom == nil ? Theme.Size.stageArt : Theme.Size.stageArtLeast,
               maxHeight: Theme.Size.stageArt)
        .anchorPreference(key: NoticeSourceKey.self, value: .bounds) { $0 }
    }

    private var walletPlay: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            walletLine
            payArt
        }
    }

    @ViewBuilder private var doneNotes: some View {
        if foundInICloud {
            // iCloud's setup stayed and nothing typed here was saved (2026-11-19): said in
            // place of the figure, which was this page's and not the one «Hoy» will show.
            line(String(localized: "Tu configuración llegó de iCloud: se quedan el presupuesto y los gastos fijos de tu otro iPhone."))
        } else if budget == nil {
            line(Self.noBudgetText).spokenMenuPath(Self.noBudgetText)
        } else if excess != nil {
            line(Self.overBudgetText).spokenMenuPath(Self.overBudgetText)
        } else {
            line(monthLine)
        }
        if saveFailed {
            HintText(Self.fixedNotSaved)
                .spokenMenuPath(Self.fixedNotSaved)
        }
    }

    /// What is left of the month, as «Hoy» says it, and that a day's leftover isn't lost.
    private var monthLine: AttributedString {
        guard countsToday, let homePace else { return AttributedString(localized: "Lo que pagues en efectivo lo anotas con «+».") }
        let left = whole(homePace.sum.remaining)
        let text = AttributedString(localized: "Quedan **\(left)** este mes. Lo que pagues en efectivo lo anotas con «+».")
        return text.strongParts()
    }

    // The texts that name a way through «···», kept as strings so VoiceOver can be told the
    // same one with the button's spoken name (`MenuPath`, 2026-11-19).
    private static var fixedNotSaved: String {
        String(localized: "Al día no pudo guardar tus gastos fijos todavía. Revísalos en «··· › Gastos fijos».")
    }
    private static var noBudgetText: String {
        String(localized: "Fija tu presupuesto cuando quieras en «··· › Presupuesto» y Al día te dirá cuánto puedes gastar cada día.")
    }
    private static var overBudgetText: String { String(localized: "Ajústalo en «··· › Presupuesto».") }

    // MARK: The sums

    private var budget: Decimal? {
        guard let value = AmountParser.parse(budgetText)?.value, value > 0 else { return nil }
        return value
    }

    private var fixedTotal: Decimal { fixed.reduce(0) { $0 + $1.amount } }

    /// The month shared out evenly: what each day gets.
    private var pace: BudgetPace? { BudgetPace(budget: budget, spent: 0, reserved: fixedTotal, on: AppClock.now) }

    /// What a day gets, whole and rounded down, as on «Hoy».
    private var daily: Decimal {
        var input = pace?.dailyBase ?? 0, output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output
    }

    /// By how much the fixed expenses pass the budget: never a bare $0.
    private var excess: Decimal? {
        guard let budget, fixedTotal > budget else { return nil }
        return fixedTotal - budget
    }

    /// The fixed expenses whose day already came this month: they start charged.
    private var charged: [FixedDraft] { fixed.filter { Self.firstCharge(day: $0.day) <= AppClock.now } }

    /// The month as «Hoy» will read it once saved: the budget counts from today.
    private var homePace: BudgetPace? {
        let spent = charged.reduce(Decimal(0)) { $0 + $1.amount }
        let ofToday = charged.filter { Calendar.current.isDateInToday(Self.firstCharge(day: $0.day)) }
            .reduce(Decimal(0)) { $0 + $1.amount }
        return BudgetPace(budget: budget, spent: spent, spentToday: ofToday, fixedSpent: spent, fixedToday: ofToday,
                          reserved: fixedTotal - spent, startDay: today, on: AppClock.now)
    }

    /// The last page's figure is the one «Hoy» will show.
    private var showsHomeFigure: Bool {
        !foundInICloud && !saveFailed && countsToday && excess == nil && daily > 0
    }

    private func whole(_ value: Decimal) -> String {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, 0, .down)
        return output.formatted(currencyStyle(currency).precision(.fractionLength(0)))
    }

    // MARK: Fixed expenses

    /// The same row as in the month's list, with the day it is charged and the way to take it off.
    private func fixedRow(_ item: FixedDraft) -> some View {
        let category = FixedExpenseCatalog.category(for: item.name)
        let tile = CategoryIconTile(icon: category.map { CategoryStyle.icon(for: $0) } ?? "repeat",
                                    color: category.flatMap(CategoryStyle.colorIndex).map { Theme.categories[$0] })
        return HStack(alignment: .center, spacing: Theme.Space.s) {
            ExpenseRowLayout(name: item.name, tile: tile) {
                ExpenseMetaText(Text(dayText(item.day)))
            } amount: {
                Text(item.amount.formatted(currencyStyle(currency).precision(.fractionLength(2))))
                    .font(.ticket(.rowAmount))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
            }
            .accessibilityElement(children: .combine)
            Button("Quitar \(item.name)", systemImage: "xmark.circle.fill") {
                ticketWait = 0
                withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                    fixed.removeAll { $0.id == item.id }
                    landedFixed = fixed
                }
                let name = item.name
                say(String(localized: "Gasto fijo quitado: \(name)."))
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Theme.faint)
            .buttonStyle(.tapTarget)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dayText(_ day: Int) -> String {
        // Already charged this month (O16): it won't be taken again.
        let isCharged = Self.firstCharge(day: day) <= AppClock.now
        if day >= RepeatRule.lastDayOfMonth {
            return isCharged ? String(localized: "Último día · cobrado") : String(localized: "Último día del mes")
        }
        return isCharged ? String(localized: "Día \(day) · cobrado") : String(localized: "Día \(day)")
    }

    /// In the list right away (a tap on «Ahora no» while the sheet leaves must save it), and seen
    /// landing on its day once the sheet is gone.
    private func addFixed(_ item: FixedDraft) {
        if still {
            fixed.append(item)
            landedFixed = fixed
        } else {
            // Its row, its dot and the figure wait for it to land.
            let flight = Theme.Motion.Onboarding.afterSheet + Theme.Motion.Onboarding.flight
            ticketWait = flight
            withAnimation(Theme.Motion.settle.delay(flight)) { fixed.append(item) }
            fly(item)
            Task { @MainActor in
                _ = await pause(flight)
                withAnimation(Theme.Motion.settle) { landedFixed = fixed }
            }
        }
        added += 1
        // The new row lands under the chips, out of VoiceOver's way: said (2026-11-18).
        let amount = item.amount.formatted(currencyStyle(currency).precision(.fractionLength(2)))
        let name = item.name
        let day = item.day
        if day >= RepeatRule.lastDayOfMonth {
            say(String(localized: "Gasto fijo agregado: \(name), \(amount), el último día del mes."))
        } else {
            say(String(localized: "Gasto fijo agregado: \(name), \(amount), el día \(day)."))
        }
    }

    private func fly(_ item: FixedDraft) {
        fixedFlies = false
        flying = item
        Task { @MainActor in
            guard await pause(Theme.Motion.Onboarding.afterSheet) else { return }
            withAnimation(Theme.Motion.Onboarding.fly) { fixedFlies = true }
            guard await pause(Theme.Motion.Onboarding.flight), flying?.id == item.id else { return }
            landings += 1
            guard await pause(Theme.Motion.Onboarding.afterSheet), flying?.id == item.id else { return }
            Theme.Motion.instantly { flying = nil; fixedFlies = false }
        }
    }

    /// Spoken with VoiceOver on only.
    private func say(_ text: String) {
        if voiceOver { AccessibilityNotification.Announcement(text).post() }
    }

    // MARK: Saving

    /// Whatever was filled in is kept, even when the rest is skipped.
    private func save() {
        guard !saved else { return }
        saved = true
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
                || monthRows > 0
            countsToday = !known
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
                                 category: FixedExpenseCatalog.category(for: item.name), rule: nil, firstDate: first,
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
            rowsSaved = monthRows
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

/// How much of the page shows between the step bar and the bottom bar, or the keypad: the
/// container comes with the insets already taken out (measured on the iPhone Duo, 2026-12-23).
private func roomInSight(_ geometry: ScrollGeometry) -> CGFloat { geometry.containerSize.height }

#Preview { OnboardingView { _ in }.ticketPreview() }
