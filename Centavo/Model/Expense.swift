import CentavoCore
import Foundation
import SwiftData

/// One card payment captured from Apple Wallet (or entered by hand).
///
/// Every stored property has a default or is optional: that is what iCloud (CloudKit) asks of
/// a model before it will sync it. The defaults are never used by the app itself.
@Model
final class Expense {
    var amount: Decimal = 0
    var currencyMarker: String?
    var merchant: String = ""
    var card: String?
    var date: Date = AppClock.now
    /// Free text, remembered per merchant by `CategoryMemory`. Optional on purpose:
    /// a payment Wallet just captured hasn't been filed anywhere yet.
    var category: String?
    /// The amount text exactly as Wallet sent it, kept so a parsing bug is recoverable.
    var rawAmount: String?
    /// The whole Wallet notification as Atajos handed it over, so a misread merchant can be
    /// traced to the real text. Optional: a lightweight, CloudKit-safe addition.
    var rawNotice: String?
    /// Where the iPhone was when it was logged (see `PaymentPlace`), and that place's name,
    /// looked up the first time the expense is opened. Optional: CloudKit-safe additions.
    var latitude: Double?
    var longitude: Double?
    var placeName: String?
    /// A fixed expense (rent, a subscription) that logs itself again every month. Set on the
    /// original only. Optional, so adding it is a lightweight migration.
    var repeatsMonthly: Bool?
    /// On the original: the last month already logged, so a copy deleted by hand stays gone.
    var repeatsThrough: Date?
    /// On the original: the day of the month it repeats on, when the original's own date had
    /// to fall earlier (set up on the 31st in a 30-day month).
    var repeatDay: Int?
    /// On the original: how often it comes back (`RepeatRule.stored`). `nil` is every month,
    /// which is what every fixed expense from before this existed is.
    var repeatRule: String?
    /// On a copy: logged by itself from a fixed expense.
    var isRepeat: Bool?
    /// On the original: its own id, so two fixed expenses that look the same («Colegio», $5,000
    /// twice) each get their copy. Optional: a lightweight, CloudKit-safe addition (2026-11-02).
    var fixedID: String?
    /// On a copy: the `fixedID` of the original it repeats. `nil` on copies from before.
    var fixedOf: String?
    /// A Wallet payment identical to another one minutes before (`CaptureGuard`): kept, marked
    /// «¿repetida?» until it's confirmed or deleted. `nil` is a normal expense (2026-11-02).
    var maybeRepeated: Bool?
    /// How the merchant reads on screen («Taquería El Güero» for «CLIP*MX TAQ GUERO 02»).
    /// Only for showing: `merchant` keeps what Wallet sent, for the CSV and the memory.
    var displayName: String?
    /// Where `category` came from when nobody chose it: `suggestedCategory` for the on-device
    /// model's guess. `nil` is a category someone chose (or one from before this existed).
    var categorySource: String?
    /// How much counts toward the budget and every total (`CountedAmount`): `nil` is all of it,
    /// as every expense from before this existed; `0` is «No cuenta». A share in between is kept
    /// for later. `amount` stays the real amount. Optional: a lightweight, CloudKit-safe addition.
    var countedAmount: Decimal?
    /// Why it doesn't count (`UncountedReason.rawValue`). Kept when it counts again, so turning
    /// «No cuenta» back on brings the same reason. Optional, like the above.
    var uncountedReason: String?

    static let suggestedCategory = "sugerida"
    /// Someone took the category off on purpose: nothing suggests one again.
    static let clearedCategory = "ninguna"

    /// Fixed: the original or one of its copies.
    var isFixed: Bool { repeatsMonthly == true || isRepeat == true }

    /// Captured from Apple Wallet: it keeps what it sent.
    var cameFromWallet: Bool { rawAmount != nil || rawNotice != nil }

    /// How often a fixed expense comes back. `repeatsMonthly` keeps its old name: it means
    /// «repeats», at whatever rule this says.
    var rule: RepeatRule { RepeatRule(stored: repeatRule) }

    /// The name the screen shows.
    var shownName: String { displayName ?? Self.shownMerchant(merchant) }

    /// What a payment with no shop is saved as. Stored data, always in Spanish (2026-11-18, the
    /// app in English): deduplication, the merchant memory and the CSV match on it.
    static let noMerchant = "Sin comercio"

    /// A stored merchant as the person reads it: `noMerchant` in the iPhone's language, any
    /// other as it came (2026-11-18: an iPhone in English read «Sin comercio»).
    static func shownMerchant(_ stored: String) -> String {
        guard stored == noMerchant else { return stored }
        return String(localized: "Sin comercio", comment: "An expense saved without a merchant name (stored in Spanish, shown translated)")
    }

    /// A category the model suggested and nobody confirmed yet.
    var hasSuggestedCategory: Bool { category != nil && categorySource == Self.suggestedCategory }

    /// What adds up: the amount, or none of it when it doesn't count.
    var counted: Decimal { CountedAmount.effective(amount: amount, counted: countedAmount) }

    /// «No cuenta»: in the list with its amount, but in no total.
    var isUncounted: Bool { CountedAmount.isUncounted(countedAmount) }

    /// Why it doesn't count, if it was said.
    var reason: UncountedReason? { UncountedReason(rawValue: uncountedReason ?? "") }

    /// Leaves it out of the budget, for `reason`.
    func markUncounted(_ reason: UncountedReason) {
        countedAmount = 0
        uncountedReason = reason.rawValue
    }

    /// Counts in full again. The reason stays, for if it is left out once more.
    func markCounted() {
        countedAmount = nil
    }

    /// As every total sees it: the screen, Siri and the notice all add up this, so they can
    /// never disagree. The only place an `ExpenseAmount` is made from an expense.
    var asAmount: ExpenseAmount {
        ExpenseAmount(value: counted, currencyMarker: currencyMarker, date: date, category: category,
                      excluded: CountedAmount.excluded(amount: amount, counted: countedAmount))
    }

    /// As a search sees it.
    var searchable: SearchableExpense {
        // A search for «No merchant» finds the ones saved as «Sin comercio» (2026-11-18).
        let placeholder: String? = merchant == Self.noMerchant ? Self.shownMerchant(merchant) : nil
        let readable = displayName ?? placeholder
        return SearchableExpense(merchant: merchant, readableName: readable, category: category,
                                 card: card, amount: amount, date: date, isUncounted: isUncounted)
    }

    /// As the category rule sees it: a suggestion is shown but never remembered as a choice.
    var categorized: CategorizedExpense {
        CategorizedExpense(merchant: merchant, category: category, date: date,
                           isSuggested: hasSuggestedCategory)
    }

    init(amount: Decimal, currencyMarker: String? = nil, merchant: String,
         card: String? = nil, date: Date = AppClock.now, category: String? = nil,
         rawAmount: String? = nil) {
        self.amount = amount
        self.currencyMarker = currencyMarker
        self.merchant = merchant
        self.card = card
        self.date = date
        self.category = category
        self.rawAmount = rawAmount
    }
}

enum Store {
    /// The on-device store, opened once. Kept as a result, not forced open: if the file is
    /// damaged or the disk is full, the app explains it instead of crashing at launch on
    /// every launch, forever.
    ///
    /// It also syncs to the person's private iCloud when the app is signed with the iCloud
    /// entitlement (SwiftData picks the container up from it). Signed without it, as with a
    /// free developer account, it is the same store, only on the phone.
    ///
    /// A failure is remembered too, until `retry()`: every screen and intent of one launch
    /// gets the same answer, and the store is never opened twice.
    static var opened: Result<ModelContainer, Error> {
        openLock.lock()
        defer { openLock.unlock() }
        if let result = openedResult { return result }
        let result = open()
        openedResult = result
        return result
    }

    /// «Intentar otra vez» (2026-11-11): opens the store again without closing the app, only
    /// if it failed before. One that's open is handed back as it is, never opened a second
    /// time (two containers on one file is how data gets damaged).
    @discardableResult
    static func retry() -> Result<ModelContainer, Error> {
        openLock.lock()
        defer { openLock.unlock() }
        if let result = openedResult, case .success = result { return result }
        let result = open()
        openedResult = result
        return result
    }

    /// Where the expenses live: SwiftData's own default file («default.store»), with its
    /// journal next to it. Only read to copy the files out when the store doesn't open.
    static var url: URL { ModelConfiguration().url }

    private static let openLock = NSLock()
    nonisolated(unsafe) private static var openedResult: Result<ModelContainer, Error>?
    #if DEBUG
    nonisolated(unsafe) private static var attempts = 0
    #endif

    /// Only ever called with `openLock` held.
    private static func open() -> Result<ModelContainer, Error> {
        Result {
            #if DEBUG
            attempts += 1
            let arguments = ProcessInfo.processInfo.arguments
            // `-centavo-broken-store-una-vez`: only the first try fails, to see «Intentar otra vez» work.
            let failsNow = DemoData.isBrokenStoreRequested
                && !(attempts > 1 && arguments.contains("-centavo-broken-store-una-vez"))
            if failsNow {
                // `-centavo-broken-store-sin-espacio`: the failure a full phone gives.
                if arguments.contains("-centavo-broken-store-sin-espacio") {
                    throw CocoaError(.fileWriteOutOfSpace)
                }
                throw DemoData.DemoError.brokenStore
            }
            if DemoData.isRequested { return try DemoData.makeContainer() }
            #endif
            CloudImport.watch()
            let container = try ModelContainer(for: Expense.self)
            PairedSave.recover(in: ModelContext(container))
            return container
        }
    }

    /// The demo modes start clean and must not pull a real budget from iCloud.
    static var syncsBudget: Bool {
        #if DEBUG
        return !DemoData.isRequested
        #else
        return true
        #endif
    }

    /// The store for an App Intent: the one this launch opened or, if that failed, one more
    /// try (2026-11-18). A failure before the first unlock or with the disk full a moment is
    /// remembered for the whole process (`opened`), and Siri runs where nobody can tap «Intentar
    /// de nuevo»: without this, every intent but the Wallet ones stayed failing until the app
    /// was closed. `retry()` never opens it twice.
    static var forIntent: ModelContainer? {
        if let container = try? opened.get() { return container }
        noteFailedOutOfSight()
        return try? retry().get()
    }

    /// Whether an App Intent found the store failing since the app last looked (2026-11-18). It
    /// is how a failure before the first unlock looks: Wallet ran the automation with the phone
    /// still locked, and the error screen stayed up after unlocking until «Intentar otra vez».
    /// The app tries again by itself when it comes to the front (`CentavoApp`); a failure the
    /// app met on its own, in sight, still waits for the button.
    static func takeFailedOutOfSight() -> Bool {
        openLock.lock()
        defer { openLock.unlock() }
        let failed = failedOutOfSight
        failedOutOfSight = false
        return failed
    }

    private static func noteFailedOutOfSight() {
        openLock.lock()
        defer { openLock.unlock() }
        failedOutOfSight = true
    }

    nonisolated(unsafe) private static var failedOutOfSight = false

    /// For code with no screen to show an error on (the App Intent).
    static var container: ModelContainer {
        get throws { try opened.get() }
    }
}
