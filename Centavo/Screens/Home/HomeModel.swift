import CentavoCore
import Foundation
import SwiftData
import SwiftUI

/// A day opened in the calendar; a new one each time, also when it opens where another one did.
struct OpenedPlace: Equatable {
    let id = UUID()
    let frame: CGRect

    init(_ frame: CGRect) { self.frame = frame }
}

/// What the main screen works out from the expenses, kept until what it comes from changes.
///
/// The screen redraws for many reasons that change none of its numbers (a row swiped open, a
/// sheet, the width, a letter typed in the search). It used to walk the whole history about
/// seven times on each of them; now each piece is worked out once per change of its inputs
/// (`Memo`), and from the month on screen instead of from every month.
///
/// What it keeps is read while the screen draws, so it is not observed: only `searchText`,
/// `query`, `openRow` and `revision` redraw what reads them.
@MainActor @Observable
final class HomeModel {
    /// What is in the search field, as typed or dictated.
    var searchText = ""
    /// What is searched: `searchText` once typing pauses (`searchPause`); at once when cleared.
    var query = ""
    /// The expense row left open by a swipe, showing «Borrar». Kept here and not in the
    /// screen's state, so opening a row redraws the rows and not the hero or the carousel.
    var openRow: AnyHashable?
    /// A finger holding the boleto and reading its days: the carousel doesn't scroll meanwhile.
    var scrubbing = false
    /// This sideways swipe began while the boleto was being read: it doesn't turn the page.
    @ObservationIgnored var swipeBlocked = false
    /// Where the carousel's pages stand, moved by the swipe over the whole top of the screen.
    let carousel = CarouselMotion()
    /// The sum behind the figure is open («ver cuenta ⌄»). Here, so it stays open when the Duo
    /// unfolds and the screen is laid out again.
    var showsSum = false
    /// «En qué se va» shows every category. Here for the same reason, and after a search.
    var showsAllShares = false
    /// «Cobros que vienen» shows every one.
    var showsAllCharges = false
    /// Goes up to bring the list back to its top, where the calendar is («Novedades»).
    var topsAsked = 0
    /// The ticket's head scrolled away: on another month, the bar says which one.
    var headGone = false
    /// Where the day just opened in the calendar left its charges, in the list's own space.
    var openedDay: OpenedPlace?
    /// What of the list is in sight, between its bars. Read only when a day opens.
    @ObservationIgnored var inSight: ClosedRange<CGFloat> = 0...0
    /// The list's rows on screen, the first one on top: where to go back to when the Duo folds.
    @ObservationIgnored var visibleRows: [PersistentIdentifier] = []

    /// The sheet of a new expense is up: the top keeps the numbers it had, so they move where they
    /// are seen, once the sheet is gone (M2, 2026-12-23).
    private(set) var holdsNumbers = false
    @ObservationIgnored private var heldMonth: (viewed: Date, month: HomeMonth)?
    /// The expense just written down, lit in the list for a moment.
    private(set) var landed: PersistentIdentifier?
    @ObservationIgnored private var landing: PersistentIdentifier?

    /// The Duo folded or unfolded: a touch or a swiped row of the layout that went away would
    /// leave the pages halfway, or the next tap doing nothing (2026-12-23).
    func layoutChanged() {
        openRow = nil
        scrubbing = false
        swipeBlocked = false
        carousel.drag = 0
        headGone = false
    }

    func holdNumbers() { holdsNumbers = true }

    /// Saved from the sheet: its row lights up once the sheet is gone.
    func willLand(_ id: PersistentIdentifier) { landing = id }

    func releaseNumbers(reduceMotion: Bool) {
        withAnimation(Theme.Motion.animation(Theme.Motion.add, reduceMotion: reduceMotion)) { holdsNumbers = false }
        guard let landing else { return }
        self.landing = nil
        land(landing)
    }

    func land(_ id: PersistentIdentifier) {
        landed = id
        Task {
            try? await Task.sleep(for: .seconds(Theme.Motion.landedSeconds))
            if landed == id { landed = nil }
        }
    }

    /// The numbers the top shows: this month's, or the ones it had when the sheet came up.
    func numbers(for month: HomeMonth, viewed: Date) -> HomeMonth {
        guard holdsNumbers else { heldMonth = nil; return month }
        if var held = heldMonth, held.viewed == viewed {
            // What it says of the list goes with the list: the month's first expense was read
            // under «Sin gastos este mes» (2026-12-23).
            held.month.hasExpenses = month.hasExpenses
            held.month.shownCount = month.shownCount
            held.month.shownTotal = month.shownTotal
            return held.month
        }
        // Without its rows: one deleted meanwhile must not be read.
        let held = month.withoutRows
        heldMonth = (viewed, held)
        return held
    }

    /// Goes up each time the store saves (here, or iCloud bringing changes), so a search on
    /// screen is asked again (an edit can make an expense match or stop matching) and the
    /// month's numbers are worked out again. Reading it is what has the screen redraw after an
    /// expense is edited in place.
    private(set) var revision = 0

    /// How long typing has to pause before the search runs over every month.
    static let searchPause = Duration.milliseconds(200)

    @ObservationIgnored private var monthMemo = Memo<MonthKey, HomeMonth>()
    @ObservationIgnored private var numbersMemo = Memo<MonthKey, MonthNumbers>()
    @ObservationIgnored private var noteMemo = Memo<NoteKey, String?>()
    @ObservationIgnored private var searchMemo = Memo<SearchKey, HomeSearch>()
    @ObservationIgnored private var chargesMemo = Memo<ChargesKey, MonthCharges>()
    @ObservationIgnored private var catalogMemo = Memo<[String], CategoryCatalog>()

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    func storeSaved() { revision += 1 }

    // MARK: The month on screen

    /// Everything about the month on screen. `rows` are that month's expenses, newest first;
    /// `originals` the fixed expenses' first charges.
    func month(_ inputs: MonthInputs, rows: [Expense], originals: [Expense], in context: ModelContext? = nil) -> HomeMonth {
        // The save counter and a light print of the rows (independent review, 2026-11-02): a
        // counter alone missed what iCloud or a restore merged after it moved.
        let key = MonthKey(inputs: inputs, rows: Self.lightPrint(rows), originals: Self.fixedPrint(originals),
                           revision: revision)
        // A tapped day or category only narrows the list: the month's numbers are the same, and
        // are kept apart so the tap doesn't work all of them out again.
        let whole = MonthKey(inputs: inputs.unfiltered, rows: key.rows, originals: key.originals, revision: revision)
        let numbers = numbersMemo.value(for: whole) { Self.makeNumbers(inputs, rows: rows, originals: originals, in: context) }
        return monthMemo.value(for: key) { Self.makeMonth(numbers, inputs: inputs, rows: rows) }
    }

    private static func makeNumbers(_ inputs: MonthInputs, rows: [Expense], originals: [Expense],
                                    in context: ModelContext?) -> MonthNumbers {
        let primary = inputs.currency
        // What doesn't count is left out here, the same way Siri leaves it out (`MonthStatus`).
        let amounts = rows.map(\.asAmount)
        let summary = MonthSummarizer.summarize(amounts, inMonthOf: inputs.viewed, primary: primary)
        let subscriptions = Subscription.decode(inputs.subscriptions)
        let paid = SubscriptionBook.budgetPart(subscriptions, rows: rows, primary: primary, month: inputs.viewed,
                                               now: inputs.now, in: context).paid
        let pace = TodayBudget.pace(budget: BudgetStore.amount(from: inputs.budget), rows: rows,
                                    originals: originals,
                                    plans: withOnTheirWay(FixedPlan.decode(inputs.plans), originals: originals, now: inputs.now),
                                    primary: primary, month: inputs.viewed, now: inputs.now,
                                    mode: AllowanceMode(stored: inputs.mode), history: inputs.history,
                                    subscriptions: subscriptions, in: context)
        return MonthNumbers(
            summary: summary,
            pace: pace,
            calendar: MonthCalendar.make(amounts, inMonthOf: inputs.viewed, primary: primary, today: inputs.now),
            code: monthCode(rows, inputs: inputs, pace: pace, subscriptionsPaid: paid),
            shares: CategoryShare.top(summary.categories),
            returned: CategoryShare.returned(summary.categories),
            currencySwitch: inputs.isCurrent
                ? CurrencySuggestion.switchTo(markers: rows.map(\.currencyMarker), primary: primary,
                                              offered: CurrencyPreference.offered)
                : nil
        )
    }

    /// The month's numbers and its list, narrowed to the tapped day or category.
    private static func makeMonth(_ numbers: MonthNumbers, inputs: MonthInputs, rows: [Expense]) -> HomeMonth {
        let filtered = inputs.selectedDay != nil || inputs.selectedCategory != nil
        // The line as it stands now: what «Otras» gathers changes with an edit.
        let picked = inputs.selectedCategory.map { old in numbers.shares.first { $0.isSameLine(as: old) } ?? old }
        let shown = !filtered ? rows : rows.filter { expense in
            (inputs.selectedDay.map { Calendar.current.component(.day, from: expense.date) == $0 } ?? true)
                && (picked?.contains(expense.category) ?? true)
        }
        return HomeMonth(
            summary: numbers.summary,
            pace: numbers.pace,
            calendar: numbers.calendar,
            code: numbers.code,
            shares: numbers.shares,
            returned: numbers.returned,
            currencySwitch: numbers.currencySwitch,
            hasExpenses: !rows.isEmpty,
            shownCount: shown.count,
            shownTotal: filtered ? DayGroup(day: inputs.viewed, items: shown).total(in: inputs.currency) : nil,
            groups: DayGroup.split(shown)
        )
    }

    // MARK: The month's charges

    /// The subscriptions' and the fixed expenses' charges of the month on screen (SU2, 2026-12-24).
    /// Their payments may be of the month before or after, and what repeats needs a few more.
    func charges(_ inputs: MonthInputs, dismissed: String, rows: [Expense], originals: [Expense], stamp: StoreStamp,
                 catalog: CategoryCatalog, in context: ModelContext) -> MonthCharges {
        let key = ChargesKey(inputs: inputs.unfiltered, dismissed: dismissed, rows: Self.lightPrint(rows),
                             originals: Self.fixedPrint(originals), stamp: stamp, catalog: catalog, revision: revision)
        return chargesMemo.value(for: key) {
            let calendar = Calendar.current
            let month = MonthNavigator.bounds(of: inputs.viewed)
            let start = calendar.date(byAdding: .month, value: inputs.isCurrent ? -6 : -1, to: month.start) ?? month.start
            let end = calendar.date(byAdding: .month, value: 1, to: month.end) ?? month.end
            let near = FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= start && $0.date < end },
                                                sortBy: [SortDescriptor(\.date)])
            return MonthCharges.make(
                viewed: inputs.viewed, now: inputs.now, subscriptions: Subscription.decode(inputs.subscriptions),
                dismissed: SubscriptionBook.dismissed(dismissed), rows: (try? context.fetch(near)) ?? [],
                covering: DateInterval(start: start, end: end), originals: originals,
                plans: Self.withOnTheirWay(FixedPlan.decode(inputs.plans), originals: originals, now: inputs.now),
                primary: inputs.currency, catalog: catalog)
        }
    }

    private static func withOnTheirWay(_ plans: [FixedPlan], originals: [Expense], now: Date) -> [FixedPlan] {
        plans + ChargeWays.onTheirWay(originals: originals, plans: plans, now: now)
    }

    // MARK: The month's barcode

    /// Each day of the viewed month added up in its currency, for the barcode under the bar.
    private static func monthCode(_ rows: [Expense], inputs: MonthInputs, pace: BudgetPace?,
                                  subscriptionsPaid: Set<PersistentIdentifier>) -> MonthCode {
        func isFixed(_ row: Expense) -> Bool { row.isFixed || subscriptionsPaid.contains(row.persistentModelID) }
        let calendar = Calendar.current
        let days = calendar.range(of: .day, in: .month, for: inputs.viewed)?.count ?? 31
        let byDay = Dictionary(grouping: rows) { calendar.component(.day, from: $0.date) }
        let input = (1...days).map { number -> MonthCode.DayInput in
            let dayRows = byDay[number] ?? []
            guard !dayRows.isEmpty else { return MonthCode.DayInput() }
            func sum(_ list: [Expense]) -> Decimal {
                MonthSummarizer.summarize(list.map(\.asAmount), inMonthOf: inputs.viewed,
                                          primary: inputs.currency).primary.amount
            }
            let counted = dayRows.filter { !$0.isUncounted }
            let biggest = counted.max { $0.amount < $1.amount }
            return MonthCode.DayInput(total: sum(dayRows), variable: sum(dayRows.filter { !isFixed($0) }),
                                      payments: dayRows.count, fixedPayments: dayRows.filter(isFixed).count,
                                      biggest: biggest.map { ($0.shownName, $0.amount) })
        }
        let today = inputs.isCurrent ? calendar.component(.day, from: inputs.now) : nil
        // The budget shared over the month's days, fixed expenses aside: the same in either rule.
        // `dailyBase` is not it with «Se reparte», where it is what is left over the days left and
        // reached $0 once the month went over (owner's iPhone, 2026-10-30).
        let limit = pace.map { max(($0.budget - $0.fixedMonth) / Decimal(days), 0) }
        return MonthCode(days: input, today: today, limitPerDay: limit)
    }

    // MARK: The note

    /// The month's most useful fact (`MonthNote`), from the last few months' `rows`.
    /// `reserved`: the fixed expenses still to come, which the projection adds (second audit).
    func note(rows: [Expense], now: Date, primary: String, budget: String, reserved: Decimal = 0) -> String? {
        let key = NoteKey(now: now, primary: primary, budget: budget, rows: Self.lightPrint(rows), revision: revision,
                          reserved: reserved)
        return noteMemo.value(for: key) {
            MonthNote.facts(rows, now: now, primary: primary, budget: BudgetStore.amount(from: budget),
                            reserved: reserved).first?.line
        }
    }

    // MARK: Search

    /// Every expense the search asks for, from any month, newest first. Asked of the store
    /// only when the words, the store or `revision` change.
    func search(now: Date, stamp: StoreStamp, currency: String, in context: ModelContext) -> HomeSearch {
        let key = SearchKey(query: query, currency: currency, now: now, stamp: stamp, revision: revision)
        return searchMemo.value(for: key) {
            let parsed = ExpenseSearch.query(from: key.query, now: now)
            // Only words that ask for nothing («el», «de», on the way to «el palacio»): no
            // results, instead of every expense ever loaded on the main thread (2026-11-18).
            guard !parsed.isEmpty else { return HomeSearch(count: 0, total: nil, groups: []) }
            // The store narrows it down first (audit 2026-11-02: every letter loaded every
            // expense); the exact rule (`ExpenseSearch.matches`) then decides, as before.
            let candidates = (try? context.fetch(Self.searchCandidates(for: parsed))) ?? []
            let found = candidates.filter { ExpenseSearch.matches($0.searchable, parsed) }
            // What they add up to, like a tapped day or category («3 gastos · $234.50»; fourth
            // QA round, 2026-11-19): in the month's currency, the others apart.
            // «No cuentan» adds up what was left out: counted, they would all be $0.
            let total = DayGroup(day: now, items: found).total(in: key.currency, whole: parsed.uncounted)
            return HomeSearch(count: found.count, total: total, groups: DayGroup.split(found))
        }
    }

    /// Lets go of the last search's expenses once the search is closed.
    func searchClosed() { searchMemo.reset() }

    // MARK: Categories

    /// The categories someone made and the ones hidden, the cards' icons and everyone's
    /// colors, read once per change instead of once per row.
    func catalog(categories: String, hidden: String, sources: String = "",
                 categoryColors: String = "", sourceColors: String = "") -> CategoryCatalog {
        catalogMemo.value(for: [categories, hidden, sources, categoryColors, sourceColors]) {
            CategoryCatalog(custom: UserCatalog.decode(categories), hidden: UserCatalog.decodeNames(hidden),
                            sources: UserCatalog.decode(sources),
                            colors: CatalogColors(categories: categoryColors, sources: sourceColors))
        }
    }

    // MARK: What is asked of the store

    /// One month's expenses, newest first: from its first instant up to the next month's.
    static func monthRows(of month: Date) -> FetchDescriptor<Expense> {
        let bounds = MonthNavigator.bounds(of: month)
        let start = bounds.start, end = bounds.end
        return FetchDescriptor(predicate: #Predicate { $0.date >= start && $0.date < end },
                               sortBy: [SortDescriptor(\.date, order: .reverse)])
    }

    /// The last few months, for the note (`MonthNote.since`). Only this month has a note:
    /// another month asks for nothing.
    static func recentRows(now: Date, isCurrent: Bool) -> FetchDescriptor<Expense> {
        let since = isCurrent ? MonthNote.since(now) : Date.distantFuture
        return FetchDescriptor(predicate: #Predicate { $0.date >= since },
                               sortBy: [SortDescriptor(\.date, order: .reverse)])
    }

    /// The fixed expenses' first charges (`repeatsMonthly`), whatever their month.
    static var originals: FetchDescriptor<Expense> {
        FetchDescriptor(predicate: #Predicate { $0.repeatsMonthly == true },
                        sortBy: [SortDescriptor(\.date, order: .reverse)])
    }

    /// What the store can rule out of a search, newest first: never fewer than
    /// `ExpenseSearch.matches` would keep. A word that can't be part of an amount must be in
    /// the merchant, its readable name, the category or the card, ignoring accents and
    /// capitals (`localizedStandardContains`); the longest one narrows the most. With only a
    /// month, the month's days, or an expense named after it («Don Julio»). With only a year,
    /// its days, a name with it or an amount that big; with only «más de» or «menos de», the
    /// amounts inside them, charges and refunds alike. With only figures to find («300»),
    /// everything: «5» is in $1.25.
    ///
    /// A word of the translation of one of the app's own names («groc» in «Groceries», «merchant»
    /// in «No merchant») is not in the store, which keeps the Spanish: it narrows to what holds
    /// it or is stored as one of those names (2026-11-19). Before, it didn't narrow at all, and
    /// in English most words scanned every expense; and «No merchant» found nothing.
    /// `display`: how a stored own name reads (the catalog's; tests pass their own).
    static func searchCandidates(for query: SearchQuery,
                                 display: (String) -> String = HomeModel.shownOwnName) -> FetchDescriptor<Expense> {
        let newestFirst = [SortDescriptor(\Expense.date, order: .reverse)]
        guard query.category == nil else { return FetchDescriptor(sortBy: newestFirst) }
        let lettered = query.words.filter { $0.contains { !$0.isNumber && $0 != "." } }
        // «No cuentan» alone: only those, from the store, not every expense ever.
        if query.uncounted, lettered.isEmpty {
            return FetchDescriptor(predicate: leftOut, sortBy: newestFirst)
        }
        let wordy = lettered.compactMap { word in narrowing(word, display: display) }
        if let word = wordy.max(by: { $0.word.count < $1.word.count }) {
            return FetchDescriptor(predicate: word.predicate, sortBy: newestFirst)
        }
        if query.words.isEmpty, let interval = query.interval, let month = query.monthWord {
            let start = interval.start, end = interval.end
            let named = names(containing: month)
            return FetchDescriptor(predicate: #Predicate<Expense> { expense in
                (expense.date >= start && expense.date <= end) || named.evaluate(expense)
            }, sortBy: newestFirst)
        }
        // «2026» or «más de 500» alone loaded every expense ever on the main thread, at each
        // pause of the keyboard (2026-11-18).
        if lettered.isEmpty, query.monthWord == nil, let year = query.year, let interval = query.interval {
            return FetchDescriptor(predicate: within(year: year, interval), sortBy: newestFirst)
        }
        if lettered.isEmpty, query.interval == nil, query.minAmount != nil || query.maxAmount != nil {
            return FetchDescriptor(predicate: amounts(over: query.minAmount, upTo: query.maxAmount),
                                   sortBy: newestFirst)
        }
        return FetchDescriptor(sortBy: newestFirst)
    }

    /// «No cuenta»: none of it counts (`CountedAmount.isUncounted`).
    private static var leftOut: Predicate<Expense> {
        let none: Decimal? = 0
        return #Predicate<Expense> { expense in expense.countedAmount == none }
    }

    /// A year's days, a name with the year in it, or an amount the year is part of: `matches`
    /// finds «2026» in $2,026.00 and in $12,026.00, never in a smaller one (amounts are kept to
    /// cents, so its four figures can't be in the decimals). In pieces, for the CI's compiler.
    private static func within(year: Int, _ interval: DateInterval) -> Predicate<Expense> {
        let start = interval.start, end = interval.end
        let figure = Decimal(year)
        let refund = -figure
        let named = names(containing: String(year))
        let dated = #Predicate<Expense> { expense in expense.date >= start && expense.date <= end }
        let priced = #Predicate<Expense> { expense in expense.amount >= figure || expense.amount <= refund }
        return #Predicate<Expense> { expense in
            dated.evaluate(expense) || priced.evaluate(expense) || named.evaluate(expense)
        }
    }

    /// The amounts between the bounds, by their size: a refund of $600 is «más de 500» as a
    /// charge is (`matches` compares the magnitude). Each bound counting itself, so «desde» and
    /// «más de» both fit; `matches` then decides the exact edge.
    private static func amounts(over low: Decimal?, upTo high: Decimal?) -> Predicate<Expense> {
        let floor = low ?? 0
        let negativeFloor = -floor
        guard let high else {
            return #Predicate<Expense> { expense in expense.amount >= floor || expense.amount <= negativeFloor }
        }
        let negativeHigh = -high
        let charge = #Predicate<Expense> { expense in expense.amount >= floor && expense.amount <= high }
        let refund = #Predicate<Expense> { expense in
            expense.amount <= negativeFloor && expense.amount >= negativeHigh
        }
        return #Predicate<Expense> { expense in charge.evaluate(expense) || refund.evaluate(expense) }
    }

    /// How a stored own name reads in the iPhone's language: a category or «Efectivo»
    /// (`BuiltInName`), or «Sin comercio» (`Expense.shownMerchant`).
    nonisolated static func shownOwnName(_ stored: String) -> String {
        stored == Expense.noMerchant ? Expense.shownMerchant(stored) : BuiltInName.localized(stored)
    }

    /// A word and what the store can keep for it. `nil` when it can't narrow: it is in the
    /// translations of too many own names («e»), and the predicate would only grow.
    private static func narrowing(_ word: String, display: (String) -> String) -> (word: String, predicate: Predicate<Expense>)? {
        let wanted = fold(word)
        let own = (BuiltInName.categories + [BuiltInName.cash]).filter { name in
            let translated = display(name)
            return translated != name && fold(translated).contains(wanted)
        }
        guard own.count <= ownNamesLimit else { return nil }
        let blank = display(Expense.noMerchant)
        let noMerchant = blank != Expense.noMerchant && fold(blank).contains(wanted)
        var found = names(containing: word)
        for name in own {
            let before = found
            let stored = filed(as: name)
            found = #Predicate<Expense> { expense in before.evaluate(expense) || stored.evaluate(expense) }
        }
        if noMerchant {
            let before = found
            let none = Expense.noMerchant
            found = #Predicate<Expense> { expense in before.evaluate(expense) || expense.merchant == none }
        }
        return (word, found)
    }

    /// More own names than this for one word and the store isn't asked to narrow.
    private static let ownNamesLimit = 6

    /// An expense whose category or card holds one of the app's own names, as it's stored
    /// (ignoring accents and capitals, as `BuiltInName.shown` does).
    private static func filed(as name: String) -> Predicate<Expense> {
        #Predicate<Expense> { expense in
            (expense.category?.localizedStandardContains(name) ?? false)
                || (expense.card?.localizedStandardContains(name) ?? false)
        }
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// An expense whose merchant, readable name, category or card holds `word`, ignoring
    /// accents and capitals. In pieces: as one expression the CI's compiler gave up on it.
    private static func names(containing word: String) -> Predicate<Expense> {
        let shop = #Predicate<Expense> { expense in
            expense.merchant.localizedStandardContains(word)
                || (expense.displayName?.localizedStandardContains(word) ?? false)
        }
        let filed = #Predicate<Expense> { expense in
            (expense.category?.localizedStandardContains(word) ?? false)
                || (expense.card?.localizedStandardContains(word) ?? false)
        }
        return #Predicate<Expense> { expense in shop.evaluate(expense) || filed.evaluate(expense) }
    }

    /// The oldest expense, one row: how far back the months go.
    static var oldest: FetchDescriptor<Expense> {
        var descriptor = FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date)])
        descriptor.fetchLimit = 1
        return descriptor
    }

    /// Only what the month's numbers read of each row: which one, when, how much, how much
    /// counts, in what and under what. Reading them is also what has the screen redraw when
    /// one is changed in place, or by a merge.
    static func lightPrint(_ rows: [Expense]) -> Int {
        var hasher = Hasher()
        hasher.combine(rows.count)
        for row in rows {
            hasher.combine(row.persistentModelID)
            hasher.combine(row.date)
            hasher.combine(row.amount)
            hasher.combine(row.countedAmount)
            hasher.combine(row.currencyMarker)
            hasher.combine(row.category)
        }
        return hasher.finalize()
    }

    /// The fixed expenses' first charges, with how they repeat: what sets the month's fixed part.
    static func fixedPrint(_ rows: [Expense]) -> Int {
        var hasher = Hasher()
        hasher.combine(lightPrint(rows))
        for row in rows {
            hasher.combine(row.repeatsMonthly)
            hasher.combine(row.repeatsThrough)
            hasher.combine(row.repeatDay)
            hasher.combine(row.repeatRule)
        }
        return hasher.finalize()
    }

    /// The newest `limit` expenses.
    static func newest(_ limit: Int) -> FetchDescriptor<Expense> {
        var descriptor = FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = limit
        return descriptor
    }

}

/// What the month's numbers depend on besides its expenses.
struct MonthInputs: Equatable {
    let viewed: Date
    let now: Date
    let isCurrent: Bool
    let budget: String
    /// When the budget changed (`BudgetHistory`, as stored): which one judges `viewed`.
    var history: String = ""
    let plans: String
    var subscriptions: String = ""
    let currency: String
    let mode: String
    let selectedDay: Int?
    let selectedCategory: CategoryShare?

    /// The same month with nothing tapped: what its numbers depend on.
    var unfiltered: MonthInputs {
        MonthInputs(viewed: viewed, now: now, isCurrent: isCurrent, budget: budget, history: history,
                    plans: plans, subscriptions: subscriptions, currency: currency, mode: mode, selectedDay: nil, selectedCategory: nil)
    }
}

private struct MonthKey: Equatable {
    let inputs: MonthInputs
    let rows: Int
    let originals: Int
    let revision: Int
}

private struct ChargesKey: Equatable {
    let inputs: MonthInputs
    let dismissed: String
    let rows: Int
    let originals: Int
    let stamp: StoreStamp
    let catalog: CategoryCatalog
    let revision: Int
}

private struct NoteKey: Equatable {
    let now: Date
    let primary: String
    let budget: String
    let rows: Int
    let revision: Int
    let reserved: Decimal
}

private struct SearchKey: Equatable {
    let query: String
    let currency: String
    let now: Date
    let stamp: StoreStamp
    let revision: Int
}

/// How the whole store stands, cheaply: it changes when an expense comes or goes.
struct StoreStamp: Equatable {
    let count: Int
    let newest: Date?
}

/// The month's numbers: what a tapped day or category doesn't change.
private struct MonthNumbers {
    let summary: MonthSummary
    let pace: BudgetPace?
    let calendar: MonthCalendar
    let code: MonthCode
    let shares: [CategoryShare]
    let returned: Decimal
    let currencySwitch: String?
}

/// The month on screen, worked out.
struct HomeMonth {
    let summary: MonthSummary
    let pace: BudgetPace?
    let calendar: MonthCalendar
    /// One bar per day under the budget bar, and the figures under it (`MonthCode`).
    let code: MonthCode
    let shares: [CategoryShare]
    let returned: Decimal
    /// Most of this month's payments are in this other currency: offer to add up in it.
    let currencySwitch: String?
    var hasExpenses: Bool
    /// How many the tapped day or category leaves, and what they add up to.
    var shownCount: Int
    var shownTotal: String?
    /// The list: the month, narrowed to the tapped day or category, by day.
    let groups: [DayGroup]

    var withoutRows: HomeMonth {
        HomeMonth(summary: summary, pace: pace, calendar: calendar, code: code, shares: shares, returned: returned,
                  currencySwitch: currencySwitch, hasExpenses: hasExpenses, shownCount: shownCount,
                  shownTotal: shownTotal, groups: [])
    }
}

/// A search's results, by day.
struct HomeSearch {
    let count: Int
    /// What the results add up to, «$234.50»; `nil` with none.
    let total: String?
    let groups: [DayGroup]
}

/// The categories someone made (their icons), the ones hidden from the choices, the cards'
/// icons and the colors of both.
struct CategoryCatalog: Equatable {
    let custom: [LabeledIcon]
    let hidden: [String]
    var sources: [LabeledIcon] = []
    var colors: CatalogColors = .empty

    static let empty = CategoryCatalog(custom: [], hidden: [])

    func icon(for category: String) -> String { CategoryStyle.icon(for: category, custom: custom) }
    func sourceIcon(for card: String) -> String { PaymentChoices.icon(for: card, sources: sources) }

    /// The categories a long press offers: the usual ones, yours and the expense's own.
    func choices(for expense: Expense) -> [String] {
        CategoryStyle.offered(known: [], custom: custom, current: expense.category ?? "", hidden: hidden)
    }
}

/// Where the carousel's two pages stand (owner, 2026-10-30, «brusca»: a finger and an animation
/// took turns moving them, and the glide stopped dead or snapped back). Now one thing moves them:
/// they follow the finger anywhere at the top of the screen and, when it lets go, glide on at its
/// speed to the page it was headed for. Its own object, so only the carousel redraws while it moves.
@MainActor @Observable
final class CarouselMotion {
    static let pageCount = 2
    /// The page they rest on, or glide to.
    var page = 0
    /// How far a finger has pulled them from `page`, in points (left is negative).
    var drag: CGFloat = 0
    /// One page's width, measured by the carousel.
    var width = CGFloat.zero
    /// Goes up each time they land on another page, for the tick.
    var landings = 0

    /// 0 on the boleto, 1 on the calendar, in between while they move; past either end the
    /// finger pulls against resistance.
    var progress: CGFloat {
        guard width > 0 else { return CGFloat(page) }
        let raw = CGFloat(page) - drag / width
        let last = CGFloat(Self.pageCount - 1)
        if raw < 0 { return raw * Theme.Size.pageEdgeResistance }
        if raw > last { return last + (raw - last) * Theme.Size.pageEdgeResistance }
        return raw
    }

    /// The finger let go after moving `dx` at `velocity` (points per second): a short swipe or a
    /// flick turns the page toward where the finger went; a flick back the other way wins.
    func release(_ dx: CGFloat, velocity: CGFloat, reduceMotion: Bool) {
        let flick = abs(velocity) >= Theme.Size.pageSwipeVelocity
        let swiped = abs(dx) >= Theme.Size.pageSwipeDistance
        var target = page
        if flick || swiped { target += (flick ? velocity : dx) < 0 ? 1 : -1 }
        go(to: min(max(target, 0), Self.pageCount - 1), velocity: velocity, reduceMotion: reduceMotion)
    }

    /// Glides to `target` from wherever the pages are, leaving at the finger's speed when it is
    /// headed there (none from a tapped dot).
    func go(to target: Int, velocity: CGFloat = 0, reduceMotion: Bool) {
        let distance = (CGFloat(target) - progress) * width
        // In page-distances per second; positive only when the finger was going that way.
        let speed = abs(distance) > 1 ? max(-velocity / distance, 0) : 0
        if target != page { landings += 1 }
        withAnimation(reduceMotion ? nil : Theme.Motion.pageGlide(velocity: speed)) {
            page = target
            drag = 0
        }
    }
}
