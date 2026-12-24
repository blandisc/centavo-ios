import CentavoCore
import CoreLocation
import Foundation
import SwiftData

/// What happened to a payment the Wallet automation handed over.
enum CaptureOutcome: Equatable {
    case saved(merchant: String)
    /// Saved, but identical to a Wallet payment saved minutes before: marked «¿repetida?» to
    /// confirm or delete (2026-11-02). Never dropped: two equal coffees are two coffees.
    case maybeRepeated(merchant: String)
    /// Wallet sent a zero amount, almost certainly a glitch.
    case empty
    /// The amount text could not be read as money.
    case unreadable
}

/// Saves one payment from the Shortcuts "Transaction" automation. It lives apart from the
/// App Intent so it can be tested with an in-memory store.
enum ExpenseRecorder {
    /// A merchant name longer than this is not a name, it is noise.
    static let maxMerchantLength = 120

    static func record(
        amountText: String,
        merchant: String?,
        card: String?,
        amount: ParsedAmount? = nil,
        rawNotice: String? = nil,
        place: CLLocationCoordinate2D? = nil,
        in context: ModelContext,
        primary: String? = CurrencyPreference.chosen,
        rules: CategoryRules = UserCatalog.categoryRules,
        hidden: [String] = UserCatalog.notAutoAssigned,
        renames: MerchantRenames = UserCatalog.merchantRenames,
        cardRenames: MerchantRenames = UserCatalog.cardRenames,
        now: Date = AppClock.now,
        saved: ((Expense) -> Void)? = nil
    ) throws -> CaptureOutcome {
        // The amount a notice already read (`amount`) is used as is: reading its text a second
        // time lost thousands written with «'» or a thin space. Usually just the amount;
        // `CaptureText` also finds it when the whole payment came.
        guard let parsed = amount ?? CaptureText.amount(in: amountText) else { return .unreadable }
        // The automation is alive, whatever happens to this payment after (a duplicate, or
        // deleted later by hand).
        WalletWatch.noteArrival(now)

        let name = merchant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sent = name.isEmpty ? Expense.noMerchant : String(name.prefix(maxMerchantLength))
        // A merchant renamed by hand comes back with its new name (`MerchantRules`: the rule
        // is found by the text Wallet sends; its category, below, by the name it ends up with).
        let renamed = MerchantRules.applied(to: sent, renames: renames, categories: rules).name
        let merchantName = renamed ?? sent
        // A card that is only spaces is no card: it would print as an empty gap in the ledger.
        // A card renamed in «Pagos y categorías» comes back with its new name.
        let cardName = card.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.map { cardRenames.name(for: $0) ?? $0 }
        let cleanCard = (cardName?.isEmpty ?? true) ? nil : cardName

        // A bare «$» is the main currency of today, kept as its code (2026-11-02).
        // Before a main currency is chosen it stays «$», to be pinned once it is.
        let currency = primary.map { CurrencyResolver.pinned(parsed.currencyMarker, primary: $0) } ?? parsed.currencyMarker

        // The same payment may come through both automations, each with its own text: one with
        // the notice (`rawNotice`) and one without is compared by amount and currency alone.
        let repeated: Bool
        switch CaptureGuard.check(amount: parsed.value, merchant: merchantName, card: cleanCard,
                                  at: now, recent: recentCaptures(before: now, in: context),
                                  currency: currency, fromNotice: rawNotice != nil) {
        case .empty: return .empty
        case .duplicate: repeated = true
        case .save: repeated = false
        }

        let before = remembered(for: merchantName, in: context, rules: rules, hidden: hidden, now: now)
        let expense = Expense(
            amount: parsed.value,
            currencyMarker: currency,
            merchant: merchantName,
            card: cleanCard,
            date: now,
            category: before.category,
            rawAmount: amountText
        )
        expense.rawNotice = rawNotice
        expense.latitude = place?.latitude
        expense.longitude = place?.longitude
        before.apply(to: expense, withName: true)
        if let renamed { expense.displayName = renamed }
        // Only what Wallet sends gets a cleaner reading: a name someone typed is theirs.
        if expense.displayName == nil { expense.displayName = MerchantName.readable(merchantName) }
        if repeated { expense.maybeRepeated = true }
        context.insert(expense)
        do { try context.save() } catch { context.rollback(); throw error }
        saved?(expense)
        return repeated ? .maybeRepeated(merchant: merchantName) : .saved(merchant: merchantName)
    }

    /// Where the iPhone was, added after the payment is already saved: waiting for a fix first
    /// could let Atajos stop the app with the payment still unsaved.
    ///
    /// The position takes up to eight seconds: an expense deleted meanwhile (by hand, or by a
    /// restored backup) is left alone, since writing on a deleted row crashes (2026-12-22).
    @MainActor
    static func addPlace(to expense: Expense, by way: PlaceNote.Way, in context: ModelContext,
                         find: () async -> PaymentPlace.Found = { await PaymentPlace.find() }) async {
        guard expense.modelContext != nil, !expense.isDeleted else { return }
        // Read before waiting: a deleted row can't be read.
        // And what the iPhone allowed as it started: the app may be opened in between.
        var note = PlaceNote(expense: expense.date, way: way)
        switch await find() {
        case .missing(.off): return
        case .missing(let why): note.reason = why
        case .place(let place): note.reason = write(place, on: expense, in: context)
        }
        note.keep()
    }

    private static func write(_ place: CLLocationCoordinate2D, on expense: Expense, in context: ModelContext) -> PlaceNote.Reason? {
        guard expense.modelContext != nil, !expense.isDeleted else { return .gone }
        expense.latitude = place.latitude
        expense.longitude = place.longitude
        do { try context.save() } catch { return .notSaved }
        return nil
    }

    /// Captures kept before «$» was saved as its currency: each one is pinned once to today's
    /// main currency, the one they were being read in. Safe to run on every launch.
    @discardableResult
    static func pinBareDollars(in context: ModelContext, primary: String? = CurrencyPreference.chosen) throws -> Int {
        // No main currency chosen yet (a new phone, before iCloud brings it): nothing to pin to.
        guard let primary else { return 0 }
        // Typed and in stages: inline, the CI's compiler took over 500 ms on it (2026-11-22).
        let dollar: String? = "$"
        let bare = #Predicate<Expense> { expense in
            expense.currencyMarker == nil || expense.currencyMarker == dollar
        }
        let rows = try context.fetch(FetchDescriptor<Expense>(predicate: bare))
        var pinned = 0
        for expense in rows where CurrencyResolver.isAmbiguous(expense.currencyMarker) {
            expense.currencyMarker = CurrencyResolver.pinned(expense.currencyMarker, primary: primary)
            pinned += 1
        }
        if pinned > 0 {
            do { try context.save() } catch { context.rollback(); throw error }
        }
        return pinned
    }

    /// Where `repairBankMerchants` left off: the moment of its last run and the cards it knew.
    static let repairedUntilKey = "repairedBankMerchantsUntil"
    static let repairedCardsKey = "repairedBankMerchantsCards"

    /// Wallet captures saved with the bank as the merchant, read again from the notice they
    /// kept. Only the bank's own lines are touched: a name someone typed is not a bank.
    ///
    /// It runs on every return to the app, so it only reads what came since its last run
    /// (kept in `defaults`); a change in the list of cards reads everything again, since a new
    /// card may make an old line readable. `defaults: nil` reads everything and keeps no mark.
    @discardableResult
    static func repairBankMerchants(in context: ModelContext,
                                    knownCards: [String] = UserCatalog.sourceNames,
                                    defaults: UserDefaults? = .standard,
                                    now: Date = AppClock.now) throws -> Int {
        let cards = knownCards.joined(separator: "\n")
        let since: Date? = defaults?.string(forKey: repairedCardsKey) == cards
            ? defaults?.object(forKey: repairedUntilKey) as? Date : nil
        let descriptor: FetchDescriptor<Expense>
        if let since {
            descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.rawNotice != nil && $0.date >= since })
        } else {
            descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.rawNotice != nil })
        }
        var fixed = 0
        for expense in try context.fetch(descriptor) {
            guard let raw = expense.rawNotice,
                  WalletNotice.looksLikeCard(expense.merchant, knownCards: knownCards),
                  let read = WalletNotice.parse(raw, knownCards: knownCards),
                  let merchant = read.merchant, merchant != expense.merchant else { continue }
            // A name someone wrote (in the sheet, or remembered from one) is theirs: the line is
            // left as it is, merchant included (2026-11-02, second audit).
            let wasReadable = expense.displayName == nil
                || expense.displayName == MerchantName.readable(expense.merchant)
            guard wasReadable else { continue }
            if expense.card == nil || expense.card == "" { expense.card = read.card ?? expense.merchant }
            expense.merchant = String(merchant.prefix(maxMerchantLength))
            expense.displayName = MerchantName.readable(expense.merchant)
            fixed += 1
        }
        if fixed > 0 {
            do { try context.save() } catch { context.rollback(); throw error }
        }
        // Only once it all went through: a failed save reads the same lines next time.
        defaults?.set(now, forKey: repairedUntilKey)
        defaults?.set(cards, forKey: repairedCardsKey)
        return fixed
    }

    /// A payment told to Siri or the Action button: how much and where, nothing else.
    ///
    /// Not a Wallet capture, so the raw text is not kept and nothing is treated as a repeat
    /// (two coffees in a row are two coffees). A word for a currency ("89 pesos") is ignored,
    /// as in the expense sheet, so the expense stays in the month's total.
    static func recordByHand(
        amountText: String,
        merchant: String,
        card: String? = nil,
        category: String? = nil,
        in context: ModelContext,
        primary: String = CurrencyPreference.current,
        rules: CategoryRules = UserCatalog.categoryRules,
        hidden: [String] = UserCatalog.notAutoAssigned,
        now: Date = AppClock.now
    ) throws -> CaptureOutcome {
        guard let parsed = AmountParser.parse(amountText) else { return .unreadable }
        guard parsed.value != 0 else { return .empty }
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchantName = name.isEmpty ? Expense.noMerchant : String(name.prefix(maxMerchantLength))
        // A category said out loud is a choice: it beats the memory, and no history is read.
        let said = category?.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = (said?.isEmpty ?? true)
            ? remembered(for: merchantName, in: context, rules: rules, hidden: hidden, now: now)
            : Remembered(category: said)
        let expense = Expense(
            amount: parsed.value,
            currencyMarker: spokenCurrency(parsed.currencyMarker, primary: primary),
            merchant: merchantName,
            card: card,
            date: now,
            category: before.category
        )
        before.apply(to: expense, withName: false)
        context.insert(expense)
        // A failed save leaves nothing behind: Siri already said it failed, and a later save of
        // the same context would otherwise write it after all (and the person would add it again).
        do { try context.save() } catch { context.rollback(); throw error }
        return .saved(merchant: merchantName)
    }

    /// «Borrar el último gasto»: the newest expense up to now. A fixed expense (rent, a
    /// subscription) is left out: deleting it by voice would quietly stop or skip it.
    static func lastLogged(in context: ModelContext, now: Date = AppClock.now) throws -> Expense? {
        var descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.date <= now },
                                                  sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = lastLoggedLookahead
        return try context.fetch(descriptor).first { !$0.isFixed }
    }

    /// How many of the newest expenses `lastLogged` looks through to skip the fixed ones.
    private static let lastLoggedLookahead = 50

    /// What Siri heard as a currency, as an ISO code: "20 dólares" is USD, "89 pesos" or no
    /// word at all is the month's currency. A code or symbol it recognizes is kept.
    ///
    /// The English words too (2026-11-18, the app in English): Siri asks for «dollars» there,
    /// and «20 dollars» was saved as 20 pesos. The spaces of «US dollars» are already gone in
    /// the marker (`AmountParser`), so it arrives as «usdollars».
    static func spokenCurrency(_ marker: String?, primary: String) -> String {
        let word = (marker ?? "").lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .trimmingCharacters(in: .whitespaces)
        if dollarWords.contains(where: { word.hasPrefix($0) }) { return "USD" }
        if word.hasPrefix("euro") { return "EUR" }
        if word.hasPrefix("peso") { return "MXN" }
        if let marker, CurrencyResolver.recognizes(marker),
           let code = CurrencyResolver.isoCode(for: marker, primary: primary) {
            return code
        }
        return primary
    }

    /// How «dollars» starts when said: in Spanish, in English, and the slang Siri writes down.
    private static let dollarWords = ["dolar", "dollar", "usdollar", "buck"]

    /// Wallet payments saved in the last few minutes, the only ones a repeat could match. One
    /// written by hand never makes a capture look repeated.
    private static func recentCaptures(before now: Date, in context: ModelContext) -> [RecentCapture] {
        let since = now.addingTimeInterval(-CaptureGuard.duplicateWindow)
        let descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= since && $0.rawAmount != nil })
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.map {
            RecentCapture(amount: $0.amount, merchant: $0.merchant, card: $0.card, date: $0.date,
                          currency: $0.currencyMarker, fromNotice: $0.rawNotice != nil,
                          markedRepeated: $0.maybeRepeated == true)
        }
    }

    /// What a merchant was filed and shown as before, so a captured payment lands in the
    /// right place without anyone touching the app.
    struct Remembered {
        var category: String?
        /// The category is the model's suggestion from last time, still unconfirmed.
        var isSuggested = false
        /// The readable name it was shown with last time.
        var name: String?

        /// `withName` only for what Wallet sends: a name someone typed or said reads as they wrote it.
        func apply(to expense: Expense, withName: Bool) {
            if isSuggested { expense.categorySource = Expense.suggestedCategory }
            if withName, let name { expense.displayName = name }
        }
    }

    /// How far back a captured payment looks to remember a merchant: a year, and at most this
    /// many expenses, newest first. Captures run in the background with little time and the
    /// history grows every month; a merchant last seen over a year ago starts over (an explicit
    /// rule still wins, it does not come from the history).
    static let memoryMonths = 12
    static let memoryLimit = 2_000

    private static func remembered(for merchant: String, in context: ModelContext,
                                   rules: CategoryRules, hidden: [String], now: Date) -> Remembered {
        let since = Calendar.current.date(byAdding: .month, value: -memoryMonths, to: now) ?? now
        var descriptor = FetchDescriptor<Expense>(predicate: #Predicate { $0.date >= since },
                                                  sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = memoryLimit
        // Only what is read here: a capture has little time, and each whole row also carries the
        // Wallet notice it came from.
        descriptor.propertiesToFetch = [\.merchant, \.category, \.date, \.categorySource, \.displayName]
        guard let history = try? context.fetch(descriptor) else { return Remembered() }
        let key = UserCatalog.fold(merchant)
        let sameMerchant = history.filter { UserCatalog.fold($0.merchant) == key }
        let name = sameMerchant.first?.displayName
        // What you filed this merchant under before; failing that, the catalog's guess.
        if let category = CategoryMemory.suggestion(for: merchant, rules: rules,
                                                    history: history.map(\.categorized), hidden: hidden) {
            return Remembered(category: category, name: name)
        }
        // What you decided here (none, or a category since hidden) beats an old model guess.
        guard rules.choice(for: merchant) == nil else { return Remembered(name: name) }
        // Failing both, what the on-device model suggested last time, still as a suggestion.
        let suggested = sameMerchant.first { expense in
            expense.hasSuggestedCategory && !hidden.contains { UserCatalog.same($0, expense.category ?? "") }
        }
        return Remembered(category: suggested?.category, isSuggested: suggested != nil, name: name)
    }
}

/// A rule of «Lo que recuerdo» applied to expenses already saved, when the owner asks for it.
extension MerchantBackfill {
    /// The ones among `expenses` it would change, each with what changes. Fixed expenses and
    /// their copies follow their plan and are left out; so is one deleted meanwhile.
    func pending(in expenses: [Expense]) -> [(expense: Expense, change: Change)] {
        expenses.compactMap { expense in
            guard expense.modelContext != nil, !expense.isDeleted, !expense.isFixed,
                  let change = change(merchant: expense.merchant, category: expense.category,
                                      isSuggested: expense.hasSuggestedCategory) else { return nil }
            return (expense, change)
        }
    }

    /// Writes `change` on `expense`, as the expense sheet would. The caller saves, once, and
    /// rolls back if that fails.
    static func apply(_ change: Change, to expense: Expense) {
        if let name = change.name {
            expense.merchant = name
            expense.displayName = name
        }
        if let category = change.category {
            expense.category = category
            // Asked for by the owner: theirs, no longer a suggestion.
            expense.categorySource = nil
        }
    }

    /// «Cambiar también el otro gasto», «Cambiar también los otros 6 gastos».
    static func offer(_ count: Int) -> String {
        if count == 1 { return String(localized: "Cambiar también el otro gasto") }
        let shown = count.formatted(.number.locale(Locale(identifier: "es_MX")))
        return String(localized: "Cambiar también los otros \(shown) gastos")
    }
}
