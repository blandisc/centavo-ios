import CentavoCore
import Combine
import CoreData
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// «Hoy», the first of the app's two tabs (`RootView`): the month's figure, a swipeable
/// boleto/calendar, then that month's payments.
///
/// The look is the approved "Noche ticket" (dark, brass, receipt type). The structure is
/// Apple's: a real navigation bar and bottom bar (Liquid Glass on iOS 26), a `List` with
/// swipe-to-delete, system menus and sheets.
///
/// This view is the frame (bars, sheets, what syncs); what scrolls is `HomeContent`, which asks
/// the store for the month on screen only and works its numbers out in `HomeModel`, once per
/// change instead of on every redraw.
struct ExpenseListView: View {

    /// Written out: the one the compiler makes up goes through every property below, and calling
    /// it took longer than `verify.sh` allows (2026-12-22).
    init() {}
    /// The newest and the oldest expense, one row each (audit 2026-11-02: it used to load every
    /// expense just to count them). How many there are is asked of the store as a count.
    @Query(HomeModel.newest(1)) private var newestRows: [Expense]
    @Query(HomeModel.oldest) private var oldestRows: [Expense]
    @State private var storeCount = 0

    /// How many expenses there are, counted by the store (`fetchCount`), not loaded.
    private func countStore() {
        storeCount = (try? context.fetchCount(FetchDescriptor<Expense>())) ?? storeCount
    }
    /// The newest payment the Wallet automation saved (only it keeps the raw text). Asked of
    /// the store, one row, instead of scanning every expense on each redraw.
    @Query(Self.latestCapture) private var latestCaptures: [Expense]
    @AppStorage(WalletWatch.lastArrivalKey) private var walletArrival: Double = 0
    @AppStorage(CaptureArrival.sessionKey) private var guideOpened: Double = 0
    @AppStorage(CaptureArrival.firstKey) private var firstArrival: Double = 0

    /// Before the remembered arrival existed, only the store knew: carry it over once, so
    /// deleting those payments later can't make Wallet look disconnected.
    private func rememberWalletArrival() {
        guard walletArrival <= 0, let newest = latestCaptures.first?.date else { return }
        WalletWatch.noteArrival(newest)
    }

    private static var latestCapture: FetchDescriptor<Expense> {
        var descriptor = FetchDescriptor<Expense>(
            predicate: #Predicate { $0.rawAmount != nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return descriptor
    }
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(BudgetStore.key) private var storedBudget = ""
    /// When the budget changed (`BudgetHistory`): which one judges each month, and from what day.
    @AppStorage(BudgetHistory.key) private var storedHistory = ""
    @AppStorage(CurrencyPreference.key) private var storedCurrency = ""
    /// The welcome runs once, and only on an empty app (someone who already has expenses
    /// is not new).
    @AppStorage("onboarded") private var onboarded = false
    @State private var showingOnboarding = false
    /// iCloud brought this person's setup while the welcome was open: it closed without saving,
    /// and says why once it has gone (`welcomeFoundSetup`).
    @State private var welcomeFoundICloud = false
    @State private var showingICloudNotice = false
    /// "Now" for the whole screen. Refreshed when the app comes back and when the clock
    /// jumps (midnight, a time-zone change), so the month and "today" never go stale.
    @State private var now = AppClock.now
    /// Months back from this one that are on screen: 0 is this month, -1 last month.
    @State private var monthOffset = 0
    /// A past month whose last expense was just deleted while on it (2026-11-18): it stays
    /// reachable, empty, until the arrows leave it, instead of the screen jumping to this month.
    @State private var keptMonth: Date?
    @State private var pendingDelete: Expense?
    @State private var showingSetup = false
    @State private var showingBudget = false
    @State private var currencyChanged = false
    /// The fixed expenses left in the old currency when it changed, and that currency: they are
    /// no longer set apart from «Hoy puedes gastar» (2026-11-18).
    @State private var fixedLeftBehind = 0
    @State private var previousCurrency = ""
    @State private var showingCatalogs = false
    @State private var adding = false
    @State private var editing: Expense?
    @State private var importing = false
    /// A tapped calendar day narrows the list to it.
    @State private var selectedDay: Int?
    /// The category tapped in «En qué se va»: the list shows only its expenses.
    @State private var selectedCategory: CategoryShare?
    /// The month they were tapped in: on another one they are nothing (`MonthPick`).
    @State private var pick = MonthPick()
    /// The search, the row left open by a swipe and the screen's numbers, worked out once.
    @State private var model = HomeModel()
    /// The payments the capture couldn't write down (`UnreadNotice`), as kept. Read by hand and
    /// not with `@AppStorage`: its key has a dot (what keeps it out of the backup), and
    /// `UserDefaults` doesn't announce changes to such keys one by one. Read again on any
    /// change to the settings and when the app comes back (`reloadPending`).
    @State private var pendingStored = UserDefaults.standard.string(forKey: UnreadNotice.listKey) ?? ""
    /// The pending payment «Anotar» opened the sheet for, until the sheet closes.
    @State private var resolvingPending: PendingPayment?
    @AppStorage(WhereItGoesStyle.key) private var whereItGoesStyle = WhereItGoesStyle.bar.rawValue
    /// What was just deleted, kept a few seconds so it can come back.
    @State private var lastDeleted: DeletedExpense?
    /// What «Anotar otra vez» just wrote down, kept a few seconds so it can be taken back.
    @State private var lastCopy: CopiedExpense?
    @State private var importMessage: String?
    /// The search field is open, with or without words in it.
    @State private var searchOpen = false
    /// A file read whose rows include some that look repeated: asked about before saving.
    @State private var pendingImport: PendingImport?
    /// Asked to import while iCloud was still bringing expenses down.
    @State private var importTooSoon = false
    /// A change made here (delete, undo, a category) that couldn't be saved.
    @State private var saveProblem: SaveProblem?
    /// Fixed expenses whose first charge is still to come (`FixedPlan`).
    @AppStorage(FixedPlan.key) private var storedPlans = ""
    /// How «Hoy puedes gastar» treats what a day leaves over (`AllowanceMode`).
    @AppStorage(AllowanceMode.key) private var storedMode = ""
    @State private var showingFixed = false
    /// The subscriptions (`SubscriptionBook`), and the sheet of one of them that is up.
    @AppStorage(Subscription.key, store: SubscriptionBook.defaults) private var storedSubscriptions = ""
    @AppStorage(Subscription.dismissedKey, store: SubscriptionBook.defaults) private var storedDismissed = ""
    @State private var subscriptionRoute: SubscriptionRoute?
    @State private var showingSettings = false
    /// What is new, and the links that came in (`NewsWatch`).
    @State private var showingNews = false
    @State private var linksOpened = 0
    /// «Avisarme antes» › «Pruébalo»: the charge opens at its switch.
    @State private var noticeIsAsked = false
    /// Ajustes opens on «Respaldo», straight into restoring: the welcome's «Restaurar un respaldo».
    @State private var settingsOpensRestore = false
    /// The launch already decided whether the welcome shows (`.task`).
    @State private var welcomeDecided = false
    /// The welcome already looks like «Hoy» and is fading over it: drawn now, or the fade went
    /// through black (2026-12-23).
    @State private var welcomeYields = false
    /// When the welcome was left for «Restaurar un respaldo»: it counts as done only once a
    /// restore worked after this (`finishWelcomeRestore`, 2026-11-19).
    @State private var welcomeRestoreSince: Date?
    @State private var backupWarning: String?
    /// «Guardar dónde pagas» is on and the iPhone doesn't let it (`PaymentPlace.warning`).
    @State private var placeWarning: String?
    /// «Cómo funciona», and where its «Pruébalo» goes once it has closed.
    @State private var showingTutorial = false
    @State private var afterTutorial: TutorialDestination?
    /// Where the welcome said to go, opened once it has gone (two covers can't overlap).
    @State private var afterOnboarding: OnboardingExit?
    @AppStorage(WalletWatch.key) private var ignoresWallet = false
    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.hiddenCategoriesKey) private var storedHiddenCategories = ""
    @AppStorage(UserCatalog.sourcesKey) private var storedSources = ""
    @AppStorage(UserCatalog.categoryColorsKey) private var storedCategoryColors = ""
    @AppStorage(UserCatalog.sourceColorsKey) private var storedSourceColors = ""
    /// What of the screen's entrance has already played (`Entrance`).
    @State private var entrance = Entrance()
    /// The list's width, measured. Each line takes it from here and not from
    /// `containerRelativeFrame`, which kept the landscape width after turning the phone back
    /// upright and left the whole screen wider and pushed off to the left (owner, 2026-10-27).
    @State private var listWidth: CGFloat?
    /// How wide the left column is on the open iPhone Duo; `nil`, one column (D1, 2026-12-23).
    @State private var fold: CGFloat?

    private var primaryCurrency: String { CurrencyPreference.resolve(storedCurrency) }

    /// The figure and the boleto are already where «Hoy» has them.
    private func showUnderWelcome() {
        entrance.arrivesDrawn = true
        entrance.barShown = true
        entrance.codeShown = true
        welcomeYields = true
    }

    /// What the welcome takes to be on screen at launch, even on a slow phone.
    private static let coverGoesUp = Duration.milliseconds(400)

    /// The welcome is up, or may come up at this launch and it isn't decided yet: «Hoy» waits
    /// under it, undrawn, so its entrance isn't spent where nobody sees it (2026-11-19).
    private var welcomeHides: Bool {
        (showingOnboarding && !welcomeYields) || (!welcomeDecided && !onboarded && newestRows.isEmpty)
    }
    /// Counts are written the Mexican way, like every figure of the app («5,000»). Months and
    /// days are written in the person's language (`Locale.current`).
    static let mexico = Locale(identifier: "es_MX")

    /// Changes the currency the month adds up in. The budget is a bare number, and 8,000
    /// pesos must not quietly become 8,000 dollars, so it asks about it. The fixed expenses in
    /// the old currency stop being set apart from «Hoy puedes gastar»: it says so too, instead
    /// of the figure going up without a word (2026-11-18).
    private func setPrimary(_ code: String) {
        let old = primaryCurrency
        if code != old, BudgetStore.amount(from: storedBudget) != nil {
            let originals = (try? context.fetch(HomeModel.originals)) ?? []
            let items = FixedOutlook.items(originals: originals, plans: FixedPlan.decode(storedPlans), now: now)
            fixedLeftBehind = items.filter { CurrencyResolver.isoCode(for: $0.currency, primary: old) == old }.count
            previousCurrency = old
            currencyChanged = true
        }
        storedCurrency = code
    }

    /// As far back as the oldest expense, and no further; deleting it pulls the limit forward,
    /// unless it was the last one of the month on screen (`keptMonth`).
    private var earliestOffset: Int {
        // Only while something is left: with nothing at all, the empty screen is this month's.
        let kept = oldestRows.isEmpty ? nil : keptMonth
        let oldest = [oldestRows.first?.date, kept].compactMap { $0 }.min()
        return MonthNavigator.earliestOffset(oldest: oldest, now: now)
    }

    /// The month on screen, as an offset from this one.
    private var shownOffset: Int { min(latestOffset, max(monthOffset, earliestOffset)) }

    /// As far ahead as a yearly charge, with something to be charged; otherwise, this month (SU2).
    private var latestOffset: Int {
        let charges = Subscription.decode(storedSubscriptions).contains { !$0.isCancelled(now: now) }
        return charges ? MonthNavigator.monthsAhead : 0
    }

    /// The month on screen, by its first instant: the same date for as long as the month is the
    /// same. It was `now` moved by whole months, a new date each time the app came back, and the
    /// picked day or category was let go as if the month had changed (2026-11-18).
    private func viewedMonth(_ offset: Int) -> Date {
        MonthNavigator.bounds(of: MonthNavigator.month(offsetBy: offset, from: now)).start
    }

    /// The arrows: to the month before or after, said out loud with its whole name, since the
    /// buttons only say «anterior» and «siguiente» (2026-11-18).
    private func goToMonth(_ offset: Int) {
        keptMonth = nil
        monthOffset = offset
        let name = viewedMonth(offset).formatted(.dateTime.month(.wide).year().locale(Locale.current))
        let said: String
        if offset == 0 { said = String(localized: "Este mes, \(name)") } else { said = name }
        AccessibilityNotification.Announcement(said).post()
    }

    var body: some View {
        let earliest = earliestOffset
        let offset = shownOffset
        let isCurrent = offset == 0
        let viewed = viewedMonth(offset)
        let lastCapture = WalletWatch.lastCapture(stored: walletArrival, newestInStore: latestCaptures.first?.date)
        let health = CaptureArrival.health(lastCapture: lastCapture, session: guideOpened, first: firstArrival, now: now)

        NavigationStack {
            // In stages: as one chain, the CI's compiler gave up type-checking it in reasonable time.
            let home = HomeContent(
                model: model, viewed: viewed, now: now, isCurrent: isCurrent,
                storeIsEmpty: newestRows.isEmpty,
                stamp: StoreStamp(count: storeCount, newest: newestRows.first?.date),
                settings: HomeSettings(budget: storedBudget, history: storedHistory, plans: storedPlans,
                                       subscriptions: storedSubscriptions, dismissed: storedDismissed,
                                       currency: primaryCurrency,
                                       mode: storedMode, whereItGoesStyle: whereItGoesStyle,
                                       ignoresWallet: ignoresWallet, backupWarning: backupWarning,
                                       placeWarning: placeWarning),
                catalog: model.catalog(categories: storedCategories, hidden: storedHiddenCategories,
                                       sources: storedSources, categoryColors: storedCategoryColors,
                                       sourceColors: storedSourceColors),
                health: health,
                pending: isCurrent ? UnreadNotice.pending(stored: pendingStored, now: now) : [],
                selectedDay: pick.holding(selectedDay, on: viewed), selectedCategory: pick.holding(selectedCategory, on: viewed),
                entrance: entrance, listWidth: listWidth, fold: newestRows.isEmpty ? nil : fold, actions: actions
            )
            .equatable()
            // Not drawn under the welcome (2026-11-19): mounted there, the figure counted up, the
            // boleto printed and today breathed behind the cover, and «Ver mi día» found «Hoy»
            // already done. Drawn as the welcome goes, its entrance plays where it is seen.
            let content = Group {
                if welcomeHides { Theme.background } else { home }
            }
            // A sheet's keyboard is not this screen's: it shrank the list behind, and iOS put the
            // first expense on top, so closing «Nuevo gasto» left the figure out of sight
            // (2026-12-23). Only the search types here.
            .ignoresSafeArea(searchOpen ? [] : .keyboard)
            .modifier(TopSearch(text: Bindable(model).searchText, isOpen: $searchOpen) { model.query = $0 })
            .modifier(RefreshesOnSave(model: model))
            .modifier(CountsStore(newest: newestRows.first?.persistentModelID,
                                  oldest: oldestRows.first?.persistentModelID, recount: countStore))
            .background(Theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: storedBudget) { _, budget in
                // The sheet and the welcome already wrote the change down with its day; this is
                // for one that came from elsewhere (iCloud, a restored backup).
                // Only `settleHistory`, never «it was `old` until today»: after restoring a backup
                // with another budget and no list, that would date today a change that never
                // happened and judge the backup's months with this phone's old budget
                // (independent review, 2026-11-11). With no list the budget is «always» that one.
                BudgetStore.settleHistory()
                if Store.syncsBudget { BudgetSync.push(budget) }
            }
            .onChange(of: storedCurrency) { _, code in
                if Store.syncsBudget { BudgetSync.push(code, for: CurrencyPreference.key) }
            }
            .onChange(of: storedMode) { _, mode in
                if Store.syncsBudget { BudgetSync.push(mode, for: AllowanceMode.key) }
            }
            let withBars = content
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // «Al día. Punto.»
                    BarSignature(model: model, viewed: viewed, isCurrent: isCurrent)
                        .clearOfFold(newestRows.isEmpty ? nil : fold)
                        // The «+» is read after the whole list: from the top, VoiceOver offers it
                        // here, the first thing on the screen (2026-11-18).
                        .accessibilityAction(named: "Anotar gasto") { adding = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Three groups, the first two with their name (B1, 2026-12-22): how the
                        // month is seen, what the month has, and the app's own.
                        Section("Ver como") {
                            Picker("Ver como", selection: $whereItGoesStyle.animation(reduceMotion ? nil : Theme.Motion.restyle)) {
                                ForEach(WhereItGoesStyle.allCases) { style in
                                    Label(style.title, systemImage: style.icon).tag(style.rawValue)
                                }
                            }
                            .pickerStyle(.inline)
                        }
                        Section("Tu mes") {
                            // One line each, no word broken in two (owner, 2026-11-11): the sheet already says
                            // «del mes», and the ways of paying are still inside «Categorías».
                            Button("Presupuesto", systemImage: "target") { showingBudget = true }
                            Button("Cobros", systemImage: "repeat") { showingFixed = true }
                            Button("Categorías", systemImage: "creditcard") { showingCatalogs = true }
                        }
                        Section {
                            Button("Conectar Wallet", systemImage: "wallet.pass") { showingSetup = true }
                            Button("Cómo funciona", systemImage: "play.rectangle") { showingTutorial = true }
                            Button("Ajustes", systemImage: "gearshape") { showingSettings = true }
                        }
                    } label: {
                        Label("Más", systemImage: "ellipsis")
                    }
                    // With the largest type and the iPhone Duo open upright, the system's menu ran off
                    // the left of the screen and cut its words (2026-12-25).
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                // Search and the brass «+» in the system's bottom bar, as Notes does.
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
                // Not while searching (B2, 2026-12-22): the field takes the whole bar.
                if !searchOpen {
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) {
                        // With its name, not a bare symbol: the iPhone Duo stands the bar on
                        // its side and needs both (Apple, "Adjusting bar behavior on iPhone Duo").
                        Button { adding = true } label: {
                            Label("Anotar gasto", systemImage: "plus")
                                .foregroundStyle(Theme.brass)
                        }
                    }
                }
                // ‹ › up top (2026-10-31). Only the
                // arrows: the ticket's head already names the month, and the signature must
                // keep its place in the middle.
                ToolbarItemGroup(placement: .topBarLeading) {
                    // A tap goes back one month; a long press lists them all to jump (2026-11-19).
                    MonthJumpMenu(offset: offset, earliest: earliest, now: now) { goToMonth($0) }
                    Button("Mes siguiente", systemImage: "chevron.right") { goToMonth(offset + 1) }
                        .disabled(offset >= latestOffset)
                }
            }
            .sheet(isPresented: $showingSetup) { SetupGuideView() }
            // The widgets' «+» and «Fijar presupuesto» (`centavo://anotar`, `centavo://presupuesto`).
            .onOpenURL { openLink($0) }
            .onChange(of: storedBudget) { WidgetBridge.refresh() }
            .onChange(of: storedHistory) { WidgetBridge.refresh() }
            .onChange(of: storedPlans) { WidgetBridge.refresh() }
            .onChange(of: storedCurrency) { WidgetBridge.refresh() }
            .onChange(of: storedSubscriptions) { WidgetBridge.refresh() }
            // The widgets get the new rule with the snapshot, and redraw.
            .onChange(of: storedMode) { WidgetBridge.refresh() }
            .onChange(of: adding) { _, isUp in if isUp { model.holdNumbers() } }
            .sheet(isPresented: $adding, onDismiss: sheetGone) {
                // Adding while looking at a past month puts the expense in that month. A pending
                // payment being written down fills the sheet with what was read of it, and goes
                // from the list only when the sheet says it saved.
                // Read through a binding, in a view of its own: a sheet's content built here
                // still sees the state as it was before «Anotar» set it, the first time it opens,
                // and the sheet came up empty.
                NewExpenseSheet(pending: $resolvingPending,
                                // A month to come has no expenses yet: what is written down on it is today's.
                                initialDate: offset >= 0 ? nil : MonthNavigator.closingMoment(of: viewed),
                                primaryCurrency: primaryCurrency, saved: removePending, landed: model.willLand)
            }
            // The intents and «Descartar» write the list straight to `UserDefaults`.
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                .receive(on: DispatchQueue.main)) { _ in reloadPending() }
            .onChange(of: now) { _, _ in reloadPending() }
            .sheet(item: $editing) { ExpenseEditorView(expense: $0, onDelete: { delete($0) }) }
            let withSheets = withBars
            .sheet(isPresented: $showingBudget) {
                BudgetSheet(stored: $storedBudget, storedMode: $storedMode, currency: primaryCurrency) { budget, mode in
                    // This month, asked of the store: only its rows and the fixed expenses.
                    TodayBudget.pace(budget: budget,
                                     rows: (try? context.fetch(HomeModel.monthRows(of: now))) ?? [],
                                     originals: (try? context.fetch(HomeModel.originals)) ?? [],
                                     plans: FixedPlan.decode(storedPlans),
                                     primary: primaryCurrency, month: now, now: now, mode: mode,
                                     history: storedHistory, in: context)
                }
            }
            .confirmsDelete(of: $pendingDelete, primaryCurrency: primaryCurrency, undoable: true) {
                delete($0)
            }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                importMessage = importFile(result)
            }
            .modifier(SaveProblemAlert(problem: $saveProblem))
            .alert("Importar CSV", isPresented: importAlertShown) {
                Button("Listo", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
            .modifier(ImportQuestionAlert(pending: $pendingImport) { asked, repeated in
                importMessage = importText(asked.text, repeated: repeated)
            })
            .modifier(ImportTooSoonAlert(isPresented: $importTooSoon) { importing = true })
            // A new month, by the arrows or by midnight on the 1st, starts unfiltered.
            .onChange(of: viewed) { _, _ in selectedDay = nil; selectedCategory = nil }
            // Another view starts unfiltered: what was picked may not be on it.
            .onChange(of: whereItGoesStyle) { _, _ in selectedCategory = nil }
            .modifier(Feedback(expenseCount: storeCount, newest: newestRows.first?.date))
            .overlay(alignment: .bottom) { undoOverlay }
            .modifier(KeepsTime(now: $now, monthOffset: $monthOffset, context: context))
            withSheets
            .modifier(CatalogsSheet(isPresented: $showingCatalogs))
            .sheet(isPresented: $showingFixed) { ChargesView() }
            .sheet(item: $subscriptionRoute, onDismiss: { noticeIsAsked = false }) {
                SubscriptionSheet(route: $0).environment(\.opensAtNotice, noticeIsAsked)
            }
            .modifier(PlaceWatch(warning: $placeWarning, waits: welcomeHides || showingOnboarding))
            .modifier(BackupWatch(warning: $backupWarning, now: now, settingsShown: showingSettings))
            .sheet(isPresented: $showingSettings, onDismiss: {
                settingsOpensRestore = false
                finishWelcomeRestore()
            }) {
                SettingsView(currency: primaryCurrency, setCurrency: setPrimary,
                             health: health,
                             openGuide: { afterSettings { showingSetup = true } },
                             importCSV: { afterSettings(startImport) },
                             opensRestore: $settingsOpensRestore)
                    .environment(\.openNews, OpenNews { place in afterSettings { openNews(place) } })
            }
            .modifier(NewsWatch(isShown: $showingNews, isTaken: presentsSomething || searchOpen, waits: newsWaits,
                                links: linksOpened, open: openNews))
            .onChange(of: storedPlans) { _, value in
                if Store.syncsBudget { BudgetSync.push(value, for: FixedPlan.key) }
            }
            .modifier(BudgetCurrencyCheck(isPresented: $currencyChanged, currency: primaryCurrency,
                                          fixedLeft: fixedLeftBehind, previous: previousCurrency,
                                          onReview: { showingBudget = true }, onFixed: { showingFixed = true }))
            .task {
                UnreadNotice.prepare()
                reloadPending()
                rememberWalletArrival()
                // A budget changed while the app was closed (iCloud) gets its day now.
                BudgetStore.settleHistory()
                // Siri learns the categories it can be asked about («¿Cuánto llevo en Café?»).
                CentavoShortcuts.updateAppShortcutParameters()
                // Decided before the currency: the welcome asks for it itself. A reinstall or a
                // new phone: the expenses are still coming from iCloud.
                let welcomes = !onboarded && newestRows.isEmpty && Onboarding.isAllowed
                    && !(Store.syncsBudget && BudgetSync.hasSetupElsewhere)
                // In the same update as the cover below: «Hoy» is drawn only if it doesn't come.
                welcomeDecided = true
                // Never chosen: settle it once, from what the payments are in (pesos if none),
                // so it cannot drift with the phone's settings. Not under the welcome: written
                // now, it went up to iCloud and a welcome closed halfway never came back
                // (2026-11-18). Until it is chosen, `primaryCurrency` shows pesos all the same.
                if !welcomes { settleCurrency() }
                if GuideDebug.opensAtLaunch { showingSetup = true }
                openRequestedSheet()
                // A new expense half typed when iOS closed the app: its sheet again, once per
                // launch (2026-11-19). Not under the welcome, nor over a sheet already up: SwiftUI
                // can't show a second one, and «+» stayed stuck (independent review, 2026-11-19).
                if !ExpenseDraftStore.checkedThisLaunch {
                    ExpenseDraftStore.checkedThisLaunch = true
                    let reopens = !welcomes && ExpenseDraftStore.saved != nil
                    if reopens, !presentsSomething { adding = true }
                }
                // Done here before iCloud had the mark (2026-11-02): say so now, or a second phone
                // with only the currency in iCloud would start the welcome over (independent
                // review, 2026-11-18).
                guard !onboarded else {
                    if Store.syncsBudget { BudgetSync.markOnboarded() }
                    return
                }
                if welcomes {
                    // In place, not sliding up over a «Hoy» that was already drawn (2026-11-18). By
                    // UIKit's switch: at launch the cover goes up after this update, without its
                    // transaction, and slid over the bars all the same (2026-12-23).
                    UIView.setAnimationsEnabled(false)
                    showingOnboarding = true
                    try? await Task.sleep(for: Self.coverGoesUp)
                    UIView.setAnimationsEnabled(true)
                } else {
                    onboarded = true
                }
            }
            .modifier(SetupArrival(noticeShown: $showingICloudNotice, arrived: welcomeFoundSetup))
            .fullScreenCover(isPresented: $showingOnboarding, onDismiss: openAfterOnboarding) {
                OnboardingView(becameHome: showUnderWelcome) { exit in
                    // «Restaurar un respaldo» saved nothing: done only once the restore works
                    // (2026-11-19). Marked now, a cancelled Face ID or file picker left an empty
                    // «Hoy» with no way back to the welcome, and told iCloud this iPhone was set up.
                    if exit == .restore {
                        welcomeRestoreSince = AppClock.now
                    } else {
                        onboarded = true
                        if Store.syncsBudget { BudgetSync.markOnboarded() }
                    }
                    afterOnboarding = exit
                    // It already turned into «Hoy» (O7): nothing left to slide away.
                    var leaves = Transaction()
                    leaves.disablesAnimations = exit == .landed
                    withTransaction(leaves) { showingOnboarding = false }
                }
            }
            .fullScreenCover(isPresented: $showingTutorial, onDismiss: openAfterTutorial) {
                TutorialView { afterTutorial = $0 }
            }
        }
        // Measured on the whole screen, not on the scroll view: the scroll view takes its
        // content's width, so a width read there stayed at the landscape one. Its size is
        // already inside the sides kept clear in landscape (the Dynamic Island).
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
        .readsFold($fold)
    }

    /// What the scrolling part asks of the frame: sheets to open, filters to set, an expense to
    /// change. Each one sets this view's state, so they do the same whenever they are called.
    private var actions: HomeActions {
        HomeActions(
            selectDay: { day in
                // The list changes at once: easing it left the old rows fading over the new
                // ones, under the calendar, for half a second.
                Theme.Motion.instantly { pick.month = viewedMonth(shownOffset); selectedDay = day; selectedCategory = nil }
            },
            selectCategory: { line in
                Theme.Motion.instantly { pick.month = viewedMonth(shownOffset); selectedCategory = line; selectedDay = nil }
            },
            clearDay: { Theme.Motion.instantly { selectedDay = nil } },
            clearCategory: { Theme.Motion.instantly { selectedCategory = nil } },
            add: { adding = true },
            setBudget: { showingBudget = true },
            setup: { showingSetup = true },
            openSettings: { showingSettings = true },
            // Opening the guide no longer clears what is pending: only the person does.
            openGuideFromWarning: { showingSetup = true },
            ignoreWallet: {
                withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) { ignoresWallet = true }
            },
            logPending: { logPending($0) },
            discardPending: { removePending($0.id) },
            discardAllPending: {
                UnreadNotice.clear()
                reloadPending()
            },
            setPrimary: { setPrimary($0) },
            edit: { editing = $0 },
            openCharge: { subscriptionRoute = $0 },
            askDelete: { pendingDelete = $0 },
            setCategory: { setCategory($0, of: $1) },
            change: { expense, edit in applyChange(edit, to: expense) },
            logAgain: { logAgain($0, elsewhere: shownOffset != 0 || model.isSearching) }
        )
    }
}

/// «Mes anterior»: a tap goes one month back; held, the system menu lists every month from
/// this one back to the earliest with data, the one on screen checked, to jump straight there
/// (2026-11-19). On the earliest month there is nothing behind it: a tap opens the list
/// instead (third QA round). Off only when there is a single month.
private struct MonthJumpMenu: View {
    let offset: Int
    let earliest: Int
    let now: Date
    let goTo: (Int) -> Void

    private var chosen: Binding<Int> {
        Binding(get: { offset }, set: { goTo($0) })
    }

    var body: some View {
        if offset > earliest {
            Menu { months } label: { label } primaryAction: { goTo(offset - 1) }
                .accessibilityHint("Mantén presionado para elegir otro mes")
        } else {
            Menu { months } label: { label }
                .disabled(earliest >= 0)
                .accessibilityHint("Abre la lista de meses")
        }
    }

    private var label: some View {
        Label("Mes anterior", systemImage: "chevron.left")
    }

    private var months: some View {
        Picker("Ir al mes", selection: chosen) {
            ForEach(MonthNavigator.jumpOffsets(earliest: earliest), id: \.self) { month in
                Text(name(month)).tag(month)
            }
        }
        .pickerStyle(.inline)
    }

    /// «noviembre de 2026», in the iPhone's language.
    private func name(_ month: Int) -> String {
        let date = MonthNavigator.month(offsetBy: month, from: now)
        return date.formatted(.dateTime.month(.wide).year().locale(Locale.current))
    }
}

/// The frame's settings the scrolling part reads.
private struct HomeSettings: Equatable {
    let budget: String
    let history: String
    let plans: String
    let subscriptions: String
    let dismissed: String
    let currency: String
    let mode: String
    let whereItGoesStyle: String
    let ignoresWallet: Bool
    /// The daily backup failed or is days late (`DailyBackup.warning`); `nil` while it's fine.
    let backupWarning: String?
    let placeWarning: String?
}

/// Asks for the location where «Guardar dónde pagas» is on and this iPhone was never asked (a new
/// iPhone, a restored backup), and keeps what «Hoy» says when it is denied (2026-12-24).
private struct PlaceWatch: ViewModifier {
    @Binding var warning: String?
    /// The welcome is up: no question over it.
    let waits: Bool
    @AppStorage(PaymentPlace.key) private var savesPlace = false
    @Environment(\.scenePhase) private var scenePhase

    private func check() {
        let access = PaymentPlace.access
        warning = PaymentPlace.warning(isOn: savesPlace, access: access)
        // Only in front: iOS drops the question of an app in the background.
        guard !waits, scenePhase == .active, PaymentPlace.asksOnOpening(isOn: savesPlace, access: access,
                                                                               hasAsked: PaymentPlace.hasAsked) else { return }
        PaymentPlace.requestPermission()
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { check() }
            .onChange(of: waits) { check() }
            .onChange(of: savesPlace) { check() }
            .onReceive(NotificationCenter.default.publisher(for: PaymentPlace.permissionChanged)) { _ in
                warning = PaymentPlace.warning(isOn: savesPlace, access: PaymentPlace.access)
            }
    }
}

/// What the scrolling part can ask of the frame (`ExpenseListView.actions`).
private struct HomeActions {
    let selectDay: (Int?) -> Void
    let selectCategory: (CategoryShare?) -> Void
    let clearDay: () -> Void
    let clearCategory: () -> Void
    let add: () -> Void
    let setBudget: () -> Void
    let setup: () -> Void
    let openSettings: () -> Void
    let openGuideFromWarning: () -> Void
    /// «No uso Wallet» on the warning or the empty screen's card: «Avisar si no llegan pagos» off.
    let ignoreWallet: () -> Void
    /// The payments the capture couldn't write down (`PendingPaymentsPanel`).
    let logPending: (PendingPayment) -> Void
    let discardPending: (PendingPayment) -> Void
    let discardAllPending: () -> Void
    let setPrimary: (String) -> Void
    let edit: (Expense) -> Void
    /// A charge, or what asks about one (SU2).
    let openCharge: (SubscriptionRoute) -> Void
    let askDelete: (Expense) -> Void
    let setCategory: (String, Expense) -> Void
    /// A change from the row's menu («No es repetida», «Sí cuenta», «No cuenta»), saved right
    /// then; if it fails, it's said (2026-11-02, second audit: it was saved with `try?`).
    let change: (Expense, @escaping (Expense) -> Void) -> Void
    /// «Anotar otra vez»: the copy is dated today, and says so when today is not on screen.
    let logAgain: (Expense) -> Void
}

/// What scrolls: the hero, the carousel and the month's days (or a search's results).
///
/// It asks the store for the month on screen, and for the last few months only when the note
/// needs them. It only redraws when what it shows changes (`Equatable`): a sheet opening or the
/// frame redrawing for another reason leaves it alone.
private struct HomeContent: View, Equatable {
    @Environment(\.dynamicTypeSize) private var typeSize
    let model: HomeModel
    let viewed: Date
    let now: Date
    let isCurrent: Bool
    /// No expense at all, in any month.
    let storeIsEmpty: Bool
    let stamp: StoreStamp
    let settings: HomeSettings
    let catalog: CategoryCatalog
    let health: CaptureHealth
    /// Payments the capture couldn't write down, newest first; empty on a past month.
    let pending: [PendingPayment]
    let selectedDay: Int?
    let selectedCategory: CategoryShare?
    let entrance: Entrance
    let listWidth: CGFloat?
    /// The left column's width, on the open iPhone Duo.
    let fold: CGFloat?
    let actions: HomeActions
    /// The list's scroll: the only one, or the right column's.
    @State private var scroll = ScrollPosition()
    /// The left column's.
    @State private var topScroll = ScrollPosition()
    /// How much of the list shows at once.
    @State private var viewport: CGFloat = .zero

    @Query private var monthRows: [Expense]
    @Query private var recentRows: [Expense]
    @Query(HomeModel.originals) private var originals: [Expense]
    @Environment(\.modelContext) private var context

    init(model: HomeModel, viewed: Date, now: Date, isCurrent: Bool, storeIsEmpty: Bool, stamp: StoreStamp,
         settings: HomeSettings, catalog: CategoryCatalog, health: CaptureHealth, pending: [PendingPayment],
         selectedDay: Int?, selectedCategory: CategoryShare?, entrance: Entrance, listWidth: CGFloat?,
         fold: CGFloat?, actions: HomeActions) {
        self.model = model
        self.viewed = viewed
        self.now = now
        self.isCurrent = isCurrent
        self.storeIsEmpty = storeIsEmpty
        self.stamp = stamp
        self.settings = settings
        self.catalog = catalog
        self.health = health
        self.pending = pending
        self.selectedDay = selectedDay
        self.selectedCategory = selectedCategory
        self.entrance = entrance
        self.listWidth = listWidth
        self.fold = fold
        self.actions = actions
        _monthRows = Query(HomeModel.monthRows(of: viewed))
        _recentRows = Query(HomeModel.recentRows(now: now, isCurrent: isCurrent))
    }

    /// Everything but `actions`: they only set the frame's state, the same on every redraw.
    nonisolated static func == (lhs: HomeContent, rhs: HomeContent) -> Bool {
        lhs.model === rhs.model && lhs.viewed == rhs.viewed && lhs.now == rhs.now
            && lhs.isCurrent == rhs.isCurrent && lhs.storeIsEmpty == rhs.storeIsEmpty
            && lhs.stamp == rhs.stamp && lhs.settings == rhs.settings && lhs.catalog == rhs.catalog
            && lhs.health == rhs.health && lhs.pending == rhs.pending
            && lhs.selectedDay == rhs.selectedDay && lhs.selectedCategory == rhs.selectedCategory
            && lhs.entrance === rhs.entrance && lhs.listWidth == rhs.listWidth && lhs.fold == rhs.fold
    }

    var body: some View {
        let primary = settings.currency
        let isFuture = viewed > now
        // A day to come opens its charges in the calendar; it has no expenses to narrow the list to.
        let listDay = selectedDay.flatMap { day in
            isFuture || (isCurrent && day > Calendar.current.component(.day, from: now)) ? nil : day
        }
        let inputs = MonthInputs(viewed: viewed, now: now, isCurrent: isCurrent, budget: settings.budget,
                                 history: settings.history, plans: settings.plans, subscriptions: settings.subscriptions,
                                 currency: primary, mode: settings.mode,
                                 selectedDay: listDay, selectedCategory: selectedCategory)
        let month = model.month(inputs, rows: monthRows, originals: originals, in: context)
        let charges = model.charges(inputs, dismissed: settings.dismissed, rows: monthRows, originals: originals,
                                    stamp: stamp, catalog: catalog, in: context)
        let searching = model.isSearching
        let search = searching ? model.search(now: now, stamp: stamp, currency: primary, in: context) : nil
        // The note is only on this month's carousel; past the budget, the plan above already says
        // where the month closes.
        // In two columns the month stays on the left while the right one searches.
        let showsCarousel = (!searching || fold != nil) && !storeIsEmpty
        let note = showsCarousel && isCurrent && (month.pace?.remaining ?? 0) >= 0
            ? model.note(rows: recentRows, now: now, primary: primary, budget: settings.budget,
                         reserved: month.pace?.reserved ?? 0)
            : nil
        let shown = model.numbers(for: month, viewed: viewed)
        let header = { (part: HomeHeader.Part) in
            HomeHeader(
                part: part, month: part == .list ? month : shown,
                searchCount: search?.count, searchTotal: search?.total, storeIsEmpty: storeIsEmpty,
                viewed: viewed, now: now, isCurrent: isCurrent, currency: primary, note: note,
                style: WhereItGoesStyle(rawValue: settings.whereItGoesStyle) ?? .bar,
                selectedDay: listDay, pickedDay: selectedDay, selectedCategory: selectedCategory,
                charges: charges, isFuture: isFuture,
                showsCapture: isCurrent && !settings.ignoresWallet,
                health: health, pending: pending,
                backupWarning: isCurrent ? settings.backupWarning : nil,
                placeWarning: isCurrent ? settings.placeWarning : nil,
                entrance: entrance, model: model, actions: actions
            )
        }
        let filtered = listDay != nil || selectedCategory != nil
        // A day or a category with few expenses, picked with the screen scrolled: the list got too
        // short for where it was and everything leapt down. It keeps a screen's room (2026-12-23).
        let ledger = HomeLedger(groups: search?.groups ?? month.groups, primaryCurrency: primary, now: now,
                                catalog: catalog, model: model, actions: actions)
            .frame(minHeight: filtered && fold == nil && !searching ? viewport : nil, alignment: .top)
            // Closing the search, the month's list starts in its place: it came down across the
            // figure and «En qué se va» from where the results were (2026-12-23).
            .id(searching)
            .transition(.identity)

        // Not a `List`: a list snaps a row to its new height, and the carousel's height has
        // to ease with the list below it (it leapt and wobbled, measured frame by frame).
        Group {
            if let fold, let listWidth {
                // The open iPhone Duo (D1, 2026-12-23): the month on one side of the fold and its
                // expenses on the other, each with its own scroll.
                HStack(spacing: Theme.Space.none) {
                    column(width: fold, position: $topScroll, searching: searching) { header(.month) }
                        .modifier(TellsHeadGone(model: model))
                        .modifier(ShowsOpenedDay(model: model, position: $topScroll))
                    column(width: listWidth - fold, position: $scroll, searching: searching, top: -Theme.Space.s) {
                        header(.list)
                        ledger
                    }
                    .modifier(KeepsPlace(model: model))
                }
            } else {
                // The top (hero, carousel, filters) is not lazy: it is a handful of views, and a lazy
                // one dropped them when scrolled far, taking the carousel's page and the entrance with
                // it. Only the days below are lazy.
                column(width: listWidth, position: $scroll, searching: searching) {
                    header(.whole)
                    ledger
                }
                .modifier(TellsHeadGone(model: model))
                .modifier(ShowsOpenedDay(model: model, position: $scroll))
                .modifier(KeepsPlace(model: model))
            }
        }
        // Another month starts at its top, where its figure is (M1, 2026-12-23).
        .onChange(of: ListTop(viewed: viewed, asked: model.topsAsked)) { _, _ in
            Theme.Motion.instantly { scroll.scrollTo(edge: .top); topScroll.scrollTo(edge: .top) }
        }
        // Folding or unfolding lays the list out again: it goes back to the row it was on.
        .onChange(of: fold == nil) { _, _ in
            model.layoutChanged()
            returnToRow(search?.groups ?? month.groups)
        }
        // On its own side of the fold, what was picked is read from its first row.
        .onChange(of: PickedFilter(day: selectedDay, category: selectedCategory)) { _, _ in
            // Letting it go keeps the place.
            if fold != nil, filtered { Theme.Motion.instantly { scroll.scrollTo(edge: .top) } }
        }
        // The picked category's last expense went away (deleted, filed elsewhere): nothing to show,
        // and every line of «En qué se va» stayed dimmed (2026-12-23).
        .onChange(of: selectedCategory != nil && month.shownCount == 0) { _, isEmpty in
            if isEmpty { actions.clearCategory() }
        }
        // Under the tabs, or under the «+»'s own bar without them (`RootView`), the list blurs the
        // way iOS does it under any bar.
        // With the accessibility text sizes the rows show whole through the soft edge and got in
        // the way of the bar: it gets a floor (T2, 2026-12-22).
        .scrollEdgeEffectStyle(typeSize.isAccessibilitySize ? .hard : .soft, for: .bottom)
        // In two columns only the right one passes under the title: the system's own floor was a gray
        // slab cut at the fold (2026-12-23).
        .scrollEdgeEffectStyle(fold == nil ? nil : .soft, for: .top)
        // A warning the moment the budget is blown.
        .sensoryFeedback(.warning, trigger: isCurrent && (month.pace?.remaining ?? 0) < 0) { old, new in
            !old && new
        }
        .onChange(of: searching) { _, isOn in if !isOn { model.searchClosed() } }
    }

    /// A scroll of the screen: the only one, or one of the two columns.
    private func column(width: CGFloat?, position: Binding<ScrollPosition>, searching: Bool,
                        top: CGFloat = Theme.Space.s, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.none) { content() }
                // On the right the first day has its own air: up, to sit on the line of the date.
                .padding(.top, top)
                .environment(\.listWidth, width)
                .coordinateSpace(.named(CalendarPage.listSpace))
                // A tap anywhere else lets the picked day or category go, its card with it (owner,
                // 2026-10-30). Rows, bars and buttons take their own taps first.
                .contentShape(Rectangle())
                .onTapGesture {
                    // Not while searching (2026-11-18): the filter is hidden then, and a tap to put
                    // the keyboard away let it go unseen; it comes back when the search closes.
                    guard !searching else { return }
                    if selectedDay != nil { actions.clearDay() }
                    if selectedCategory != nil { actions.clearCategory() }
                }
        }
        .scrollPosition(position)
        .frame(width: width)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
        // Scrolling closes a row left open by a swipe, as in a system list.
        .onScrollPhaseChange { _, phase in
            if phase == .interacting, model.openRow != nil { model.openRow = nil }
        }
    }

    private func returnToRow(_ groups: [DayGroup]) {
        let first = groups.first?.items.first?.persistentModelID
        guard let row = model.visibleRows.first, !model.visibleRows.contains(where: { $0 == first }) else { return }
        Task { @MainActor in
            // Once the new layout has its rows.
            try? await Task.sleep(for: .seconds(Theme.Motion.Onboarding.pageSettle))
            Theme.Motion.instantly { scroll.scrollTo(id: row, anchor: .top) }
        }
    }
}

private struct ListTop: Equatable {
    let viewed: Date
    let asked: Int
}

private struct PickedFilter: Equatable {
    let day: Int?
    let category: CategoryShare?
}

/// «al día.» in the bar; on another month whose head scrolled away, that month: «noviembre.»
/// (M1, 2026-12-23). A view of its own, so scrolling past the head redraws it and not the screen.
private struct BarSignature: View {
    let model: HomeModel
    let viewed: Date
    let isCurrent: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var month: String {
        let style = Date.FormatStyle.dateTime.month(.wide).locale(Locale.current)
        let sameYear = Calendar.current.isDate(viewed, equalTo: AppClock.now, toGranularity: .year)
        return viewed.formatted(sameYear ? style : style.year())
    }

    var body: some View {
        let namesMonth = !isCurrent && model.headGone
        Group {
            if namesMonth {
                Signature(month, spoken: month).transition(.opacity)
            } else {
                Signature("al día", spoken: "Al día").transition(.opacity)
            }
        }
        .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: namesMonth)
    }
}

/// A day opened in the last week left its charges under the bottom bar, or past the screen: the list
/// goes up just enough to show them, in the same movement, and never past the day itself (2026-12-24).
private struct ShowsOpenedDay: ViewModifier {
    let model: HomeModel
    @Binding var position: ScrollPosition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { scroll in
                let top = scroll.contentOffset.y + scroll.contentInsets.top
                // `containerSize` comes without the bars already (measured, 2026-12-24).
                let bottom = top + scroll.containerSize.height
                return top...max(top, bottom)
            } action: { _, sight in model.inSight = sight }
            .onChange(of: model.openedDay) { _, opened in
                guard let opened else { return }
                let sight = model.inSight
                let hidden = opened.frame.maxY + Theme.Space.s - sight.upperBound
                let room = opened.frame.minY - Theme.Space.s - sight.lowerBound
                let distance = min(hidden, room)
                guard distance > 0 else { return }
                withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
                    position.scrollTo(y: sight.lowerBound + distance)
                }
            }
    }
}

private struct TellsHeadGone: ViewModifier {
    let model: HomeModel

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Bool.self) { scroll in
            scroll.contentOffset.y + scroll.contentInsets.top > Theme.Size.headGone
        } action: { _, gone in model.headGone = gone }
    }
}

/// Writes down which expenses are on screen (`HomeModel.visibleRows`).
private struct KeepsPlace: ViewModifier {
    let model: HomeModel

    func body(content: Content) -> some View {
        content.onScrollTargetVisibilityChange(idType: PersistentIdentifier.self) { model.visibleRows = $0 }
    }
}

/// The brass behind the expense just written down, for a moment (M2, 2026-12-23).
private struct LandedGlow: ViewModifier {
    let id: PersistentIdentifier
    let model: HomeModel

    func body(content: Content) -> some View {
        let isLit = model.landed == id
        content.background {
            RoundedRectangle(cornerRadius: Theme.Radius.chip)
                .fill(Theme.brass)
                .opacity(isLit ? Theme.Opacity.landed : Theme.Opacity.hidden)
                .padding(.horizontal, -Theme.Space.s)
                .animation(isLit ? Theme.Motion.landedIn : Theme.Motion.landedOut, value: isLit)
                .accessibilityHidden(true)
        }
    }
}

/// The top of the ticket: the hero, the overspend plan, the carousel, the Wallet line and the
/// filter in use; or, while searching, how many it found.
private struct HomeHeader: View {
    /// All of it, or its half in one of the two columns: the month, or what goes over the list.
    enum Part { case whole, month, list }
    let part: Part
    let month: HomeMonth
    /// How many the search found; `nil` when not searching.
    let searchCount: Int?
    /// What they add up to.
    let searchTotal: String?
    let storeIsEmpty: Bool
    let viewed: Date
    let now: Date
    let isCurrent: Bool
    let currency: String
    let note: String?
    let style: WhereItGoesStyle
    /// The day the list is narrowed to, and the one picked in the calendar: one to come only opens
    /// its charges.
    let selectedDay: Int?
    let pickedDay: Int?
    let selectedCategory: CategoryShare?
    let charges: MonthCharges
    let isFuture: Bool
    let showsCapture: Bool
    let health: CaptureHealth
    let pending: [PendingPayment]
    let backupWarning: String?
    let placeWarning: String?
    let entrance: Entrance
    let model: HomeModel
    let actions: HomeActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A sideways swipe anywhere at the top of the screen (the figure, the boleto, its line, the
    /// calendar, the Wallet line): the calendar (to the left) or back (owner, 2026-10-30, a third
    /// time: hard to hit). UIKit's sideways pan, alongside the carousel's own scroll and the
    /// buttons under it; up and down is still the screen's scroll.
    /// The pages follow the finger and glide on when it lets go (`CarouselMotion`).
    private var pageSwipe: SidewaysPan {
        SidewaysPan(ratio: Theme.Size.pageSwipeRatio, alongside: true, holdsScroll: true, isEnabled: part != .list && !isFuture, changed: { dx in
            // Holding the boleto and sliding reads its days: not a page turn.
            if model.scrubbing { model.swipeBlocked = true }
            guard !model.swipeBlocked else { return }
            model.carousel.drag = dx
        }) { dx, velocity in
            defer { model.swipeBlocked = false }
            guard !model.swipeBlocked, !model.scrubbing else {
                model.carousel.go(to: model.carousel.page, reduceMotion: reduceMotion)
                return
            }
            model.carousel.release(dx, velocity: velocity, reduceMotion: reduceMotion)
        }
    }

    /// "$846": whole money in the month's currency, for the barcode's figures.
    private func wholeMoney(_ amount: Decimal) -> String {
        let total = month.summary.primary
        if let iso = total.isoCode {
            return amount.formatted(currencyStyle(iso).precision(.fractionLength(0)))
        }
        return total.label + amount.formatted(.number.precision(.fractionLength(0)))
    }

    /// The figure, the carousel and the notices: not over a search's results, but still on the left
    /// of them in two columns.
    private var showsMonth: Bool { part == .month || (part == .whole && searchCount == nil) }
    /// The day or category picked, or that there is nothing: over the list.
    private var showsListTop: Bool { part != .month && searchCount == nil }

    /// Whether `BudgetPage` has anything to draw.
    private var showsPanel: Bool {
        month.pace == nil || (!month.shares.isEmpty && style != .hidden) || note != nil
    }

    var body: some View {
        let summary = month.summary
        let pace = month.pace
        // Inside a stack with no spacing, as the lines were before: the layout is the same.
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            if let searchCount, part != .month {
                SearchHeaderRow(count: searchCount, total: searchTotal) { model.searchText = $0 }
                    .ticketRow(bottom: Theme.Space.s)
            }
            if isFuture {
                if showsMonth { comingMonth }
                if part == .list, searchCount == nil { chargesList.ticketRow(bottom: Theme.Space.xl) }
            } else {
            if showsMonth, !(storeIsEmpty && pace == nil) {
                // With nothing spent and no budget, a giant «$0.00» says nothing: the empty
                // ticket below asks for the first step instead.
                // The ticket's head: the date, and the folio on the same line (owner, 2026-10-29).
                // A section's distance from what follows: the head is the ticket's, not the figure's.
                ReceiptHead(date: isCurrent ? now : viewed, isCurrent: isCurrent, payments: month.code.payments)
                    .ticketRow(bottom: Theme.Space.xxl)
                HeroTotal(summary: summary, viewed: viewed, now: now, isCurrentMonth: isCurrent,
                          pace: pace, wholeMoney: wholeMoney, entrance: entrance)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The boleto follows close (owner, 2026-10-30: «mira el espacio»); the carousel adds
                    // its own room to swipe on.
                    .ticketRow(bottom: Theme.Space.s)

                if let code = month.currencySwitch {
                    CurrencySuggestionRow(code: code) { actions.setPrimary(code) }
                        .ticketRow(bottom: Theme.Space.xl)
                }
            }
            // Under the figure, the carousel in every view (owner, 2026-10-30): on the left the
            // boleto, on the right the calendar, the tabs under both, and then «En qué se va» in
            // Lista or Mosaico. A budget with nothing written down yet has it too, empty: its days
            // to come hollow, today outlined, the same as any other day (owner, 2026-11-11).
            // Never while searching, the store empty or not (2026-11-18: an empty store with a
            // budget kept it under the search's results).
            if showsMonth, !storeIsEmpty || pace != nil {
                MonthCarousel(
                    calendarModel: month.calendar,
                    viewed: viewed,
                    overDays: month.code.overDays,
                    selectedDay: pickedDay,
                    onSelectDay: actions.selectDay,
                    charges: charges.byDay,
                    openCharge: actions.openCharge,
                    onOpened: { model.openedDay = OpenedPlace($0) },
                    spent: summary.primary,
                    pace: pace,
                    isCurrentMonth: isCurrent,
                    outside: summary.outside,
                    currency: currency,
                    wholeMoney: wholeMoney,
                    showsSum: Bindable(model).showsSum,
                    motion: model.carousel
                ) {
                    MonthCodeView(code: month.code, selectedDay: selectedDay, onSelectDay: actions.selectDay,
                                  onScrubbing: { model.scrubbing = $0 }, wholeMoney: wholeMoney,
                                  month: viewed, entrance: entrance)
                }
                // Edge to edge: each page keeps its own margin, so a swipe shows a gap
                // between them instead of two pages touching.
                .ticketRow(horizontal: Theme.Space.none)
                // On the open Duo they go over the list, on the other side of the fold.
                if part == .whole { foldingCharges }
                if showsPanel {
                    BudgetPage(spent: summary.primary, pace: pace, isCurrentMonth: isCurrent,
                               shares: month.shares, returned: month.returned, note: note, style: style,
                               selectedCategory: selectedCategory, onSelectCategory: actions.selectCategory,
                               onSetBudget: actions.setBudget, showsAll: Bindable(model).showsAllShares,
                               month: viewed)
                        .padding(.top, Theme.Space.xxl)
                        .ticketRow()
                }
            }
            // Payments the capture couldn't write down: said with or without expenses, above the
            // empty ticket too (the first payment may be the one that didn't read; 2026-11-11).
            if showsMonth, !pending.isEmpty {
                PendingPaymentsPanel(pending: pending, log: actions.logPending, discard: actions.discardPending,
                                     discardAll: actions.discardAllPending, openGuide: actions.openGuideFromWarning)
                    .ticketRow()
            }
            // While searching, only the results: with nothing in the store the empty ticket said
            // «Tu mes empieza aquí» under «Sin resultados» (2026-11-18).
            if showsMonth, storeIsEmpty {
                // A day picked on the empty calendar says so, and how to let it go (2026-11-18).
                filters
                // «Avisar si no llegan pagos» off: the empty screen stops asking to connect Wallet
                // too, as Ajustes says (2026-10-29).
                let wallet: WalletCard? = showsCapture ? WalletCard(health, pending: !pending.isEmpty) : nil
                EmptyTicket(code: pace == nil ? month.code : nil, day: now, wallet: wallet,
                            onAdd: actions.add, onBudget: actions.setBudget, onSetup: actions.setup,
                            onIgnoreWallet: actions.ignoreWallet)
                    .ticketRow()
            } else if showsMonth {
                // Only when something is wrong, or the first payment just came (H8, 2026-12-22): a
                // line every day to say that all is well was one more to read. The last payment is
                // still in «Conectar Wallet». Between the carousel and the list, not under «Hoy»:
                // it is about the capture, not about today's expenses (owner, 2026-10-21).
                // With payments pending, «Wallet sin conectar» or «sin pagos» would contradict the
                // notice above, which already leads to the guide.
                if showsCapture, pending.isEmpty, CaptureHealthRow.shows(health) {
                    CaptureHealthRow(health: health, openGuide: actions.openGuideFromWarning,
                                     ignoreWallet: actions.ignoreWallet)
                        .ticketRow()
                }
                if let backupWarning {
                    BackupWarningRow(text: backupWarning, open: actions.openSettings)
                        .ticketRow()
                }
                if let placeWarning {
                    BackupWarningRow(text: placeWarning, identifier: "aviso-lugar", open: actions.openSettings)
                        .ticketRow()
                }
            }
            if part == .list, searchCount == nil, !storeIsEmpty { foldingCharges }
            if showsListTop, !storeIsEmpty {
                filters
                if !month.hasExpenses {
                    emptyLine("Sin gastos este mes")
                } else if selectedDay != nil, month.shownCount == 0 {
                    // A day with nothing in it left a blank under its filter (2026-11-18).
                    emptyLine("Sin gastos este día")
                }
            }
            }
        }
        // The whole top of the screen turns the carousel's page with a sideways swipe.
        .contentShape(Rectangle())
        // Not over the list's own column on the open Duo: it turned the page across the fold.
        .gesture(pageSwipe)
    }

    private var setApart: String? {
        guard isCurrent, let pace = month.pace, pace.reserved > 0 else { return nil }
        return String(localized: "Ya se apartaron \(wholeMoney(pace.reserved)) para cobros.")
    }

    private var chargesList: some View {
        UpcomingCharges(charges: charges, currency: currency, month: viewed, isPast: !isCurrent && !isFuture,
                        isFuture: isFuture, setApart: setApart, showsAll: Bindable(model).showsAllCharges, open: actions.openCharge)
    }

    /// «Cobros que vienen», only with the calendar: it comes and goes with its page.
    private var foldingCharges: some View {
        chargesList
            .padding(.top, part == .list ? Theme.Space.none : Theme.Space.xl)
            .padding(.bottom, part == .list ? Theme.Space.xl : Theme.Space.none)
            .modifier(FoldsWithCalendar(motion: model.carousel))
            .ticketRow()
    }

    /// A month to come: what will be charged and its calendar, always in view.
    @ViewBuilder private var comingMonth: some View {
        ReceiptHead(date: viewed, isCurrent: false, payments: 0)
            .ticketRow(bottom: Theme.Space.xxl)
        ComingHero(charges: charges, month: viewed, now: now, currency: currency)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ticketRow(bottom: Theme.Space.xl)
        CalendarPage(model: month.calendar, month: viewed, selectedDay: pickedDay, onSelectDay: actions.selectDay,
                     charges: charges.byDay, openCharge: actions.openCharge,
                     onOpened: { model.openedDay = OpenedPlace($0) }, currency: currency)
            .ticketRow(bottom: Theme.Space.xl)
        if part == .whole { chargesList.ticketRow(bottom: Theme.Space.xl) }
    }

    /// The day or the category picked, over the list.
    @ViewBuilder private var filters: some View {
        if let day = selectedDay {
            FilterRow(title: String(localized: "Día \(day)"), note: refundNote(day), count: month.shownCount, total: month.shownTotal,
                      clear: actions.clearDay)
                .ticketRow()
        }
        if let line = selectedCategory {
            FilterRow(title: Self.filterName(line),
                      count: month.shownCount, total: month.shownTotal, clear: actions.clearCategory)
                .ticketRow()
        }
    }

    /// A day more came back than went out: outlined in the calendar, and said here (G1, 2026-12-23).
    private func refundNote(_ day: Int) -> String? {
        month.calendar.isRefund(day) ? String(localized: "Devolución") : nil
    }

    /// The picked category's name: its own, or «Otras», «Sin categoría».
    private static func filterName(_ line: CategoryShare) -> String {
        if line.isRest { return String(localized: "Otras") }
        return line.category.map { CategoryStyle.shown($0) } ?? String(localized: "Sin categoría")
    }

    private func emptyLine(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .ticketCaption()
            .frame(maxWidth: .infinity, minHeight: Theme.Size.tallRow, alignment: .leading)
            .overlay(alignment: .top) { Perforation() }
            .ticketRow()
    }
}

/// The days below: the month's (or the search's) expenses, day by day. Lazy: only the rows on
/// screen are built.
private struct HomeLedger: View {
    let groups: [DayGroup]
    let primaryCurrency: String
    let now: Date
    let catalog: CategoryCatalog
    let model: HomeModel
    let actions: HomeActions

    var body: some View {
        LazyVStack(alignment: .leading, spacing: Theme.Space.none) {
            ForEach(groups) { group in
                // A thin line where a new day starts: «Hoy · 19 oct», «Ayer», «vie 17 oct».
                DayDivider(group: group, primaryCurrency: primaryCurrency, now: now)
                    .ticketRow()
                ForEach(group.items) { expense in
                    // The divider already draws the line above a day's first row.
                    LedgerRow(expense: expense, primaryCurrency: primaryCurrency, catalog: catalog,
                              perforated: expense.id != group.items.first?.id)
                        // A tap, not a Button: a button also fires when a swipe lets go
                        // on it, and a tap gives up as soon as the finger moves. While
                        // a row is open, a tap on another only closes it, as in a list.
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if model.openRow != nil { model.openRow = nil } else { actions.edit(expense) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .modifier(LandedGlow(id: expense.persistentModelID, model: model))
                        .ticketRow()
                    .swipeToDelete(id: expense.persistentModelID, openRow: Bindable(model).openRow) {
                        actions.askDelete(expense)
                    }
                    .contextMenu {
                        // One touch, without opening the sheet. The first time it is
                        // «Me lo reembolsan»; after that, the reason it had before.
                        if expense.maybeRepeated == true {
                            Button("No es repetida", systemImage: "checkmark.circle") {
                                actions.change(expense) { $0.maybeRepeated = nil }
                            }
                        }
                        if expense.isUncounted {
                            Button("Sí cuenta", systemImage: "checkmark.circle") {
                                actions.change(expense) { $0.markCounted() }
                            }
                        } else {
                            Button("No cuenta", systemImage: "nosign") {
                                actions.change(expense) { $0.markUncounted($0.reason ?? .reimbursed) }
                            }
                        }
                        Menu {
                            ForEach(catalog.choices(for: expense), id: \.self) { name in
                                Button {
                                    actions.setCategory(name, expense)
                                } label: {
                                    let shown = CategoryStyle.shown(name)
                                    if expense.category == name {
                                        Label(shown, systemImage: "checkmark")
                                    } else {
                                        Text(shown)
                                    }
                                }
                            }
                        } label: {
                            Label("Categoría", systemImage: "tag")
                        }
                        Button("Anotar otra vez", systemImage: "arrow.counterclockwise") {
                            actions.logAgain(expense)
                        }
                        Button("Borrar gasto", systemImage: "trash", role: .destructive) {
                            actions.askDelete(expense)
                        }
                    }
                    // The menu's one-touch changes in VoiceOver's actions too: it doesn't reach
                    // a long press (2026-11-19). The category is in the sheet a tap opens.
                    .accessibilityActions { voiceOverActions(expense) }
                    // Deleted, it goes at once: a row fading out would still be reading an expense
                    // that no longer exists. The ones under it close up.
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
            }
        }
        .scrollTargetLayout()
        // Moves as one sheet when what is over it grows or shrinks (`movesAsOne`).
        .movesAsOne()
    }

    /// The row menu's quick changes, as VoiceOver actions. Apart: in the chain above it was one
    /// more closure for the CI's older type-checker.
    @ViewBuilder private func voiceOverActions(_ expense: Expense) -> some View {
        if expense.maybeRepeated == true {
            Button("No es repetida") { actions.change(expense) { $0.maybeRepeated = nil } }
        }
        if expense.isUncounted {
            Button("Sí cuenta") { actions.change(expense) { $0.markCounted() } }
        } else {
            Button("No cuenta") { actions.change(expense) { $0.markUncounted($0.reason ?? .reimbursed) } }
        }
        Button("Anotar otra vez") { actions.logAgain(expense) }
    }
}

/// Most of this month's payments are in another currency than the one the month adds up in:
/// one tap to add up in theirs.
private struct CurrencySuggestionRow: View {
    let code: String
    let apply: () -> Void

    var body: some View {
        // With large text the button goes under the sentence instead of squeezing it.
        AdaptiveStack(spacing: Theme.Space.m, stackedSpacing: Theme.Space.s) {
            NoteText("La mayoría de tus pagos de este mes son en \(CurrencyPreference.spoken(code)).")
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: apply) {
                Text("Sumar en \(CurrencyPreference.spoken(code))")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
                .font(.ticket(.label))
                .foregroundStyle(Theme.onBrass)
                .ticketProminent()
                .frame(minHeight: Theme.Size.tapTarget) // ds-allow: botón prominente del sistema; su cápsula es el área de toque
                .accessibilityIdentifier("sumar-en-moneda")
        }
        .padding(.horizontal, Theme.Space.ml)
        .padding(.vertical, Theme.Space.xs)
        .ticketOutline()
    }
}

/// «Pagos y categorías», and pushing what changes there to iCloud like the budget.
private struct CatalogsSheet: ViewModifier {
    @Binding var isPresented: Bool
    @AppStorage(UserCatalog.sourcesKey) private var sources = ""
    @AppStorage(UserCatalog.defaultSourceKey) private var defaultSource = ""
    @AppStorage(UserCatalog.categoriesKey) private var categories = ""
    @AppStorage(UserCatalog.hiddenCategoriesKey) private var hidden = ""

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented) { CatalogSettingsView() }
            .onChange(of: sources) { _, value in push(value, UserCatalog.sourcesKey) }
            .onChange(of: defaultSource) { _, value in push(value, UserCatalog.defaultSourceKey) }
            .onChange(of: hidden) { _, value in push(value, UserCatalog.hiddenCategoriesKey) }
            .onChange(of: categories) { _, value in
                push(value, UserCatalog.categoriesKey)
                CentavoShortcuts.updateAppShortcutParameters()
            }
    }

    private func push(_ value: String, _ key: String) {
        if Store.syncsBudget { BudgetSync.push(value, for: key) }
    }
}

/// The search: a button in the top bar that opens into a field.
///
/// The words reach the list (`settle`) once typing pauses (`HomeModel.searchPause`), so a
/// search over every month runs once per word and not once per letter; clearing it is at once.
/// Each letter redraws only this modifier, not the screen.
private struct TopSearch: ViewModifier {
    @Binding var text: String
    @Binding var isOpen: Bool
    let settle: (String) -> Void
    /// The list already shows results and not the month.
    @State private var hasSearched = false
    private let prompt = String(localized: "Comercio, mes o monto…")
    /// What the suggestion writes in the field; `ExpenseSearch` reads it in either language.
    private static let uncounted = String(localized: "No cuentan")

    func body(content: Content) -> some View {
        // Until the first word reaches the list, too: «Hoy» showed for an instant between the
        // first letter and its results (2026-12-23).
        let isEmpty = isOpen && (text.isEmpty || !hasSearched)
        content
            .accessibilityHidden(isEmpty)
            .searchable(text: $text, isPresented: $isOpen, prompt: prompt)
            // Its own page and not `searchSuggestions`: the system drew those on pure black, in
            // its own type, as if the search opened another app (2026-12-23).
            .overlay { if isEmpty { SearchStart(uncounted: Self.uncounted) { text = Self.uncounted } } }
            .searchToolbarBehavior(.minimize)
            .task(id: text) {
                let typed = text
                if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
                    try? await Task.sleep(for: HomeModel.searchPause)
                    guard !Task.isCancelled else { return }
                }
                settle(typed)
                hasSearched = !typed.trimmingCharacters(in: .whitespaces).isEmpty
            }
    }
}

/// The search just opened, nothing written yet: one tap to every expense left out of the budget,
/// every month, to check they are the right ones (owner, 2026-11-22).
private struct SearchStart: View {
    let uncounted: String
    let search: () -> Void

    var body: some View {
        ScrollView {
            Button(action: search) {
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: "nosign")
                        .foregroundStyle(Theme.brass)
                        .accessibilityHidden(true)
                    Text(uncounted)
                        .foregroundStyle(Theme.ink)
                }
                .font(.ticket(.body))
                .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.m)
            .accessibilityIdentifier("buscar-no-cuentan")
        }
        .background { Theme.background.ignoresSafeArea() }
    }
}

/// iCloud's settings arriving (`NSUbiquitousKeyValueStore`), and the notice that the welcome
/// closed because of them (2026-11-18). Apart from `body`: the CI's compiler is slow with it.
private struct SetupArrival: ViewModifier {
    @Binding var noticeShown: Bool
    let arrived: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(
                for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
                .receive(on: DispatchQueue.main)) { _ in arrived() }
            .alert("Tu configuración llegó de iCloud", isPresented: $noticeShown) {
                Button("Listo", role: .cancel) {}
            } message: {
                Text("Tus gastos pueden tardar unos minutos en llegar.")
            }
    }
}

/// After the main currency changes: the budget stays the same number, so offer to fix it; and
/// the fixed expenses left in the old currency are no longer set apart from it (2026-11-18).
private struct BudgetCurrencyCheck: ViewModifier {
    @Binding var isPresented: Bool
    let currency: String
    /// How many fixed expenses are in `previous`, the currency it was.
    let fixedLeft: Int
    let previous: String
    let onReview: () -> Void
    let onFixed: () -> Void

    /// Whole sentences for the catalog: the budget alone, or with the fixed expenses left behind.
    private var message: String {
        let now = CurrencyPreference.spoken(currency)
        let old = CurrencyPreference.spoken(previous)
        let count = fixedLeft
        if count == 1 {
            return String(localized: "Sigue siendo el mismo número, ahora en \(now). Tu cobro sigue en \(old) y ya no se aparta de lo que puedes gastar.")
        }
        if count > 1 {
            return String(localized: "Sigue siendo el mismo número, ahora en \(now). Tus \(count) cobros siguen en \(old) y ya no se apartan de lo que puedes gastar.")
        }
        return String(localized: "Sigue siendo el mismo número, ahora en \(now).")
    }

    func body(content: Content) -> some View {
        content.alert("¿Y tu presupuesto?", isPresented: $isPresented) {
            Button("Cambiarlo", action: onReview)
            if fixedLeft > 0 { Button("Ver cobros", action: onFixed) }
            Button("Así está bien", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

/// A soft tap when an expense lands. (The warning the moment the budget is blown is in
/// `HomeContent`, which works the budget out.)
private struct Feedback: ViewModifier {
    let expenseCount: Int
    /// The latest expense's date. Only one dated just now is a payment that just landed;
    /// an import, an undo, a fixed expense's copy or one arriving from iCloud is older.
    let newest: Date?

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.success, trigger: expenseCount) { old, new in
                // From 0 is the first count at launch, not a payment landing now.
                old > 0 && new > old && (newest.map { AppClock.now.timeIntervalSince($0) < 120 } ?? false)
            }
    }
}

/// The backup's line in «Hoy» (`DailyBackup.warning`), read again as time passes and when
/// Ajustes closes. Pulled out of `body`: the CI's compiler gave up type-checking it all.
private struct BackupWatch: ViewModifier {
    @Binding var warning: String?
    let now: Date
    let settingsShown: Bool

    func body(content: Content) -> some View {
        content
            // Off the main thread: it reads the keychain and asks iCloud about the newest file.
            .task(id: now) { warning = await Task.detached { DailyBackup.warning(now: now) }.value }
            .onChange(of: settingsShown) { _, shown in if !shown { warning = DailyBackup.warning() } }
    }
}

/// A change made in «Hoy» that couldn't be saved, said out loud.
private struct SaveProblemAlert: ViewModifier {
    @Binding var problem: SaveProblem?

    func body(content: Content) -> some View {
        content.problemAlert(problem: $problem)
    }
}

/// The sheet of a new expense, filled with a pending payment when «Anotar» opened it.
private struct NewExpenseSheet: View {
    @Binding var pending: PendingPayment?
    let initialDate: Date?
    let primaryCurrency: String
    let saved: (PendingPayment.ID) -> Void
    let landed: (PersistentIdentifier) -> Void

    var body: some View {
        let payment = pending
        ExpenseEditorView(expense: nil, initialDate: initialDate,
                          prefill: payment?.prefill(primary: primaryCurrency),
                          onSave: { id in
                              landed(id)
                              if let payment { saved(payment.id) }
                          },
                          keepsDraft: payment == nil)
    }
}

/// Every save, here or brought by iCloud, moves `HomeModel.revision`: the month's numbers and a
/// search on screen are worked out again (an edit can change a figure, or make an expense match
/// the search or stop matching).
private struct RefreshesOnSave: ViewModifier {
    let model: HomeModel

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in model.storeSaved() }
            // Posted off the main thread.
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: DispatchQueue.main)) { _ in
                Task { @MainActor in model.storeSaved() }
            }
    }
}

/// Counts the expenses again whenever the store saves, a payment lands or the oldest one goes:
/// a count asked of the store, instead of every expense loaded to count them.
private struct CountsStore: ViewModifier {
    let newest: PersistentIdentifier?
    let oldest: PersistentIdentifier?
    let recount: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in recount() }
            // What iCloud brought in the background (it doesn't post `didSave` here).
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: DispatchQueue.main)) { _ in
                Task { @MainActor in recount() }
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { recount() } }
            .onChange(of: newest, initial: true) { recount() }
            .onChange(of: oldest) { recount() }
    }
}

/// Keeps "now" fresh (coming back, midnight, a time-zone change) and logs the fixed expenses
/// whose day came while the app was closed.
private struct KeepsTime: ViewModifier {
    @Binding var now: Date
    /// A past month on screen stays on screen when the month turns (2026-11-18): at midnight on
    /// the 1st, or coming back in another month, September stayed «one month back» and became
    /// October under the person's eyes.
    @Binding var monthOffset: Int
    let context: ModelContext
    @Environment(\.scenePhase) private var scenePhase

    /// The next fixed expense still to come (a running one's next charge, or a plan's first).
    private func nextCharge() -> Date? {
        let originals = (try? context.fetch(HomeModel.originals)) ?? []
        let items = FixedOutlook.items(originals: originals, plans: FixedPlan.saved, now: now)
        return FixedWake.next(items.map(\.next), after: now)
    }

    /// The new «now», and the offset moved in the same update, so the month never flickers.
    private func advance() {
        let new = AppClock.now
        monthOffset = ViewedMonth.offset(monthOffset, from: now, to: new)
        now = new
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { advance() }
                // A budget or a fixed expense changed in «Más» also changes the widgets.
                if phase == .background { WidgetBridge.refresh() }
            }
            .task(id: now) {
                // Captures from before «$» was saved as its currency, pinned once (2026-11-02).
                _ = try? ExpenseRecorder.pinBareDollars(in: context)
                _ = try? RecurringExpenses.logDue(in: context, now: now)
                _ = try? ExpenseRecorder.repairBankMerchants(in: context)
                WidgetBridge.refresh()
                await ExpenseEditorView.takeCategoryOrder(from: context.container)
                // With the app left open, nothing moved «now» when a fixed expense came due (rent
                // at 9:00): it wasn't logged and «Hoy puedes gastar» still set it apart until the
                // app was closed and opened (2026-11-18). Wakes right after the next one; a new
                // «now» before then (coming back, midnight) cancels this and works it out again.
                guard let wake = nextCharge() else { return }
                try? await Task.sleep(for: .seconds(wake.timeIntervalSince(now) + FixedWake.margin))
                guard !Task.isCancelled else { return }
                advance()
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.significantTimeChangeNotification)) { _ in
                advance()
            }
    }
}

/// When «Hoy» wakes by itself to log a fixed expense whose moment came with the app open.
enum FixedWake {
    /// After the charge's own moment, so `logDue` (which logs what is due by «now») takes it.
    static let margin: TimeInterval = 1

    /// The soonest of `dates` still to come after `now`; `nil` with none.
    static func next(_ dates: [Date?], after now: Date) -> Date? {
        dates.compactMap { $0 }.filter { $0 > now }.min()
    }
}

/// Which offset keeps a past month on screen when «now» moves to another month.
enum ViewedMonth {
    /// This month (0) follows «now»; another one stays the same month: a past one never past this
    /// one, one to come until it is this one.
    static func offset(_ offset: Int, from old: Date, to new: Date, calendar: Calendar = .current) -> Int {
        guard offset != 0 else { return offset }
        let from = MonthNavigator.bounds(of: old, calendar: calendar).start
        let to = MonthNavigator.bounds(of: new, calendar: calendar).start
        let months = calendar.dateComponents([.month], from: from, to: to).month ?? 0
        return offset < 0 ? min(offset - months, 0) : max(offset - months, 0)
    }
}

private extension ExpenseListView {
    // Pulled out of `body`: the CI's compiler gave up type-checking it all in one expression.
    /// Every change made here is saved right then, not left to autosave; if it fails, it's said.
    /// `retry` does the whole change again (the rollback undid it), from «Intentar otra vez».
    @discardableResult
    func persist(after expense: Expense? = nil, gone: PairedSave.Row? = nil, settle: @MainActor () -> Void = {},
                 retry: @escaping @MainActor () -> Void) -> Bool {
        do {
            try PairedSave.save(context, after: expense, gone: gone, settle: settle)
            return true
        } catch {
            context.rollback()
            saveProblem = SaveProblem(title: "No se guardó el cambio", detail: SaveProblem.unchangedPersisting,
                                      retry: retry)
            return false
        }
    }

    /// A change made from a row's menu, saved right then.
    func applyChange(_ edit: @escaping (Expense) -> Void, to expense: Expense) {
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            let said = RecurringExpenses.words(expense)
            edit(expense)
            // As from its sheet: «No cuenta» on the row of a charge was undone by the other iPhone's.
            guard persist(settle: { RecurringExpenses.answer(changed: expense, was: said) }, retry: { applyChange(edit, to: expense) }) else { return }
            if said != RecurringExpenses.words(expense) { RecurringExpenses.keep(changed: expense, from: expense.date) }
        }
    }

    var importAlertShown: Binding<Bool> {
        Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })
    }

    /// The sheet of a new expense is gone: the numbers move now, where they are seen (M2).
    private func sheetGone() {
        resolvingPending = nil
        model.releaseNumbers(reduceMotion: reduceMotion)
    }

    /// «Anotar» on a pending payment: the sheet of a new expense, filled with what was read.
    /// The payment stays pending until that sheet saves; «Cancelar» leaves it there.
    private func logPending(_ payment: PendingPayment) {
        resolvingPending = payment
        adding = true
    }

    /// Written down or discarded: off the list, and off the screen without waiting to be told.
    private func removePending(_ id: UUID) {
        UnreadNotice.remove(id)
        reloadPending()
    }

    /// The list as it is kept now.
    private func reloadPending() {
        let stored = UserDefaults.standard.string(forKey: UnreadNotice.listKey) ?? ""
        guard stored != pendingStored else { return }
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) { pendingStored = stored }
    }

    /// Something is already up over «Hoy»: a cover, a sheet, an alert or the file picker.
    private var presentsSomething: Bool {
        let covers = showingOnboarding || showingTutorial
        let sheets = adding || editing != nil || showingSettings || showingSetup || showingBudget
            || showingFixed || showingCatalogs || importing || pendingDelete != nil || subscriptionRoute != nil || showingNews
        let alerts = importMessage != nil || pendingImport != nil || importTooSoon || saveProblem != nil || currencyChanged
            || showingICloudNotice
        return covers || sheets || alerts
    }

    /// What is new waits: the welcome may come, or a payment is waiting to be written down.
    private var newsWaits: Bool {
        welcomeHides || !welcomeDecided || !UnreadNotice.pending(stored: pendingStored, now: now).isEmpty
    }

    /// «Pruébalo»: the real thing, ready to start. It writes nothing down by itself.
    private func openNews(_ place: NewsPlace) {
        switch place {
        case .charges: showingFixed = true
        case .notice:
            // The switch is in each charge: the first one there is, or a new one still to write.
            noticeIsAsked = true
            subscriptionRoute = NewsCharges.first(in: context, now: now) ?? .add
        case .budget: showingBudget = true
        case .categories: showingCatalogs = true
        case .expense: adding = true
        case .wallet: showingSetup = true
        // With nothing written down and no budget there is no calendar yet: the budget brings it.
        case .calendar where newestRows.isEmpty && BudgetStore.amount(from: storedBudget) == nil: showingBudget = true
        case .calendar:
            // Over what was being looked for there is no calendar.
            searchOpen = false
            (model.searchText, model.query) = ("", "")
            goToMonth(0)
            model.topsAsked += 1
            Task {
                // At the top first, and only then to the calendar: with both at once, iOS 26 kept the place
                // of the rows below while the calendar grew, and left it out of sight (2026-12-25).
                try? await Task.sleep(for: Theme.Motion.News.handoff)
                model.carousel.go(to: CarouselMotion.pageCount - 1, reduceMotion: reduceMotion)
            }
        // They open where they are read (`NewsLine`); from the sheet, the mail and the page do too.
        case .backup, .privacy, .report: break
        }
    }

    /// The widgets' «+» and «Fijar presupuesto». Only over a bare «Hoy» (2026-11-18): over
    /// another sheet SwiftUI can't show a second one, the flag stayed on and the sheet came up by
    /// itself later, once the person had closed theirs. What they had open stays as it was.
    private func openLink(_ url: URL) {
        linksOpened += 1
        // What is new gives way: whoever taps «+» or a notification came for that.
        if showingNews {
            showingNews = false
            Task { try? await Task.sleep(for: Theme.Motion.News.handoff); openLink(url) }
            return
        }
        guard url.scheme == "centavo", !presentsSomething else { return }
        switch url.host() {
        case "anotar": adding = true
        case "presupuesto": showingBudget = true
        // The notification before a charge.
        case ChargeNotices.chargeHost, ChargeNotices.listHost: subscriptionRoute = ChargeNotices.route(url, in: context)
        default: break
        }
    }

    /// Debug only: screenshots of a sheet, `-centavo-abrir catalogos|fijos|ajustes|anotar|tutorial`.
    private func openRequestedSheet() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let at = args.firstIndex(of: "-centavo-abrir"), at + 1 < args.count else { return }
        switch args[at + 1] {
        case "catalogos": showingCatalogs = true
        case "cobros", "fijos": showingFixed = true
        case "ajustes": showingSettings = true
        case "anotar": adding = true
        case "presupuesto": showingBudget = true
        case "tutorial": showingTutorial = true
        default: break
        }
        #endif
    }

    private func openAfterOnboarding() {
        let foundICloud = welcomeFoundICloud
        if foundICloud {
            welcomeFoundICloud = false
            showingICloudNotice = true
        }
        let exit = afterOnboarding
        afterOnboarding = nil
        switch exit {
        case .tutorial: showingTutorial = true
        // Ajustes › Respaldo, already asking to restore (2026-11-19). Not when iCloud brought
        // the setup meanwhile: the data is coming from there, and its notice is what shows (an
        // alert and a sheet asked at once; independent review, 2026-11-19).
        case .restore:
            guard !foundICloud else { break }
            settingsOpensRestore = true
            showingSettings = true
        case .home, .landed, nil: break
        }
    }

    /// Never chosen: settled once, from what the payments are in (pesos if none), so it cannot
    /// drift with the phone's settings.
    private func settleCurrency() {
        guard !CurrencyPreference.offered.contains(storedCurrency) else { return }
        let latest = (try? context.fetch(HomeModel.newest(100))) ?? []
        storedCurrency = CurrencySuggestion.dominant(
            markers: latest.map(\.currencyMarker),
            primary: CurrencyPreference.fallback,
            offered: CurrencyPreference.offered) ?? CurrencyPreference.fallback
    }

    /// Ajustes closed after the welcome's «Restaurar un respaldo» (2026-11-19). Restored: the
    /// welcome is done and the currency comes from the restored payments, as at launch, without
    /// waiting for the next one (the backup doesn't carry it). Not restored (Face ID, the file
    /// picker or the backup cancelled, or it failed): nothing is marked, and an app still empty
    /// shows the welcome again at the next launch.
    private func finishWelcomeRestore() {
        guard let since = welcomeRestoreSince else { return }
        welcomeRestoreSince = nil
        let restoredAt = UserDefaults.standard.object(forKey: DailyBackup.restoredKey) as? Date
        guard WelcomeRestore.counts(since: since, restoredAt: restoredAt) else { return }
        onboarded = true
        if Store.syncsBudget { BudgetSync.markOnboarded() }
        settleCurrency()
    }

    /// A second iPhone whose iCloud came late (2026-11-18): the welcome opened because iCloud had
    /// nothing yet, and the setup arrived while it was up. It goes without saving, as if iCloud
    /// had come first: filled in, it typed the rent in a second time and wrote its budget and
    /// currency over the other iPhone's. Not once the welcome saved (`onboarded`): that is this
    /// phone's own setup. The expenses may still be on their way, so only iCloud's settings count.
    private func welcomeFoundSetup() {
        guard showingOnboarding, !onboarded, Store.syncsBudget, BudgetSync.hasSetupElsewhere else { return }
        onboarded = true
        BudgetSync.markOnboarded()
        afterOnboarding = nil
        welcomeFoundICloud = true
        showingOnboarding = false
    }

    /// «Pruébalo» in «Cómo funciona»: what it asked for, once the stories are gone.
    private func openAfterTutorial() {
        guard let destination = afterTutorial else { return }
        afterTutorial = nil
        switch destination {
        case .budget: showingBudget = true
        case .settings: showingSettings = true
        }
    }

    /// Closes «Ajustes», then does what was asked from it: two sheets can't be up at once.
    private func afterSettings(_ action: @escaping () -> Void) {
        showingSettings = false
        Task { try? await Task.sleep(for: .milliseconds(450)); if !presentsSomething { action() } }
    }

    /// A category picked from the long press: a choice, remembered for the place, as in the sheet.
    private func setCategory(_ name: String, of expense: Expense) {
        let picked = expense.category == name ? nil : name
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            let said = RecurringExpenses.words(expense)
            expense.categorySource = picked == nil ? Expense.clearedCategory : nil
            expense.category = picked
            UserCatalog.learnCategory(picked, for: expense.merchant)
            guard persist(settle: { RecurringExpenses.answer(changed: expense, was: said) }, retry: { setCategory(name, of: expense) }) else { return }
            if said != RecurringExpenses.words(expense) { RecurringExpenses.keep(changed: expense, from: expense.date) }
        }
    }

    /// The same expense again, now: the coffee of every morning without opening the sheet.
    /// `elsewhere`: a past month or a search is on screen, so the copy (dated today) doesn't show
    /// up where the person is looking.
    private func logAgain(_ expense: Expense, elsewhere: Bool) {
        let copy = Expense(amount: expense.amount, currencyMarker: expense.currencyMarker,
                           merchant: expense.merchant, card: expense.card, date: AppClock.now,
                           category: expense.category)
        copy.displayName = expense.displayName
        let saved = withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            context.insert(copy)
            return persist(retry: { logAgain(expense, elsewhere: elsewhere) })
        }
        guard saved else { return }
        if !elsewhere { model.land(copy.persistentModelID) }
        // A tap in a menu is easy to make by mistake: it can be taken back (audit 2026-11-02).
        withAnimation(Theme.Motion.undo) {
            lastDeleted = nil
            lastCopy = CopiedExpense(expense: copy, name: copy.displayName ?? copy.merchant, dated: elsewhere)
        }
    }

    /// «Deshacer» on «Anotaste otra vez»: the copy goes, the original stays.
    private func undoCopy(_ copied: CopiedExpense) {
        // Already deleted another way (its row, a sync): only the bar goes.
        guard copied.expense.modelContext != nil, !copied.expense.isDeleted else {
            withAnimation(Theme.Motion.undo) { lastCopy = nil }
            return
        }
        let saved = withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            context.delete(copied.expense)
            return persist(retry: { undoCopy(copied) })
        }
        guard saved else { return }
        countStore()
        model.storeSaved()
        withAnimation(Theme.Motion.undo) { lastCopy = nil }
    }

    @ViewBuilder var undoOverlay: some View {
        if let copied = lastCopy {
            UndoBar(text: copied.text, identifier: "deshacer-copia") { undoCopy(copied) }
                .modifier(UndoBarPlacement(id: copied.id, spoken: copied.spoken,
                                           reduceMotion: reduceMotion, isCovered: presentsSomething, fold: newestRows.isEmpty ? nil : fold) {
                    if lastCopy?.id == copied.id { lastCopy = nil }
                })
        } else if let deleted = lastDeleted {
            let name = deleted.displayName ?? deleted.merchant
            UndoBar(text: String(localized: "Borraste \(name)")) {
                // Once: the bar can still be touched while it leaves.
                if lastDeleted?.id == deleted.id { restore(deleted) }
            }
                .modifier(UndoBarPlacement(id: deleted.id,
                                           spoken: String(localized: "Borraste \(name). Puedes deshacerlo."),
                                           reduceMotion: reduceMotion, isCovered: presentsSomething, fold: newestRows.isEmpty ? nil : fold) {
                    if lastDeleted?.id == deleted.id { lastDeleted = nil }
                })
        }
    }

    func delete(_ picked: Expense) {
        let taken = RecurringExpenses.Deletion(picked, in: context), expense = taken.expense
        let snapshot = DeletedExpense(expense, charge: RepeatSwitch.onlyPaid(by: expense, in: context))
        // Deleting a past month's last expense leaves that month on screen, empty, instead of
        // jumping to this one under «Deshacer» (2026-11-18).
        let viewed = viewedMonth(shownOffset)
        if shownOffset < 0, MonthNavigator.isSameMonth(expense.date, as: viewed) { keptMonth = viewed }
        // The row goes and the ones under it close up; without it they jumped (2026-12-23).
        let saved = withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            let gone = PairedSave.Row(expense)
            context.delete(expense)
            return persist(gone: gone, settle: {
                if let charge = snapshot.charge { SubscriptionBook.remove(charge.id) }
                taken.settle()
            },
                           retry: { delete(picked) })
        }
        guard saved else { return }
        countStore()
        // A search on screen is asked again, without the deleted expense.
        model.storeSaved()
        withAnimation(Theme.Motion.undo) {
            lastCopy = nil
            lastDeleted = snapshot
        }
    }

    func restore(_ deleted: DeletedExpense) {
        guard let expense = deleted.make() else { return }
        let saved = withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            context.insert(expense)
            return persist(after: expense, settle: {
                if let charge = deleted.charge { SubscriptionBook.restore(charge) }
                RecurringExpenses.answer(RecurringExpenses.chargeID(expense), row: expense.fixedID, gone: false)
                RecurringExpenses.answer(original: expense, gone: false)
            },
                           retry: { restore(deleted) })
        }
        guard saved else { return }
        model.storeSaved()
        countStore()
        withAnimation(Theme.Motion.undo) { lastDeleted = nil }
    }

    /// The file is compared with what is on the phone: with half of iCloud still to come, the
    /// other half ended up twice. Asked first, as before restoring a backup (2026-12-24).
    private func startImport() {
        if CloudImport.isPending { importTooSoon = true } else { importing = true }
    }

    /// Reads the chosen file and says plainly what happened. `nil` when there's a question to
    /// answer first (`pendingImport`): rows that look like expenses already here, with another
    /// name or card. Nothing is saved until it is answered.
    func importFile(_ result: Result<URL, Error>) -> String? {
        guard case .success(let url) = result else { return String(localized: "No se pudo abrir el archivo.") }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // In whatever encoding the spreadsheet saved it: Excel's «CSV» is Windows-1252 and its
        // «Unicode» UTF-16 (2026-11-18).
        guard let data = try? Data(contentsOf: url), let text = CSVImporter.text(from: data) else {
            return String(localized: "No se pudo leer el archivo. Guárdalo como CSV UTF-8 desde Excel y vuelve a intentar.")
        }
        if let doubtful = try? ExpenseImporter.preview(text, in: context).leftOut, doubtful > 0 {
            pendingImport = PendingImport(text: text, question: .init(looksRepeated: doubtful))
            return nil
        }
        return importText(text, repeated: .leaveOut)
    }

    /// Saves what the file brings and says how many came in, were already here or were left out.
    func importText(_ text: String, repeated: ExpenseImporter.Repeated) -> String {
        do {
            return try ExpenseImporter.importCSV(text, into: context, repeated: repeated).text
        } catch CSVImporter.Failure.notOurFile {
            return String(localized: "Ese archivo no es un CSV exportado de Al día (le falta el encabezado Fecha, Comercio, Monto, Moneda).",
                          comment: "Fecha, Comercio, Monto, Moneda are the CSV's column names: keep them in Spanish")
        } catch {
            return String(localized: "No se pudo guardar lo importado. Intenta de nuevo.")
        }
    }
}

/// A CSV read and waiting for its one question (2026-11-11).
struct PendingImport: Equatable {
    var text: String
    var question: ExpenseImporter.Question
}

/// «iCloud sigue bajando tus gastos», before choosing the file.
private struct ImportTooSoonAlert: ViewModifier {
    @Binding var isPresented: Bool
    let anyway: () -> Void

    func body(content: Content) -> some View {
        content.alert("iCloud sigue bajando tus gastos", isPresented: $isPresented) {
            Button("Esperar", role: .cancel) {}
            Button("Importar de todos modos", role: .destructive) {
                // The alert is still closing: a moment before the file picker.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(Theme.Motion.Restore.afterArrival))
                    anyway()
                }
            }
        } message: {
            Text("Si importas ahora, algunos gastos pueden quedar repetidos. Con internet, espera un momento y vuelve a importar.")
        }
    }
}

/// «12 parecen repetidos… ¿Agregarlos también?»: «Solo los nuevos» is the default.
private struct ImportQuestionAlert: ViewModifier {
    @Binding var pending: PendingImport?
    let answer: (PendingImport, ExpenseImporter.Repeated) -> Void

    func body(content: Content) -> some View {
        content.alert("Importar CSV",
                      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                      presenting: pending) { asked in
            Button(ExpenseImporter.Question.onlyNew) { answer(asked, .leaveOut) }
                .keyboardShortcut(.defaultAction)
            Button(ExpenseImporter.Question.all) { answer(asked, .add) }
        } message: { asked in
            Text(asked.question.message)
        }
    }
}

extension EnvironmentValues {
    /// The main list's width, measured, for what has to be exactly as wide (see `listWidth`).
    @Entry var listWidth: CGFloat?
}

private extension View {
    /// A line of the ticket: the side margins and the space under it.
    func ticketRow(bottom: CGFloat = 0, horizontal: CGFloat = Theme.Space.screen) -> some View {
        modifier(TicketRow(bottom: bottom, horizontal: horizontal))
    }
}

private struct TicketRow: ViewModifier {
    let bottom: CGFloat
    let horizontal: CGFloat
    @Environment(\.listWidth) private var listWidth

    /// Exactly the screen's width less the margins, as a list row was: a long name can't widen
    /// the line past the screen.
    private var width: CGFloat? {
        listWidth.map { max($0 - horizontal - horizontal, Theme.Space.none) }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: width, alignment: .leading)
            .movesAsOne()
            .padding(.horizontal, horizontal)
            .padding(.bottom, bottom)
    }
}

// MARK: - Pieces

/// The head of «Hoy»'s ticket (`TicketHead`): «JUE 29 DE OCT» this month («SEP 2026» for
/// another), and at the other end «N.º 042», the month's payments.
private struct ReceiptHead: View {
    let date: Date
    let isCurrent: Bool
    let payments: Int

    private var title: String {
        if isCurrent { return TicketHead.day(date) }
        return date.formatted(.dateTime.month(.abbreviated).year().locale(Locale.current))
            .replacingOccurrences(of: ".", with: "")
    }

    /// What VoiceOver says for the folio.
    private var spoken: String {
        let count = payments
        if count == 1 { return String(localized: "1 pago este mes") }
        return String(localized: "\(count) pagos este mes")
    }

    var body: some View {
        TicketHead(title: title, number: payments, spoken: spoken,
                   titleIdentifier: "fecha-ticket", folioIdentifier: "folio")
    }
}

private struct HeroTotal: View {
    let summary: MonthSummary
    let viewed: Date
    let now: Date
    let isCurrentMonth: Bool
    let pace: BudgetPace?
    let wholeMoney: (Decimal) -> String
    /// Remembers the count-up, so it plays when the app opens and not when the row is rebuilt.
    let entrance: Entrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(summary: MonthSummary, viewed: Date, now: Date, isCurrentMonth: Bool, pace: BudgetPace?,
         wholeMoney: @escaping (Decimal) -> String, entrance: Entrance) {
        self.summary = summary
        self.viewed = viewed
        self.now = now
        self.isCurrentMonth = isCurrentMonth
        self.pace = pace
        self.wholeMoney = wholeMoney
        self.entrance = entrance
        _counted = State(initialValue: entrance.heroFigure)
    }

    /// This month, with a budget not yet blown, the figure to decide by is what can still go
    /// today; the month's total becomes the line under it.
    private var allowance: Decimal? {
        guard isCurrentMonth, let pace, !pace.isOverspent, !pace.isFixedOverBudget else { return nil }
        return pace.dailyAllowance
    }

    /// This month, within the budget, with fixed expenses that take all of it (second audit,
    /// 2026-11-02): by how much they pass it. Not «te pasaste»: nothing was overspent, even once
    /// the fixed ones are charged (independent review; `BudgetPace.isOverspent`).
    private var fixedExcess: Decimal? {
        guard isCurrentMonth, let pace, !pace.isOverspent else { return nil }
        return pace.fixedOverBudgetShown
    }

    @State private var counted: Double = 0

    /// This month, past the budget: how far past it (the hero's figure then).
    private var overage: Decimal? {
        guard isCurrentMonth, let pace, pace.isOverspent else { return nil }
        // Rounded up, like «Para cerrar el mes»: never «$0» over a few centavos.
        return pace.overspentShown
    }

    /// Today already went past its share: the figure says by how much, in red.
    private var isOverToday: Bool { (allowance ?? 0) < 0 }

    private var allowanceValue: Double { NSDecimalNumber(decimal: (allowance ?? 0).magnitude).doubleValue }

    /// The figure on its way up: whole money, like the final one.
    private var countedText: String { wholeMoney(Decimal(counted.rounded(.down))) }

    private var allowanceText: String { wholeMoney((allowance ?? 0).magnitude) }

    /// «Llevas en diciembre» this month (H6); «Gastaste en noviembre» for one that is over (E3),
    /// with its year when it is another. In words: «Total MXN al 20/12» read like a statement.
    private var caption: String {
        if isCurrentMonth {
            let month = now.formatted(.dateTime.month(.wide).locale(Locale.current))
            return String(localized: "Llevas en \(month)")
        }
        let sameYear = Calendar.current.isDate(viewed, equalTo: now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.month(.wide).locale(Locale.current)
        let month = viewed.formatted(sameYear ? style : style.year())
        return String(localized: "Gastaste en \(month)")
    }

    /// Over the figure: today still has room, or went past it.
    private var allowanceTitle: String {
        if isOverToday { return String(localized: "Te pasaste hoy") }
        return String(localized: "Hoy puedes gastar")
    }

    /// The caption and the figure, said as one sentence.
    private var spokenAllowance: String {
        let amount = allowanceText
        if isOverToday { return String(localized: "Te pasaste hoy \(amount)") }
        return String(localized: "Hoy puedes gastar \(amount)")
    }

    /// «Más USD 24.99 en otra moneda», under the month's total.
    private var othersLine: String {
        let others = othersText
        if summary.others.count > 1 { return String(localized: "Más \(others) en otras monedas") }
        return String(localized: "Más \(others) en otra moneda")
    }

    private var totalText: AttributedString {
        let formatted = formatMoney(summary.primary.amount, isoCode: summary.primary.isoCode,
                                    label: summary.primary.label)
        // Money is written the Mexican way («.») in any region, a bare marker too (2026-11-18:
        // with «,» the cents never greyed out).
        let parts = MoneyText.splitCents(formatted, decimalSeparator: ".")
        var text = AttributedString(parts.head)
        var cents = AttributedString(parts.cents)
        cents.foregroundColor = Theme.muted
        text += cents
        text += AttributedString(parts.tail)
        return text
    }

    /// What goes over the figure.
    private var title: String {
        if allowance != nil { return allowanceTitle }
        // The month went past its budget: the figure that matters now is by how much.
        if overage != nil { return String(localized: "Te pasaste del presupuesto") }
        return caption
    }

    private var figureText: AttributedString {
        if allowance != nil { return AttributedString(countedText) }
        return overage.map { AttributedString(wholeMoney($0)) } ?? totalText
    }

    private var figureTint: Color {
        if allowance != nil { return isOverToday ? Theme.danger : Theme.brass }
        return overage == nil ? Theme.ink : Theme.danger
    }

    /// The number the figure rolls from and to.
    private var figureValue: Double {
        if allowance != nil { return counted }
        return NSDecimalNumber(decimal: overage ?? summary.primary.amount).doubleValue
    }

    /// One text for whatever the figure is, so from one month to another it rolls instead of being
    /// changed for another (M1, 2026-12-23).
    private var figure: some View {
        let text = figureText
        let plain = String(text.characters)
        let identifier = allowance != nil ? "hoy-puedes-gastar" : overage != nil ? "te-pasaste" : "total-mes"
        return Text(text)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(allowance != nil ? spokenAllowance : plain)
            .heroFigure()
            .foregroundStyle(figureTint)
            .contentTransition(.numericText(value: figureValue))
            // «Hoy puedes gastar» rolls by itself (`counted`); the rest, and going from one to
            // the other, here.
            .animation(Theme.Motion.animation(Theme.Motion.month, reduceMotion: reduceMotion),
                       value: allowance != nil ? identifier : plain)
            // Counts up from zero when the screen opens, and rolls to the new figure after every
            // payment.
            .onAppear {
                guard allowance != nil else { return }
                // Starts from where it last counted to: a rebuilt row is already there.
                defer { entrance.heroFigure = allowanceValue }
                guard !reduceMotion, !entrance.arrivesDrawn else { counted = allowanceValue; return }
                withAnimation(Theme.Motion.countUp) { counted = allowanceValue }
            }
            .onChange(of: allowanceValue) { _, value in
                // A past month has none: the figure keeps where it was for coming back.
                guard allowance != nil else { return }
                entrance.heroFigure = value
                // On the same clock as the boleto, the categories and the list under it.
                withAnimation(reduceMotion ? nil : Theme.Motion.fold) { counted = value }
            }
    }

    private var othersText: String {
        summary.others
            .map { "\($0.label) \(plainAmount($0.amount))" }
            .formatted(.list(type: .and, width: .narrow))
    }

    var body: some View {
        // The caption, the figure and its sentence are one block (H7, 2026-12-22): closer to each
        // other than anything else on the page.
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            if let fixedExcess {
                FixedOverBudgetHero(excess: fixedExcess, text: wholeMoney(fixedExcess))
            } else {
                Text(verbatim: title)
                    // Grey like every other caption, so the figure under it leads.
                    .ticketCaption(strong: true)
                    // Changed at once: fading one into the other, both read as one blur.
                    .contentTransition(.identity)
                    // «Hoy puedes gastar» is read with the figure, as one sentence.
                    .accessibilityHidden(allowance != nil)
                figure
            }
            if let pace {
                HeroPhrase(pace: pace, isCurrentMonth: isCurrentMonth, wholeMoney: wholeMoney)
                    .contentTransition(.identity)
            }
            // Adding currencies together would be a lie, so they ride along separately, under the
            // month's total; with «Hoy puedes gastar» on top they would only crowd it (each one
            // still shows in its own row of the list).
            if allowance == nil, fixedExcess == nil, !summary.others.isEmpty {
                // «aparte» said nothing on a first look (user research, 2026-10-29).
                Text(othersLine)
                    .accessibilityIdentifier("otras-monedas")
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

/// «Tus fijos pasan el presupuesto por $3,000» (second audit, 2026-11-02): the fixed expenses
/// take the whole budget, so there is no «Hoy puedes gastar». Brass, not red: nothing was
/// overspent; the budget or the fixed expenses need a look.
private struct FixedOverBudgetHero: View {
    let excess: Decimal
    let text: String

    private let caption: LocalizedStringResource = "Tus cobros pasan el presupuesto por"
    private let takesAll: LocalizedStringResource = "Tus cobros se llevan todo el presupuesto"
    private var spoken: String { String(localized: "Tus cobros pasan el presupuesto por \(text)") }

    var body: some View {
        if excess > 0 {
            Text(caption)
                .accessibilityHidden(true)
                .ticketCaption(strong: true)
            Text(text)
                .accessibilityIdentifier("fijos-pasan")
                .accessibilityLabel(spoken)
                .heroFigure()
                .foregroundStyle(Theme.brass)
        } else {
            Text("Hoy puedes gastar")
                .accessibilityHidden(true)
                .ticketCaption(strong: true)
            Text(text)
                .accessibilityIdentifier("fijos-pasan")
                .accessibilityLabel(Text(takesAll))
                .heroFigure()
                .foregroundStyle(Theme.brass)
            Text(takesAll)
                .font(.ticket(.detail))
                .foregroundStyle(Theme.muted)
        }
    }
}

/// The first screen with nothing in it (redone 2026-11-01): one clear first step (write an
/// expense down), and the two that make the app work by itself, each with its drawing. It plays
/// once when it appears — the ghost row prints, then the budget card, then Wallet's — and stays
/// still, so it never outshines «Anotar un gasto». With a budget set, the boleto is already above
/// and only Wallet's card stays.
/// The empty screen's Wallet card: «Conectar Wallet» until the guide was opened, then what is
/// happening with the first payment (2026-11-18), so it never asks to connect what was just
/// connected.
struct WalletCard: Equatable {
    let title: String
    let detail: String?
    /// «No uso Wallet» goes under it: it asks to connect or check Wallet (2026-11-19).
    let offersOptOut: Bool

    /// `nil`: no card. With payments the capture couldn't read (`pending`), Wallet is plainly
    /// connected and the notice above already leads to the guide: «Conectar Wallet» or «Esperando
    /// tu primer pago» under it said the opposite (2026-11-18).
    init?(_ health: CaptureHealth, pending: Bool = false) {
        // What iOS 26's automation can catch, said the same way as the welcome (`CaptureCopy`).
        switch health {
        case .never:
            guard !pending else { return nil }
            title = String(localized: "Conectar Wallet")
            detail = nil
            offersOptOut = true
        case .waiting:
            guard !pending else { return nil }
            title = String(localized: "Esperando tu primer pago")
            detail = CaptureCopy.waiting
            offersOptOut = false
        case .silent:
            title = String(localized: "El atajo no ha anotado nada")
            detail = CaptureCopy.silent
            offersOptOut = true
        // Payments came and were all deleted: the arrival is remembered (`WalletWatch`), and the
        // card said «Conectar Wallet» as if it never had been (2026-11-18).
        case .first(let date), .recent(let date):
            let when = AppClock.relative(date)
            title = String(localized: "Wallet conectado")
            detail = String(localized: "Último pago \(when).")
            offersOptOut = false
        case .quiet(let days):
            title = String(localized: "Sin pagos de Wallet desde hace \(days) días")
            detail = CaptureCopy.quiet
            offersOptOut = true
        }
    }
}

/// The screen before the first expense (E1, 2026-12-22): the same ticket as any other day, at
/// zero, with one brass action and the two things worth setting up as quiet rows. It was a
/// dashed box with two more boxes inside.
private struct EmptyTicket: View {
    /// The month's days for the ticket at zero; `nil` with a budget, whose figure and boleto are
    /// already above.
    let code: MonthCode?
    let day: Date
    /// `nil` with «Avisar si no llegan pagos» off: nothing asks to connect Wallet (2026-11-18).
    /// Also `nil` when it would contradict the payments pending above (`WalletCard.init`).
    let wallet: WalletCard?
    let onAdd: () -> Void
    let onBudget: () -> Void
    let onSetup: () -> Void
    /// «No uso Wallet» (`WalletCard.offersOptOut`), asked first (`walletOptOut`).
    let onIgnoreWallet: () -> Void

    @State private var askingOptOut = false

    private var lead: String {
        if wallet == nil { return String(localized: "Anota tu primer gasto y aparecerá aquí.") }
        return CaptureCopy.emptyLead
    }

    private var zero: String {
        Decimal(0).formatted(currencyStyle(CurrencyPreference.current).precision(.fractionLength(0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxl) {
            if let code {
                atZero(code)
            } else {
                leadText
            }
            Button(action: onAdd) {
                PrimaryButtonLabel("Anotar un gasto", systemImage: "plus")
            }
            .ticketProminent()
            .accessibilityIdentifier("vacio-anotar")
            VStack(alignment: .leading, spacing: Theme.Space.none) {
                steps
                if wallet?.offersOptOut == true {
                    Button { askingOptOut = true } label: {
                        Text("No uso Wallet")
                            .font(.ticket(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                    .buttonStyle(.tapTarget)
                    .accessibilityHint("Deja de pedirte que conectes Wallet")
                    .accessibilityIdentifier("vacio-no-uso-wallet")
                }
            }
        }
        .padding(.top, code == nil ? Theme.Space.xxl : Theme.Space.none)
        .frame(maxWidth: .infinity, alignment: .leading)
        .walletOptOut(isAsking: $askingOptOut, confirm: onIgnoreWallet)
    }

    /// The ticket's head, a quiet zero with its sentence, and the month still to print.
    private func atZero(_ code: MonthCode) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxl) {
            ReceiptHead(date: day, isCurrent: true, payments: 0)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("Tu mes empieza aquí").ticketCaption(strong: true)
                Text(verbatim: zero)
                    .heroFigure()
                    .foregroundStyle(Theme.faint)
                    .accessibilityHidden(true)
                leadText
            }
            // Only a drawing here: there is no day to read yet.
            MonthCodeView(code: code, selectedDay: nil, onSelectDay: { _ in }, onScrubbing: { _ in },
                          wholeMoney: { _ in "" }, month: day, entrance: Entrance())
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var leadText: some View {
        Text(lead)
            .font(.ticket(.callout))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var steps: some View {
        if wallet != nil || code != nil {
            VStack(spacing: Theme.Space.none) {
                if let wallet {
                    EmptyStepRow(title: wallet.title, detail: wallet.detail,
                                 trailing: wallet.detail == nil ? String(localized: "5 min") : nil,
                                 identifier: "vacio-wallet", action: onSetup)
                }
                if wallet != nil, code != nil {
                    Perforation().padding(.horizontal, Theme.Space.m)
                }
                if code != nil {
                    EmptyStepRow(title: String(localized: "Fijar presupuesto"),
                                 identifier: "vacio-presupuesto", action: onBudget)
                }
            }
            .ticketPanel()
        }
    }
}

/// One of the empty screen's two steps: a plain row with its name, and what is left to say.
private struct EmptyStepRow: View {
    let title: String
    var detail: String?
    var trailing: String?
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(title).font(.ticket(.body)).foregroundStyle(Theme.ink)
                    if let detail {
                        Text(detail).font(.ticket(.footnote)).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s)
                if let trailing {
                    Text(trailing).font(.ticket(.footnote)).foregroundStyle(Theme.muted)
                }
                RowChevron()
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.tallRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

private struct LedgerRow: View {
    let expense: Expense
    let primaryCurrency: String
    /// The categories' icons, read once for the whole list instead of once per row.
    let catalog: CategoryCatalog
    /// The dashed line on top; a day's first row has the divider there instead.
    var perforated = true
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isRefund: Bool { expense.amount < 0 }
    /// Grey and struck through, never brass: brass already means money that came back.
    private var isUncounted: Bool { expense.isUncounted }

    private var needsCategory: Bool { (expense.category ?? "").isEmpty && !isUncounted }

    /// The category's icon on a small tile, the same icons as «En qué se va»: in the
    /// category's own color, grey when it has none or does not count.
    private var categoryTile: CategoryIconTile {
        let category = expense.category.flatMap { $0.isEmpty ? nil : $0 }
        return CategoryIconTile(icon: category.map(catalog.icon(for:)) ?? "tag",
                                color: category.flatMap { isUncounted ? nil : catalog.colors.category($0) })
    }

    /// «No cuenta» goes first, so the line says it and not only the strike; why it doesn't
    /// count is in the expense sheet (the list keeps one short line, owner 2026-10-29).
    /// VoiceOver hears «no cuenta para el presupuesto» with the amount.
    private func meta(spoken: Bool = false, withCard: Bool = true) -> String? {
        var parts: [String?] = []
        // A Wallet payment identical to one minutes before says so first (2026-11-02).
        if expense.maybeRepeated == true {
            if spoken {
                parts.append(String(localized: "¿repetida? Igual a otro pago de hace unos minutos"))
            } else {
                parts.append(Self.repeatedTag)
            }
        }
        if isUncounted {
            // The reason is no longer asked (2026-11-22): an old one would be heard and not seen.
            parts.append(String(localized: "No cuenta"))
        }
        if isRefund { parts.append(String(localized: "Devolución")) }
        if expense.isFixed { parts.append(String(localized: "Se repite")) }
        // The app's own names in the iPhone's language; stored in Spanish (2026-11-18).
        parts.append(expense.category.map { CategoryStyle.shown($0) })
        if withCard { parts.append(expense.card.map { CategoryStyle.shown($0) }) }
        let shown = parts.compactMap { $0 }.filter { !$0.isEmpty }
        // VoiceOver hears commas instead, as in every other sentence it reads (2026-11-18): the dot
        // came out as «punto medio» or an odd pause.
        let separator = spoken ? ", " : DottedLine.dot
        return shown.isEmpty ? nil : shown.joined(separator: separator)
    }

    /// «¿Repetida?», which the line draws as a warning.
    private static var repeatedTag: String { String(localized: "¿Repetida?") }

    private var card: String? { expense.card.flatMap { $0.isEmpty ? nil : $0 } }

    /// The line under the name, the way of paying last, by its short name in its own color (S7,
    /// 2026-12-22: its icon alone, since 2026-10-31, was the same little card for every bank).
    /// VoiceOver reads the full name.
    private var metaParts: [Text] {
        var parts = (meta(withCard: false)?.components(separatedBy: DottedLine.dot) ?? []).map { part in
            // «¿Repetida?» asks for a look: the warning mark in front, its words in ink.
            part == Self.repeatedTag ? WarningText.inline(part) : Text(part)
        }
        // Without a category it asks for one in brass, instead of a «?» on the tile (S7,
        // 2026-12-22): the tap opens the expense, with its categories in view.
        if needsCategory { parts.append(Text("Elegir categoría").foregroundStyle(Theme.brass)) }
        if let card {
            parts.append(Text(CategoryStyle.shown(PaymentName.short(card)))
                .foregroundStyle(isUncounted ? Theme.muted : catalog.colors.source(card)))
        }
        return parts
    }

    @ViewBuilder private var metaText: some View {
        let parts = metaParts
        if !parts.isEmpty {
            ExpenseMetaText(parts: parts)
                .accessibilityLabel(meta(spoken: true) ?? (needsCategory ? String(localized: "Sin categoría") : ""))
        }
    }

    private var amountText: some View {
        let amount = ledgerAmount(for: expense, primary: primaryCurrency)
        // Said with the currency's name in English: «$» alone is read «dollars» (2026-11-19).
        let said = spokenLedgerAmount(for: expense, primary: primaryCurrency)
        return Text(amount)
            .font(.ticket(.rowAmount))
            .strikethrough(isUncounted, color: Theme.muted)
            .foregroundStyle(isUncounted ? Theme.muted : isRefund ? Theme.brass : Theme.ink)
            .lineLimit(1)
            // Whole beside the name. Under it, with the largest text, it may shrink instead
            // (2026-11-18): «USD 1,234.50» at AX5 ran off an iPhone SE's right edge, uncut.
            .minimumScaleFactor(Theme.MinimumScale.figure)
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            .accessibilityLabel(isUncounted ? String(localized: "\(said), no cuenta para el presupuesto") : said)
    }

    var body: some View {
        ExpenseRowLayout(name: expense.shownName, tile: categoryTile) {
            metaText
        } amount: {
            amountText
        }
        .overlay(alignment: .top) { if perforated { Perforation() } }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let container = try! ModelContainer(for: Expense.self, configurations: .init(isStoredInMemoryOnly: true))
    let context = container.mainContext
    context.insert(Expense(amount: 89, currencyMarker: "$", merchant: "Tienda",
                           card: "Banco azul", date: AppClock.now.addingTimeInterval(-86_400 * 4), category: "Despensa"))
    context.insert(Expense(amount: 1234.5, currencyMarker: "$", merchant: "Ropa",
                           card: "Banco azul", date: AppClock.now.addingTimeInterval(-86_400 * 3), category: "Ropa"))
    context.insert(Expense(amount: -230, currencyMarker: "$", merchant: "Ropa",
                           date: AppClock.now.addingTimeInterval(-86_400), category: "Ropa"))
    context.insert(Expense(amount: 24.99, currencyMarker: "USD", merchant: "Juegos", card: "Banco azul"))
    let list = ExpenseListView()
    let filled = list.modelContainer(container)
    return filled.ticketPreview()
}

/// What «Anotar otra vez» wrote down, while its «Deshacer» is on screen.
struct CopiedExpense: Identifiable {
    let id = UUID()
    let expense: Expense
    let name: String
    /// Said with its date: from a past month or a search the copy, dated today, lands out of
    /// sight, and the list looked the same as before (2026-11-18). The person tapped again.
    var dated = false

    var text: String {
        let name = name
        if dated { return String(localized: "Anotaste otra vez \(name) con fecha de hoy") }
        return String(localized: "Anotaste otra vez \(name)")
    }

    var spoken: String {
        let name = name
        if dated { return String(localized: "Anotaste otra vez \(name) con fecha de hoy. Puedes deshacerlo.") }
        return String(localized: "Anotaste otra vez \(name). Puedes deshacerlo.")
    }
}

private extension Theme.Motion {
    /// How the undo bar comes and goes, also with «Reducir movimiento» (2026-11-19): there its
    /// transition is only a fade, and with no animation at all (`animation(_:reduceMotion:)`
    /// gave `nil`) the fade never ran and the bar popped in and out.
    static var undo: Animation { quick }
}

/// Where the undo bar sits and how it comes and goes: right above the bottom bar, said out loud,
/// gone after a few seconds (longer with VoiceOver). Slides up, or only fades with «Reducir
/// movimiento».
private struct UndoBarPlacement: ViewModifier {
    let id: UUID
    let spoken: String
    let reduceMotion: Bool
    /// A sheet is over it: nobody sees it, so the countdown waits as when the app is away.
    let isCovered: Bool
    /// The left column's width, on the open iPhone Duo: the bar goes under the list, not across.
    let fold: CGFloat?
    let expire: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// The app is in front. The countdown runs only then (2026-11-18): the clock kept going in
    /// the background, and coming back after a few seconds the bar was already gone, unseen,
    /// with a delete that could no longer be undone.
    @State private var inFront = true
    /// Each return to the app starts the countdown over, said again.
    @State private var round = 0

    private struct Countdown: Hashable {
        let id: UUID
        let round: Int
    }

    /// Longer with VoiceOver, and with the largest text, which is slower to read (2026-11-18).
    private var seconds: Double {
        UIAccessibility.isVoiceOverRunning || typeSize.isAccessibilitySize
            ? Theme.Motion.undoLongSeconds : Theme.Motion.undoSeconds
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.screen)
            .padding(.leading, fold ?? Theme.Space.none)
            // Right above the bottom bar: the safe area already ends at the bar.
            .padding(.bottom, Theme.Space.m)
            // Read before the list under it, not after its last row (2026-11-18).
            .accessibilitySortPriority(1)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .onChange(of: scenePhase) { _, phase in
                let front = phase == .active
                guard front != inFront else { return }
                inFront = front
                round += 1
            }
            .onChange(of: isCovered) { _, _ in round += 1 }
            .task(id: Countdown(id: id, round: round)) {
                // Away: waits, with the bar still there, until the app is in front again.
                guard inFront, !isCovered else { return }
                let total = seconds
                // A delete from the expense's sheet comes as the sheet closes, and VoiceOver's
                // own word for the screen changing cut the announcement short: said once the
                // sheet is gone (2026-11-18).
                let wait = UIAccessibility.isVoiceOverRunning ? Theme.Motion.undoAnnounceDelay : 0
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                AccessibilityNotification.Announcement(spoken).post()
                try? await Task.sleep(for: .seconds(total - wait))
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Motion.undo) { expire() }
            }
    }
}

/// "Borraste Tienda · Deshacer", for a few seconds after a delete (or «Anotaste otra vez»).
private struct UndoBar: View {
    let text: String
    var identifier = "deshacer-borrado"
    let undo: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// With the largest text «Deshacer» goes under the words, which wrap instead of being cut
    /// to «Bor…» (2026-11-18).
    private var stacked: Bool { typeSize.isAccessibilitySize }

    private var layout: AnyLayout {
        stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.none))
                : AnyLayout(HStackLayout(spacing: Theme.Space.m))
    }

    /// A capsule on one line; on two or more, the card's curve, so the corners don't cut the words.
    private var shape: AnyShape {
        stacked ? AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.card)) : AnyShape(Capsule())
    }

    var body: some View {
        layout {
            Text(text)
                .font(.ticket(.detail))
                .foregroundStyle(Theme.ink)
                .lineLimit(stacked ? nil : 1)
                .fixedSize(horizontal: false, vertical: stacked)
            if !stacked { Spacer(minLength: Theme.Space.s) }
            Button(action: undo) { LinkActionLabel("Deshacer", fillsWidth: false) }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, stacked ? Theme.Space.sm : Theme.Space.none)
        .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
        .glassEffect(.regular, in: shape)
    }
}

/// «3 gastos», over the results while searching; says so when the words were read as a category.
private struct SearchHeaderRow: View {
    let count: Int
    /// What they add up to, «$234.50» (fourth QA round, 2026-11-19).
    var total: String?
    /// Puts an example in the search field.
    let tryExample: (String) -> Void

    /// What the search understands, one tap each: it reads phrases, not just names, in Spanish
    /// and in English (2026-11-19: an iPhone in English offered them in Spanish).
    private let examples = [String(localized: "café"), String(localized: "taxi de octubre"),
                            String(localized: "más de 500")]

    /// «5,000», like every other figure of the app (2026-11-18: it said «5000»).
    private var countText: String { count.formatted(.number.locale(ExpenseListView.mexico)) }

    /// «Sin resultados», «1 gasto», «12 gastos»: each a whole sentence for the catalog.
    private var title: String {
        if count == 0 { return String(localized: "Sin resultados") }
        let number = countText
        if let total {
            if count == 1 { return String(localized: "1 gasto · \(total)") }
            return String(localized: "\(number) gastos · \(total)")
        }
        if count == 1 { return String(localized: "1 gasto") }
        return String(localized: "\(number) gastos")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel(title)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
                .accessibilityIdentifier("resultados-busqueda")
            if count == 0 {
                NoteText("Prueba con un comercio, un mes o un monto:")
                // They wrap to a new line with a large text size instead of running off.
                WrapLayout {
                    ForEach(examples, id: \.self) { example in
                        TicketChip(example) { tryExample(example) }
                    }
                }
            }
        }
    }
}

/// The day or the category picked, over the list (E4, 2026-12-22): its name and how many, with
/// what they add up to at the other end, and the one way out under them.
private struct FilterRow: View {
    let title: String
    /// What kind of day it is, after its name: «Devolución».
    var note: String?
    let count: Int
    /// What they add up to, «$310»; `nil` with nothing to add.
    var total: String?
    let clear: () -> Void

    /// «· 2 gastos», after the name.
    private var countText: String {
        let number = count
        if number == 1 { return String(localized: "1 gasto") }
        return String(localized: "\(number) gastos")
    }

    private var heading: DottedLine {
        let name = Text(title).fontWeight(.semibold).foregroundStyle(Theme.ink)
        return DottedLine([name, note.map { Text($0) }, Text(countText)].compactMap { $0 })
    }

    private var spoken: String { [title, note, countText, total].compactMap { $0 }.joined(separator: ", ") }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            AdaptiveStack(spacing: Theme.Space.s, stackedSpacing: Theme.Space.none, alignment: .firstTextBaseline) {
                heading
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let total {
                    Text(total).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1)
                }
            }
            .font(.ticket(.callout))
            .foregroundStyle(Theme.muted)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("filtro")
            Button(action: clear) {
                Text("Quitar filtro \(Image(systemName: "xmark"))")
                    .font(.ticket(.footnoteStrong))
                    .foregroundStyle(Theme.brass)
            }
            .buttonStyle(.tapTarget)
            .accessibilityLabel("Quitar filtro")
            // The name it had as «Ver todo el mes»: the tests know it by it.
            .accessibilityIdentifier("ver-todo-el-mes")
        }
        .padding(.top, Theme.Space.xxl)
    }
}

/// Whether the welcome may show. The demo modes (screenshots and UI tests) skip it unless
/// asked with `-centavo-onboarding`.
enum Onboarding {
    static var isAllowed: Bool {
        #if DEBUG
        if DemoData.isRequested {
            return ProcessInfo.processInfo.arguments.contains("-centavo-onboarding")
        }
        #endif
        return true
    }
}

/// The expenses of one day, in the order they were listed.
struct DayGroup: Identifiable {
    let day: Date
    let items: [Expense]
    var id: Date { day }

    /// Neighbors of the same day go together, in the order given (`DayRuns`: one pass).
    static func split(_ expenses: [Expense], calendar: Calendar = .current) -> [DayGroup] {
        DayRuns.split(expenses, calendar: calendar, date: \.date).map { DayGroup(day: $0.day, items: $0.items) }
    }

    /// What went that day in the month's currency (refunds subtract, what doesn't count adds
    /// nothing); others ride apart. `spoken`: for VoiceOver, the currency by its name in English
    /// («230.00 Mexican pesos»), the same text in Spanish (2026-11-19).
    /// `whole`: what they were charged, counted or not («No cuentan» in the search).
    func total(in primary: String, spoken: Bool = false, whole: Bool = false) -> String? {
        let part: (Expense) -> Decimal = whole ? { $0.amount } : { $0.counted }
        let mine = items.filter { CurrencyResolver.isoCode(for: $0.currencyMarker, primary: primary) == primary }
        // A day only in other money still says how much: «USD 24.99».
        guard !mine.isEmpty else {
            guard let first = items.first else { return nil }
            let code = CurrencyResolver.isoCode(for: first.currencyMarker, primary: primary)
            let same = items.filter { CurrencyResolver.isoCode(for: $0.currencyMarker, primary: primary) == code }
            let sum = same.reduce(Decimal(0)) { $0 + part($1) }
            let number = plainAmount(sum.magnitude)
            let label = String((code ?? first.currencyMarker ?? "").prefix(4))
            let sign = sum < 0 ? "+" : ""
            if spoken, !saysMoneyAsWritten, let code {
                return sign + spokenMoney(sum.magnitude, isoCode: code, label: code)
            }
            return sign + (label.isEmpty ? number : "\(label) \(number)")
        }
        let sum = mine.reduce(Decimal(0)) { $0 + part($1) }
        // Money that came back reads like the ledger's refunds: «+$230.00».
        let sign = sum < 0 ? "+" : ""
        if spoken { return sign + spokenMoney(sum.magnitude, isoCode: primary, label: primary) }
        return sign + formatMoney(sum.magnitude, isoCode: primary, label: primary)
    }
}

/// Where a day starts in the list: the day in ink (S2, 2026-12-22), a hairline, the day's total.
private struct DayDivider: View {
    let group: DayGroup
    let primaryCurrency: String
    let now: Date

    private var day: Date { group.day }
    /// Worked out here, so an edited amount redraws only its day's divider.
    private var total: String? { group.total(in: primaryCurrency) }
    /// With one expense the day's total is that expense's amount, right under it: printed once,
    /// in its row (owner, 2026-11-11). VoiceOver still hears it with the day (`spoken`).
    private var showsTotal: Bool { group.items.count > 1 }
    private var spoken: String {
        [spokenLabel, group.total(in: primaryCurrency, spoken: true)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The day as VoiceOver says it: «Hoy, 23 oct», with a comma and not the drawn «·»
    /// (2026-11-18). Any other day is already words only.
    private var spokenLabel: String {
        let calendar = Calendar.current
        let date = shortDate
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Hoy, \(date)") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(day, inSameDayAs: yesterday) { return String(localized: "Ayer, \(date)") }
        return label
    }

    /// «Hoy» or «Ayer» when the day is one of them.
    private var nearName: String? {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Hoy") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(day, inSameDayAs: yesterday) {
            return String(localized: "Ayer", comment: "Hoy (main screen): day header in the list with the largest text, on its own line over the date: the day before today")
        }
        return nil
    }

    /// «23 oct», after «Hoy» or «Ayer».
    private var shortDate: String {
        day.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current)) // ds-allow: only today or yesterday
    }

    private var label: String {
        let calendar = Calendar.current
        let date = shortDate
        if calendar.isDate(day, inSameDayAs: now) { return String(localized: "Hoy · \(date)") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(day, inSameDayAs: yesterday) { return String(localized: "Ayer · \(date)") }
        // Another year says which (a search over every month, 2026-11-18): two «vie 17 oct»
        // could be years apart.
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            .locale(Locale.current).sayingYear(of: day, now: now, calendar: calendar)
        return day.formatted(style)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var dayText: some View { DayWords(label) }

    @ViewBuilder private var totalText: some View {
        if showsTotal, let total {
            Text(total)
                .font(.ticket(.micro))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
        }
    }

    /// With the largest text: the day on one line while it fits; if not, «Hoy» over «20 nov»
    /// without the dot, which hung alone at the end of the first line (iPhone SE, 2026-11-18).
    /// Any other day just wraps between its words.
    @ViewBuilder private var stackedDay: some View {
        if let nearName {
            ViewThatFits(in: .horizontal) {
                dayText.lineLimit(1)
                VStack(alignment: .leading, spacing: Theme.Space.none) {
                    DayWords(nearName)
                    DayWords(shortDate)
                }
            }
        } else {
            dayText.fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // With the largest text the day, the rule and the total don't fit on one line and
                // «HOY · 23 OCT» was cut to «HO…»: the day gets its own lines, the total under it.
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    stackedDay
                    totalText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: Theme.Space.s) {
                    // The day never gives way: the rule between it and the total shrinks first.
                    dayText.lineLimit(1).layoutPriority(1)
                    Rectangle().fill(Theme.dimmed)
                        .frame(height: Theme.Stroke.hairline)
                    // Nor does the total: an amount is never cut (audit 2026-11-02).
                    totalText.lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.top, Theme.Space.ml)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("divisor-dia")
    }
}
