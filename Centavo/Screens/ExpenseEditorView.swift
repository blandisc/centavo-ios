import CentavoCore
import MapKit
import SwiftData
import SwiftUI

/// Sheet to add a manual expense (`expense == nil`) or correct an existing one.
///
/// The common first (2026-10-29): amount with its currency, merchant, category, card. What is
/// rarely touched (the type, the date, «Se repite», where) waits in «Más detalles», which opens
/// by itself when the expense already has one of those set.
struct ExpenseEditorView: View {
    let expense: Expense?
    /// Where a new expense's date starts (the end of the month being browsed); `nil` is now.
    var initialDate: Date?
    /// What a new expense starts filled with: a Wallet payment the capture couldn't write down
    /// (`PendingPayment.prefill`). What it doesn't know keeps the sheet's own start.
    var prefill: ExpensePrefill?
    /// How the list deletes, so «Deshacer» works from here too. Without it, a plain delete.
    var onDelete: ((Expense) -> Void)?
    /// Called once a new expense is saved, and only then (never on «Cancelar» or a failed save).
    var onSave: ((PersistentIdentifier) -> Void)?
    /// «Hoy»'s new expense: what is typed is kept while the app is away, in case iOS closes it,
    /// and the sheet opens with it next time (`ExpenseDraft`, 2026-11-19). Not for a pending
    /// payment being written down: that payment is still kept, and saved from a draft it would
    /// stay pending and be logged twice.
    var keepsDraft = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    /// Saved, or «Cancelar» / «Descartar» said: the draft is gone and nothing is kept again.
    @State private var draftDone = false
    /// `keepsDraft` as it was when the sheet opened, kept for the sheet's whole life: the parent
    /// works it out from the pending payment, which it clears as the sheet goes down, and a
    /// payment's sheet closing read as «Hoy»'s and left a draft (independent review, 2026-11-19).
    @State private var draftsAtOpen: Bool?
    @State private var amountText = ""
    /// The amount as the sheet showed it on opening: left as it was, the amount isn't rewritten
    /// (0.125 shown as «0.13» became 0.13 when only the category changed).
    @State private var loadedAmountText: String?
    /// What a new expense's sheet held once it opened (after `prefill`, if any, filled it): it
    /// has changes only once the person touches something, so «Cancelar» on a sheet nobody
    /// touched just closes. Kept for every new one, not only a prefilled one: a currency, a
    /// date or «Se repite» changed alone closed without asking (2026-11-18).
    @State private var openedState: String?
    /// The expense's currency. New ones start in the month's currency.
    @State private var currency = CurrencyPreference.current
    /// A refund is saved as a negative amount (the decimal pad has no minus key).
    @State private var isRefund = false
    /// Counts toward the budget unless «No cuenta» is on.
    @State private var counts = true
    /// Why it doesn't count; kept while «Tipo» goes back and forth.
    @State private var reason = UncountedReason.reimbursed
    @State private var merchant = ""
    @State private var card = ""
    @State private var category = ""
    @State private var date = AppClock.now
    /// The date was picked (by hand). A new one left alone is saved at the
    /// moment of «Guardar»: opened at 23:58 on the 31st and saved after midnight, it landed in
    /// the month that had ended and seemed lost (2026-11-18).
    @State private var dateChosen = false
    /// «Cuándo»'s calendar, for a day other than yesterday or today (owner, 2026-12-10).
    @State private var showsCalendar = false
    /// The date is only the one proposed for the month being browsed (its last second, from
    /// «+» in a past month), not picked: «Se repite» doesn't take its day and hour (2026-11-19).
    @State private var dateProposed = false
    @State private var repeatsMonthly = false
    /// How often it comes back, once «Se repite» is on.
    @State private var rule = RepeatRule.monthly
    /// «¿Cómo se anota?», once «Se repite» is on.
    @State private var how = HowNoted.alone
    /// What the expense was to what repeats when the sheet opened.
    @State private var repeatState = RepeatSwitch.State.off
    /// «Avisarme antes».
    @State private var notice = NoticeChoice()
    @State private var loadedRule = RepeatRule.monthly
    /// «Juntar también los pagos anteriores», and the days of the ones there are.
    @State private var takesEarlier = false
    @State private var earlierDays: [Date] = []
    /// Something that repeats already has this name.
    @State private var takenName: String?
    @State private var confirmingDelete: Expense?
    /// «Borrar gasto» on a fixed expense still repeating: its own question, which says it stops.
    @State private var confirmingFixedDelete: Expense?
    @State private var confirmingStop = false
    /// «Se repite» turned off on a fixed expense still repeating, and «Dejar de repetir» said
    /// yes to: «Guardar» goes on and stops it as that button does (2026-11-18).
    @State private var stopConfirmed = false
    /// A new expense already saved: a second tap on «Guardar» while the sheet goes down saved
    /// it twice (2026-11-18).
    @State private var savedOnce = false
    /// «Cancelar» or a swipe down with something changed: «¿Descartar cambios?».
    @State private var askingDiscard = false
    /// A save that didn't go through: said, and the sheet stays open with what was typed.
    @State private var saveProblem: SaveProblem?
    /// «Más detalles»: open by itself when the expense has something set there.
    @State private var showsDetails = false
    /// «Ver todas»: the whole category list instead of the short one.
    @State private var showsAllCategories = false
    /// «Ver menos» fading the rest before their room closes.
    @State private var fadingCategories = false
    @FocusState private var amountFocused: Bool
    @FocusState private var merchantFocused: Bool
    /// The keyboard went with a drag: the form stays where the finger leaves it.
    @State private var draggedAway = false
    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.hiddenCategoriesKey) private var storedHidden = ""
    @AppStorage(UserCatalog.categoryRulesKey) private var storedRules = ""
    @AppStorage(UserCatalog.categoryColorsKey) private var storedCategoryColors = ""
    @AppStorage(UserCatalog.sourceColorsKey) private var storedSourceColors = ""
    @AppStorage(UserCatalog.sourcesKey) private var storedSources = ""
    @AppStorage(UserCatalog.defaultSourceKey) private var defaultSource = ""
    @State private var creating: Creating?
    /// Said when what was pasted in the amount had a currency that isn't one, or no amount at
    /// all. It goes when the currency is picked or the amount is typed
    /// again (`PasteNote.clears`; 2026-11-18: picking the currency left it in view).
    @State private var pasteProblem: PasteNote?
    /// «Devolución» was turned on by a paste with a minus: a paste without one turns it off.
    @State private var refundFromPaste = false
    /// The VoiceOver line for a category filled in from the merchant, waiting for typing to settle.
    @State private var categoryAnnouncement: Task<Void, Never>?
    /// Today as the main screen measures it, read once as the sheet opens; `nil` without a budget.
    @State private var todayPace: BudgetPace?
    /// How many other expenses «Cambiar también los otros» would change, worked out once typing
    /// settles, not on every drawing of the sheet (2026-11-18: hundreds of them, every key).
    @State private var pendingOthers = 0
    /// «Dejar de repetir» done on a copy with changes still to save: the sheet stays open.
    @State private var stoppedHere = false
    /// A short sheet (the iPhone Duo's, the iPhone SE's): less air, so the categories
    /// show over the keyboard (D2, 2026-12-23).
    @State private var isShort = false

    // Read once when the sheet opens, or when «Comercio» changes: rebuilding them from the
    // whole history on every key typed was felt with thousands of expenses (audit R10).
    @AppStorage(BudgetStore.key) private var storedBudget = ""
    @State private var pastExpenses: [CategorizedExpense] = []
    /// The merchants of `pastExpenses`, folded once for the suggestions.
    @State private var merchantIndex = MerchantSuggestions.Index()
    @State private var knownCategories: [String] = []
    @State private var knownCards: [String] = []
    @State private var merchantMatches: [String] = []
    /// The category you chose for what is typed in «Comercio», if you ever did.
    @State private var rememberedCategory: String?
    /// What a new expense from that merchant starts with: yours, else the catalog's guess.
    @State private var suggestedCategory: String?
    /// The category was filled in from the merchant, not picked: another merchant changes it,
    /// and saving doesn't teach it as a choice («Uber» filled «Transporte», the name was fixed
    /// to «Oxxo» and Oxxo was learned as Transporte, 2026-11-18).
    @State private var categoryAutofilled = false
    /// The person took the category off by hand: the merchant doesn't put it back until another
    /// is picked or «Comercio» is emptied (2026-11-18: it came back by itself as typing went on).
    @State private var categoryCleared = false
    /// What each merchant was last filed under, read once with the history: «Comercio» looks
    /// it up on every key instead of going over every expense again (2026-11-18).
    @State private var latestCategories: [String: String] = [:]
    /// Categories that stay in the short list once they were in it (the expense's own, one
    /// picked from «Ver todas»), so a tap never makes a tile jump away.
    @State private var pinnedCategories: [String] = []
    /// The fixed expense a copy came from, found once.
    @State private var original: Expense?
    /// The same, when what it follows is still to start (`RepeatSwitch.writeAlone`).
    @State private var followingPlan: FixedPlan?
    /// The charge this expense paid, of one that waits: its day, and the one of the month asked for.
    @State private var paidCharge: PaidCharge?
    /// «Quitar ubicación» was tapped: the place goes on «Guardar», and «Cancelar» keeps it.
    @State private var removesPlace = false
    /// The other expenses from this same merchant (the texts in `merchantTexts`), read once:
    /// the ones a correction made here can also reach, if asked.
    @State private var siblings: [Expense] = []
    @State private var merchantTexts: [String] = []
    /// «Cambiar también los otros»: off until someone turns it on.
    @State private var changesOthers = false

    private enum Creating: String, Identifiable { case category, source; var id: String { rawValue } }

    /// «Tipo»: «Gasto» or «Devolución» (a refund is a negative amount). «No cuenta» is a switch
    /// of its own under it (owner, 2026-11-22): either one can be left out of the budget, and it
    /// stays in the list with nothing counted. The reason is no longer asked.
    private enum Kind: Hashable, CaseIterable {
        case expense, refund
        var title: String {
            switch self {
            case .expense: String(localized: "Gasto")
            case .refund: String(localized: "Devolución")
            }
        }
    }

    private var kind: Binding<Kind> {
        Binding(get: { isRefund ? .refund : .expense }, set: { new in
            // Picked by hand: no longer the paste's to undo.
            refundFromPaste = false
            isRefund = new == .refund
        })
    }

    /// The «No cuenta» switch: on is left out of the budget.
    private var uncounted: Binding<Bool> {
        Binding(get: { !counts }, set: { counts = !$0 })
    }

    private var customCategories: [LabeledIcon] { UserCatalog.decode(storedCategories) }
    private var paymentSources: [LabeledIcon] { UserCatalog.decode(storedSources) }
    private var colors: CatalogColors {
        CatalogColors(categories: storedCategoryColors, sources: storedSourceColors)
    }
    /// Hidden and deleted categories: never filled in on their own.
    private var notAutoAssigned: [String] { UserCatalog.decodeNames(storedHidden) + UserCatalog.deletedNames }

    /// What a new expense's fields hold, to compare with how the sheet opened.
    private var fieldsState: String {
        let flags = ["\(counts)", "\(isRefund)", "\(repeatsMonthly)", repeatsMonthly ? how.rawValue : "",
                     "\(date.timeIntervalSinceReferenceDate)"]
        return ([amountText, currency, merchant, card, category] + flags).joined(separator: "\u{1F}")
    }

    /// Whether something was typed or changed since the sheet opened.
    private var hasChanges: Bool {
        guard let expense else {
            if let openedState { return fieldsState != openedState }
            let changedCard = UserCatalog.same(card, defaultSource) ? "" : card
            return !(amountText + merchant + changedCard + category).trimmingCharacters(in: .whitespaces).isEmpty
                || !counts || isRefund
        }
        // In parts: one long chain is slow for the CI's older type-checker.
        let amountChanged = (amountText != loadedAmountText && parsed?.value != expense.amount.magnitude)
            || isRefund != (expense.amount < 0)
        let kindChanged = counts == expense.isUncounted || (!counts && reason != (expense.reason ?? .reimbursed))
        let namesChanged = merchant != Expense.shownMerchant(expense.merchant) || card != (expense.card ?? "")
            || category != (expense.category ?? "")
        // The currency as `load` read it: changed alone, «Cancelar» closed without asking (2026-11-18).
        let loadedCurrency = CurrencyResolver.isoCode(for: expense.currencyMarker, primary: CurrencyPreference.current)
            ?? CurrencyPreference.current
        let ruleChanged = repeatsMonthly && (rule != loadedRule || notice.isTouched)
        let repeatsChanged = repeatChoice.how != repeatState.how || ruleChanged
        let whenChanged = currency != loadedCurrency || date != expense.date
        let contentChanged = amountChanged || kindChanged || namesChanged
        return contentChanged || whenChanged || repeatsChanged || removesPlace
    }

    /// The correction being made to this expense's name or category, as it would reach the
    /// others from the same merchant; `nil` when neither changed.
    private var backfill: MerchantBackfill? {
        guard let expense, !trimmedMerchant.isEmpty, !siblings.isEmpty else { return nil }
        let renamed = savedName != expense.merchant
        let choseCategory = trimmedCategory != (expense.category ?? "")
        guard renamed || choseCategory else { return nil }
        // A name the owner gave before goes on the ones that arrived before it; a suggestion
        // nobody confirmed is not passed on.
        return MerchantBackfill(texts: merchantTexts,
                                name: renamed || merchantTexts.count > 1 ? savedName : nil,
                                category: choseCategory || !expense.hasSuggestedCategory ? trimmedCategory : nil,
                                replacing: expense.category)
    }

    /// «230.» (a point just pressed) reads as 230 here: «Guardar» stays on (2026-11-18).
    private var parsed: ParsedAmount? { AmountParser.parseTyped(amountText) }
    /// The offered currencies, plus this expense's own if it came in another (Wallet abroad).
    private var currencies: [String] {
        CurrencyPreference.offered.contains(currency)
            ? CurrencyPreference.offered : CurrencyPreference.offered + [currency]
    }

    /// What is typed, with «Sin comercio» as the field shows it in the iPhone's language
    /// («No merchant») read back as the stored one: it is still no merchant (2026-11-19).
    private var trimmedMerchant: String {
        let typed = merchant.trimmingCharacters(in: .whitespaces)
        // Only for one with no merchant, or a new one: a real shop called «No merchant» keeps it.
        guard expense == nil || expense?.merchant == Expense.noMerchant else { return typed }
        return typed == Expense.shownMerchant(Expense.noMerchant) ? Expense.noMerchant : typed
    }
    private var trimmedCategory: String { category.trimmingCharacters(in: .whitespaces) }
    /// The name it is saved with: the merchant, or with none typed, the category («Comida»), as
    /// the person reads it («Groceries» in English): it is a name, not the category (2026-11-18).
    private var savedName: String {
        trimmedMerchant.isEmpty ? CategoryStyle.shown(trimmedCategory) : trimmedMerchant
    }

    /// What «Guardar» will keep, or what is still missing: «$230 · Tacos · Efectivo».
    private var saveSummary: String { summaryLine(withCategory: false) }

    /// The same with the category, for what VoiceOver says once it is saved: one filled in from
    /// the merchant was never said (2026-11-18). The bar keeps its approved line.
    private func summaryLine(withCategory: Bool) -> String {
        // What is wrong with the amount, said apart: «0» or an unreadable one said «Falta el
        // monto» with something typed in view (2026-11-18).
        guard let parsed else {
            if amountText.contains(where: \.isNumber) { return String(localized: "No se entiende el monto") }
            return String(localized: "Falta el monto")
        }
        guard parsed.value != 0 else { return String(localized: "El monto no puede ser cero") }
        guard !savedName.isEmpty else { return String(localized: "Falta el comercio") }
        // With its code when it isn't the main currency: pesos next to dollars read as «MX$230.00»,
        // never a bare «$» (2026-11-02, 2026-11-18).
        let money = formatMoney(parsed.value.magnitude, isoCode: currency, label: currency,
                                main: CurrencyPreference.current)
        var parts = [(isRefund ? "+" : "") + money, Expense.shownMerchant(savedName)]
        let cardName = card.trimmingCharacters(in: .whitespaces)
        if withCategory, !trimmedCategory.isEmpty, !trimmedMerchant.isEmpty {
            parts.append(CategoryStyle.shown(trimmedCategory))
        }
        if !cardName.isEmpty { parts.append(CategoryStyle.shown(cardName)) }
        if !counts { parts.append(String(localized: "No cuenta")) }
        return parts.joined(separator: " · ")
    }

    /// A zero amount is never a real expense, so it cannot be saved. The merchant can be left
    /// out when a category says what it was.
    private var canSave: Bool {
        guard let parsed, parsed.value != 0 else { return false }
        return !savedName.isEmpty
    }

    /// The date the sheet shows. A new one left alone is the moment of «Guardar» (`save`), not
    /// of opening: open across midnight, the row said «31 oct» and the expense went to the 1st
    /// (2026-11-18). Picked, proposed or an expense's own, it is `date`.
    private var shownDate: Date {
        if expense != nil || dateChosen || dateProposed { return date }
        return AppClock.now
    }

    /// What «Más detalles» holds, said on its row while it is closed: «Gasto».
    private var detailsParts: [String] {
        // The day lives in «Cuándo», in view (2026-12-10): not said twice.
        [kind.wrappedValue.title]
    }

    private var detailsSummary: String { detailsParts.joined(separator: " · ") }

    /// What VoiceOver says of «Más detalles»: open, or what it holds while closed, with commas:
    /// the row's own text is hidden from it, or the summary was said twice, «·» and all (2026-11-18).
    private var detailsValue: String {
        if showsDetails { return String(localized: "Abierto") }
        return detailsParts.joined(separator: ", ")
    }

    private var detailsHint: String {
        if showsDetails { return String(localized: "Oculta si es gasto o devolución") }
        return String(localized: "Muestra si es gasto o devolución")
    }

    /// The sheet's title: a new expense or one being corrected.
    private var barTitle: LocalizedStringResource {
        if expense == nil { return "Nuevo gasto" }
        return "Editar gasto"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { form in
            Form {
                // Only these two close up, over the keyboard; what follows keeps its air.
                whatSection
                    .listSectionMargins(.vertical, isShort ? Theme.Space.none : nil)
                    .listSectionSpacing(isShort ? Theme.Space.none : Theme.Space.m)
                categorySection
                    .listSectionMargins(.top, isShort ? Theme.Space.none : nil)
                othersSection
                howSection
                repeatSection
                detailsSection

                if showsDetails, !removesPlace, let expense, let latitude = expense.latitude, let longitude = expense.longitude {
                    Section {
                        PlaceMap(expense: expense,
                                 coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                                 onRemove: { removesPlace = true })
                    } header: {
                        Text("Dónde").ticketCaption()
                    } footer: {
                        HintText("Dónde estaba tu iPhone al anotarse. En compras en línea es donde estabas tú.")
                    }
                    .listRowBackground(Theme.surface)
                }

                if let expense, expense.maybeRepeated == true {
                    Section {
                        Button {
                            markNotRepeated(expense)
                        } label: { LinkActionLabel("No es repetida, son dos") }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("no-es-repetida")
                    } header: {
                        Text("¿Repetida?").ticketCaption()
                    } footer: {
                        HintText("Llegó igual a otro pago de hace unos minutos. Si es el mismo, bórrala; si fueron dos compras, toca arriba.")
                    }
                    .listRowBackground(Theme.surface)
                }

                if isPlainCopy {
                    Section {
                        if original == nil, followingPlan == nil, !stoppedHere {
                            if let copyHint { NoteText(copyHint) }
                        } else if stoppedHere {
                            NoteText(Self.stoppedWithChanges)
                                .accessibilityIdentifier("dejo-de-repetir")
                        } else {
                            Button { confirmingStop = true } label: { LinkActionLabel("Dejar de repetir") }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("dejar-de-repetir")
                        }
                    } footer: {
                        if original != nil || followingPlan != nil, !stoppedHere {
                            HintText("Se anotó solo, de un cobro que se repite. Si dejas de repetirlo, lo ya anotado se queda y el siguiente ya no llega.")
                        }
                    }
                    .listRowBackground(Theme.surface)
                }

                if expense != nil {
                    Section {
                        DestructiveRowButton("Borrar gasto", identifier: "borrar-gasto") {
                            // A fixed expense still repeating stops with it: its question says so.
                            if expense?.repeatsMonthly == true || expense.flatMap({ RepeatSwitch.onlyPaid(by: $0, in: context) }) != nil {
                                confirmingFixedDelete = expense
                            } else {
                                confirmingDelete = expense
                            }
                        }
                    } footer: {
                        walletOrigin
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .ticketForm()
            .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: rowsShown)
            .contentMargins(.top, isShort ? Theme.Space.none : nil, for: .scrollContent)
            // The amount, the merchant and the categories in one view, over the keyboard (G1).
            .listSectionSpacing(Theme.Space.m)
            // On a smaller iPhone, with the keyboard up, the merchant's suggestions ended under
            // «Guardar» and a tap on one landed on the bar (found on iOS 26, 2026-11-12): the
            // form brings the merchant to the top, so they are always in view.
            // Once it closes, the amount comes back: it stayed cut in half under the title (2026-12-23).
            .onChange(of: merchantFocused) { _, focused in
                if focused { draggedAway = false }
                reveal(focused ? Self.merchantRow : Self.amountRow, in: form)
            }
            // The number pad has no key to close it and covers half the sheet: scrolling down to
            // the categories or the card closes it.
            .scrollDismissesKeyboard(.immediately)
            // iOS 26 ignores the line above in a sheet's form: a drag does it there.
            .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { drag in
                // Only up or down: sideways is the merchant's suggestions scrolling, and closing
                // the keyboard took them away mid-swipe (2026-11-18).
                guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
                draggedAway = true
                if amountFocused { amountFocused = false }
                if merchantFocused { merchantFocused = false }
            })
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle(barTitle)
            .toolbar {
                CloseItem {
                    if hasChanges { askingDiscard = true } else { finishDraft(); dismiss() }
                }
                // At the top right, beside nothing (G4, 2026-12-22): next to the amount it took
                // the room of its figures.
                ToolbarItem(placement: .topBarTrailing) { currencyMenu }
            }
            .saveBar(saveSummary, enabled: canSave && !savedOnce, next: nextField, action: save)
            .problemAlert(problem: $saveProblem)
            .confirmsRemoval(isPresented: $confirmingStop, question: {
                TicketQuestion(title: String(localized: "¿Dejar de repetir este gasto?"),
                               name: expense?.shownName ?? "",
                               note: stopNote,
                               verb: String(localized: "Dejar de repetir"))
            }, onConfirm: confirmStop)
            .confirmsRemoval(of: $confirmingFixedDelete, question: fixedDeleteQuestion, onConfirm: deleteExpense)
            .confirmsDelete(of: $confirmingDelete, primaryCurrency: CurrencyPreference.current,
                            undoable: onDelete != nil, onDelete: deleteExpense)
            }
        }
        // Measured without the keyboard, or it would change as the keyboard comes and goes.
        .background {
            Color.clear
                .onGeometryChange(for: Bool.self) { proxy in
                    proxy.size.height < Theme.Size.shortSheetHeight
                } action: { isShort = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .onAppear(perform: load)
        // After `load`, once the sheet is up: the rest of the history it suggests from.
        .task {
            await readHistory()
        }
        .sheet(item: $creating) { kind in
            switch kind {
            case .category:
                LabeledIconSheet(title: "Nueva categoría", prompt: "Mascotas, Gimnasio…",
                                 icons: UserCatalog.categoryIcons,
                                 taken: customCategories.map(\.name) + CategoryStyle.common.map(\.name),
                                 colorKind: .category,
                                 siblings: customCategories.map(\.name) + CategoryStyle.common.map(\.name)) { saved in
                    storedCategories = UserCatalog.encode(customCategories + [saved], keepingUnreadFrom: storedCategories)
                    UserCatalog.markDeleted(saved.name, false)
                    category = saved.name
                    categoryAutofilled = false
                    categoryCleared = false
                    pinnedCategories.append(saved.name)
                }
            case .source:
                LabeledIconSheet(title: "Forma de pago", prompt: "Débito, crédito, efectivo…",
                                 icons: UserCatalog.sourceIcons, taken: paymentSources.map(\.name),
                                 colorKind: .source,
                                 siblings: PaymentChoices.names(sources: paymentSources, known: knownCards,
                                                                current: "")) { saved in
                    storedSources = UserCatalog.encode(paymentSources + [saved], keepingUnreadFrom: storedSources)
                    if defaultSource.isEmpty { defaultSource = saved.name }
                    card = saved.name
                }
            }
        }
        // Swiping the sheet away, or «Cancelar», must not throw away what was typed: they ask.
        .confirmsDiscard(hasChanges: hasChanges, isAsking: $askingDiscard, isNewExpense: expense == nil) {
            finishDraft()
            dismiss()
        }
        // iOS may close the app while it is away: what is typed waits for the next time.
        .onChange(of: scenePhase) { _, phase in if phase == .background { keepDraft() } }
        // Closed without «Guardar» nor «Descartar» (by the app, not the person): kept too.
        .onDisappear(perform: keepDraft)
        .onChange(of: merchant) { _, new in
            refreshMerchant(new)
            // «Comercio» emptied: a category taken off for the merchant before may come again.
            if new.trimmingCharacters(in: .whitespaces).isEmpty { categoryCleared = false }
            // Change the merchant and the category you last used for it fills in, while the
            // field is empty or holds only what was filled in for the merchant before — never
            // overwrite a picked one. Only for a new expense: opening an uncategorized one must
            // not quietly file it.
            guard expense == nil, !categoryCleared, trimmedCategory.isEmpty || categoryAutofilled else { return }
            autofillCategory()
        }
        .onChange(of: amountText) { _, new in
            if let pasteProblem, pasteProblem.clears(with: new) { self.pasteProblem = nil }
        }
        // The currency picked is the answer to «Elígela arriba a la derecha» (2026-11-18).
        .onChange(of: currency) { _, _ in pasteProblem = nil }
        .task(id: repeatKey) { await lookAround() }
        .task(id: othersKey) { await countOthers() }
    }

    // MARK: Sections

    /// How much and where, together on the paper (G1, 2026-12-22): two cards with a title each
    /// pushed the categories under the keyboard.
    private var whatSection: some View {
        Section {
            VStack(spacing: Theme.Space.xxs) {
                AmountInputField("Monto", text: $amountText, prompt: "0.00", identifier: "monto",
                                 symbol: CurrencySymbol.of(currency), onPaste: takePasted, onUnreadablePaste: pastedNoAmount)
                    .focused($amountFocused)
                effectLine
            }
            .plainRow()
            .id(Self.amountRow)
            TicketTextField("Comercio", text: $merchant, prompt: String(localized: "Nombre del comercio"), identifier: "comercio")
                .textInputAutocapitalization(.words)
                // «Oxxo» and «Rappi» are not in the dictionary: corrected, they no longer match
                // what Wallet sends (2026-11-18).
                .autocorrectionDisabled()
                .focused($merchantFocused)
                .submitLabel(.done)
                .frame(minHeight: Theme.Size.tapTarget)
                .plainRow()
                .id(Self.merchantRow)
            if showsMerchants {
                merchantSuggestions.plainRow()
            }
        } footer: {
            whatNote
        }
        .multilineTextAlignment(.center)
    }

    /// What went wrong reading a paste, or how the merchant is kept.
    @ViewBuilder private var whatNote: some View {
        if let pasteProblem {
            NoteText(pasteProblem.text)
                .accessibilityIdentifier("pegado-sin-moneda")
        } else if let expense, let shown = expense.displayName, shown != expense.merchant,
                  merchant == Expense.shownMerchant(expense.merchant) {
            HintText("Se muestra como «\(shown)». Si cambias el nombre, se muestra el tuyo.")
        }
        // With no merchant, the bar of «Guardar» says the name it is kept with: a line here pushed
        // the categories down as one was tapped (2026-12-23).
    }

    /// «Después te quedan $2,605 para hoy», while the amount is typed (G6, 2026-12-22). Before
    /// that, today's figure, so nothing below moves when it changes.
    @ViewBuilder private var effectLine: some View {
        if let effect {
            Text(effect.text)
                .font(.ticket(.footnote))
                .foregroundStyle(effect.isOver ? Theme.danger : Theme.muted)
                .contentTransition(.numericText())
                .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: effect.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("te-quedan-despues")
        } else if isRefund {
            // «$230.00» under «Editar gasto» read as money spent: «Tipo» is out of sight, further down.
            Text("Devolución")
                .font(.ticket(.footnote))
                .foregroundStyle(Theme.good)
        }
    }

    /// Only for what today's figure measures: an expense of today that counts, in the main
    /// currency and not a fixed one.
    private var effect: SpendingEffect? {
        guard let todayPace, counts, !repeatsMonthly, expense?.isFixed != true,
              currency == CurrencyPreference.current,
              Calendar.current.isDate(shownDate, inSameDayAs: AppClock.now) else { return nil }
        let signed = (parsed?.value.magnitude ?? 0) * (isRefund ? -1 : 1)
        return SpendingEffect(pace: todayPace, amount: signed, replacing: countedToday(expense),
                              money: { amount, isOver in
                                  amount.formatted(currencyStyle(currency).precision(.fractionLength(0))
                                      .rounded(rule: isOver ? .up : .down))
                              })
    }

    /// What the expense being corrected already took from today; 0 for a new one.
    private func countedToday(_ expense: Expense?) -> Decimal {
        guard let expense, !expense.isUncounted, !expense.isFixed,
              Calendar.current.isDate(expense.date, inSameDayAs: AppClock.now),
              CurrencyResolver.isoCode(for: expense.currencyMarker, primary: CurrencyPreference.current)
                == CurrencyPreference.current else { return 0 }
        return expense.amount
    }

    /// The amount is there and the merchant is what's missing: the bar takes the cursor to it.
    private var nextField: NextField? {
        guard amountFocused, let parsed, parsed.value != 0, savedName.isEmpty else { return nil }
        return NextField("Ir al comercio") { merchantFocused = true }
    }

    /// «Hoy puedes gastar» is named only where there is one: with a budget (2026-11-18).
    private var uncountedHint: String {
        if BudgetStore.amount(from: storedBudget) != nil {
            return String(localized: "Se queda en la lista con su monto, pero no suma a lo que llevas ni a «Hoy puedes gastar».")
        }
        return String(localized: "Se queda en la lista con su monto, pero no suma a lo que llevas.")
    }

    /// «USD 25.00» or «-$50» pasted in the amount: the field keeps the figure, and the sheet
    /// keeps the rest (2026-11-18: the currency and the sign were lost). A minus is money that
    /// came back, shown open so it is seen before saving. A bare «$» is the main currency.
    private func takePasted(_ pasted: ParsedAmount) {
        pasteProblem = nil
        if pasted.value < 0 {
            isRefund = true
            // «No cuenta» already picked stays: the minus is the sign, not the type (2026-11-18).
            showsDetails = true
            refundFromPaste = true
        } else if refundFromPaste {
            // «-$50» pasted, then «$50» over it: the refund was only the first paste's (2026-11-18).
            isRefund = false
            refundFromPaste = false
        }
        guard let marker = pasted.currencyMarker, !CurrencyResolver.isAmbiguous(marker) else { return }
        // A real currency is taken even when it isn't among the offered ones: the menu adds the
        // expense's own (`currencies`), as for a payment from abroad. «EUR 20» said «No reconocí
        // la moneda» and sent to a menu without EUR (2026-11-18).
        if let code = CurrencyResolver.isoCode(for: marker, primary: CurrencyPreference.current),
           Self.isRealCurrency(code) {
            currency = code
        } else {
            pasteProblem = PasteNote(text: String(localized: "No reconocí la moneda de lo que pegaste. Elígela arriba a la derecha."))
        }
    }

    /// `isoCode` lets any three letters through («ABC»): only a currency that exists is taken.
    static func isRealCurrency(_ code: String) -> Bool {
        Locale.Currency.isoCurrencies.contains { $0.identifier == code }
    }

    /// A paste with no amount in it: the field kept what it held (`restored`), and says why.
    /// A single figure that doesn't read (too many digits, odd separators) is said apart: «No
    /// encontré un monto» over «1,234,567,890,123» misled (2026-11-18).
    private func pastedNoAmount(_ restored: String, isOneFigure: Bool) {
        let text = isOneFigure
            ? String(localized: "No pude leer el monto que pegaste: caben hasta 12 cifras y 2 decimales. Escríbelo con el teclado.")
            : String(localized: "No encontré un monto en lo que pegaste. Escríbelo con el teclado.")
        pasteProblem = PasteNote(text: text, restored: restored)
    }

    /// The decimal pad cannot type "USD" or "€", so the currency is a choice in the bar.
    private var currencyMenu: some View {
        Menu {
            Picker("Moneda", selection: $currency) {
                CurrencyOptions(codes: currencies)
            }
        } label: {
            CurrencyMenuLabel(code: currency)
                .padding(.horizontal, Theme.Space.xs)
        }
        .accessibilityLabel("Moneda")
        // «pesos», not «M X N» spelled out (2026-11-18).
        .accessibilityValue(CurrencyPreference.spoken(currency))
        .accessibilityIdentifier("moneda")
    }

    private var categorySection: some View {
        // Worked out once per drawing: every row below needs it.
        let split = categorySplit
        let fill = categoryFill(split)
        let more = Array(split.rest.dropFirst(fill))
        return Section {
            // «Ver más» adds the rest as a row of its own, which the list slides in once, under the
            // ones in view (which never move). Grown frame by
            // frame inside one row, the whole form laid itself out again on every frame and
            // stuttered (owner, 2026-11-04).
            categoryGrid(split, fill: fill)
                .categoryRow(top: Theme.Space.xxs, bottom: Theme.Space.xxs, sides: Theme.Space.xxs)
            if showsAllCategories, !more.isEmpty {
                moreCategories(more)
                    .categoryRow(top: Theme.Space.xxs, bottom: Theme.Space.xxs, sides: Theme.Space.xxs)
            }
        } header: {
            CaptionHeader("Categoría") { categoryActions(more: more.count) }
                // Its buttons already bring their own air: with the keyboard up, the names of the
                // categories are what has to be read.
                .padding(.vertical, isShort ? -Theme.Space.s : Theme.Space.none)
        } footer: {
            if let expense, expense.hasSuggestedCategory, category == expense.category {
                HintText("Sugerida por Al día. Elige otra si no te queda; se recuerda.")
            } else if let rememberedCategory {
                // Shown as the person reads it, stored in Spanish (`BuiltInName`, 2026-11-18).
                HintText("La última vez en \(Expense.shownMerchant(trimmedMerchant)) fue \(CategoryStyle.shown(rememberedCategory)).")
            } else if let suggestedCategory {
                HintText("Sugerida para \(Expense.shownMerchant(trimmedMerchant)): \(CategoryStyle.shown(suggestedCategory)). Cámbiala si no te queda.")
            }
        }
    }

    /// «Cambiar también los otros 6 gastos»: shown only while this correction (a new name, another
    /// category) would change other expenses that arrived with the same text. Nothing changes
    /// unless it is turned on, and all of it is saved with this expense, in one save.
    @ViewBuilder private var othersSection: some View {
        if backfill != nil, let expense {
            let count = pendingOthers
            if count > 0 {
                Section {
                    Toggle(isOn: $changesOthers) {
                        SectionLabel(MerchantBackfill.offer(count))
                    }
                    .tint(Theme.brass)
                    .accessibilityIdentifier("cambiar-los-otros")
                } footer: {
                    HintText("Los que llegaron como «\(Expense.shownMerchant(expense.merchant))» quedan como este. El que tenga otra categoría puesta por ti la conserva.")
                }
                .listRowBackground(Theme.surface)
            }
        }
    }

    /// When, with what and whether it counts: one row each (G1, 2026-12-22). «No cuenta» stays in
    /// view (owner, 2026-12-09): it was behind «Más detalles».
    private var howSection: some View {
        Section {
            whenRow
            sourceRow
            Toggle(isOn: uncounted.animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion))) {
                SectionLabel("No cuenta")
            }
            .tint(Theme.brass)
            .accessibilityIdentifier("no-cuenta")
        } footer: {
            if !counts { HintText(uncountedHint) }
        }
        .listRowBackground(Theme.surface)
    }

    /// «Cuándo»: «Ayer» and «Hoy» in view, in the same card as «No cuenta» (owner, 2026-12-09, AY-B).
    /// Another day still goes through «Fecha» in «Más detalles»; then neither is marked.
    private var whenRow: some View {
        let calendar = Calendar.current
        let today = AppClock.now
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let shown = shownDate
        let day: Binding<QuickDay?> = Binding(get: {
            calendar.isDate(shown, inSameDayAs: today) ? .today
                : calendar.isDate(shown, inSameDayAs: yesterday) ? .yesterday : nil
        }, set: { new in
            switch new {
            case .yesterday: chosenDate.wrappedValue = yesterday
            case .today: chosenDate.wrappedValue = AppClock.now
            case nil: break
            }
        })
        return HStack(spacing: Theme.Space.m) {
                SectionLabel("Cuándo")
                Spacer(minLength: Theme.Space.s)
                // Three keys in one strip, drawn like the category tiles (owner, 2026-12-10: the
                // system's grey segmented control looked foreign): the chosen one in brass.
                HStack(spacing: Theme.Space.none) {
                    dayKey("Ayer", on: day.wrappedValue == .yesterday) { day.wrappedValue = .yesterday }
                    dayKey("Hoy", on: day.wrappedValue == .today) { day.wrappedValue = .today }
                    Button {
                        // The keypad would leave the month no room (open Duo, 2026-12-10).
                        amountFocused = false
                        merchantFocused = false
                        showsCalendar = true
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Image(systemName: "calendar")
                                .font(Theme.Symbol.regular)
                            // Another day says which, so the empty «Ayer | Hoy» is not a mystery.
                            if day.wrappedValue == nil {
                                Text(shown.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current)))
                                    .font(.ticket(.detail))
                            }
                        }
                        .foregroundStyle(day.wrappedValue == nil ? Theme.onBrass : Theme.brass)
                        .padding(.horizontal, Theme.Space.m)
                        .frame(minWidth: Theme.Size.tapTarget, minHeight: Theme.Size.tapTarget)
                        .background(day.wrappedValue == nil ? Theme.brass : Color.clear,
                                    in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                .accessibilityLabel("Elegir otra fecha")
                .accessibilityIdentifier("fecha-calendario")
                // A card by the icon on wide screens (open Duo, iPad); on an iPhone, a sheet from below:
                // a popover there squeezed the month into one column (2026-12-10).
                .popover(isPresented: $showsCalendar) {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        SectionLabel("Fecha")
                        DatePicker("Fecha", selection: Binding(get: { shownDate }, set: { new in
                            chosenDate.wrappedValue = new
                            showsCalendar = false
                        }), in: ...AppClock.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .tint(Theme.brass)
                        .accessibilityIdentifier("fecha")
                    }
                    .padding(Theme.Space.screen)
                    // As big as the month, no more (owner, 2026-12-10: on the open Duo a
                    // large card held a small calendar): half the screen on an iPhone, a card
                    // fitted to it on wider screens.
                    .frame(idealWidth: Theme.Size.calendarCard, maxWidth: Theme.Size.calendarCard,
                           minHeight: Theme.Size.calendarCardHeight)
                    .presentationCompactAdaptation(.sheet)
                    // The month whole: half of a small screen cut its last weeks.
                    .presentationDetents([.height(Theme.Size.calendarCardHeight), .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Theme.background)
                }
                }
                .padding(Theme.Space.xxs)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.Radius.control + Theme.Space.xxs))
                .fixedSize()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("cuando")
            }
            .frame(minHeight: Theme.Size.tapTarget)
    }

    /// One key of «Cuándo»: its word in the ticket's letter, filled in brass when chosen.
    /// It changes at once, with a light tap, like the category tiles.
    private func dayKey(_ title: LocalizedStringResource, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Text(title)
                .font(.ticket(.detail))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? Theme.onBrass : Theme.ink)
                .padding(.horizontal, Theme.Space.m)
                .frame(minWidth: Theme.Size.tapTarget, minHeight: Theme.Size.tapTarget)
                .background(on ? Theme.brass : Color.clear,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(.tilePress)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on) { _, new in new }
    }

    private enum QuickDay: Hashable { case yesterday, today }

    /// «Tipo» and «Se repite»: closed until asked for, or open when they are set.
    private var detailsSection: some View {
        Section {
            Button {
                withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                    showsDetails.toggle()
                }
            } label: {
                HStack(spacing: Theme.Space.s) {
                    SectionLabel("Más detalles")
                    Spacer(minLength: Theme.Space.s)
                    // Beside the summary, the largest type broke the label in two («DETALL-ES»).
                    if !showsDetails, !typeSize.isAccessibilitySize {
                        Text(detailsSummary)
                            .font(.ticket(.footnote))
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.trailing)
                            .accessibilityHidden(true)
                    }
                    RowChevron(.discloses(showsDetails))
                }
                .frame(minHeight: Theme.Size.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(detailsValue)
            .accessibilityHint(detailsHint)
            .accessibilityIdentifier("mas-detalles")

            if showsDetails {
                // A menu on the whole row, like the currency: the picker's own menu opened only
                // from its value at the far end, and wrote it in the iPhone's typeface.
                TicketMenuPicker("Tipo", selection: kind, value: kind.wrappedValue.title) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("tipo")
            }
        } footer: {
            if showsDetails, isRefund { HintText("Una devolución resta de lo que llevas.") }
        }
        .listRowBackground(Theme.surface)
    }

    /// One the app wrote down itself, and that no subscription has as its payment: what repeats is
    /// the one it came from.
    private var isPlainCopy: Bool { expense?.isRepeat == true && repeatState == .off }

    /// «Se repite», in view (RE1, 2026-12-24).
    @ViewBuilder private var repeatSection: some View {
        if !isPlainCopy {
            RepeatSection(repeats: repeatsChoice, how: $how, rule: $rule, takesEarlier: $takesEarlier, notice: $notice,
                          facts: repeatFacts)
        }
    }

    private var repeatFacts: RepeatSection.Facts {
        let name = trimmedCategory
        var facts = RepeatSection.Facts(date: shownDate, day: askedDay)
        // The same symbol it will have in «Cobros».
        facts.icon = SubscriptionWords.icon(for: savedName)
        if !name.isEmpty {
            facts.icon = CategoryStyle.icon(for: name, custom: customCategories)
            facts.color = colors.category(name)
        }
        // Paid a day off, what comes next still counts from the day it was due.
        if let paidCharge, date == expense?.date { facts.due = paidCharge.due }
        facts.isRefund = isRefund
        facts.earlier = earlierDays
        facts.takenName = takenName
        if repeatState == .alone { facts.firstCharge = expense?.date }
        return facts
    }

    /// What `lookAround` is worked out again for.
    private struct RepeatKey: Equatable {
        let repeats: Bool
        let how: HowNoted
        let rule: RepeatRule
        let name: String
        let amount: Decimal?
        let date: Date
    }

    private var repeatKey: RepeatKey {
        RepeatKey(repeats: repeatsMonthly, how: how, rule: rule, name: savedName, amount: parsed?.value, date: date)
    }

    /// The older payments that could join, and whether something that repeats already has this name:
    /// only while «Se repite» is being turned on, and once typing settles.
    private func lookAround() async {
        guard repeatsMonthly, repeatState.how == nil else {
            earlierDays = []
            takenName = nil
            return
        }
        try? await Task.sleep(for: Self.countSettles)
        guard !Task.isCancelled else { return }
        let name = savedName
        var days: [Date] = []
        if how == .payment, !isRefund, repeatState == .off, let amount = parsed?.value.magnitude {
            // As it came from Wallet: the older ones have that name, not the one typed now.
            let shop = expense?.merchant ?? name
            let payment = SubscriptionPayment(index: -1, date: shownDate, amount: amount, currency: currency,
                                              merchant: shop)
            days = RepeatSwitch.earlier(than: payment, rule: rule, besides: expense, in: context).map(\.payment.date)
        }
        let taken = RepeatSwitch.isTaken(name, in: context, besides: expense)
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
            earlierDays = days
            takenName = taken ? name : nil
        }
    }

    /// What the sheet asks for on «Guardar».
    private var repeatChoice: RepeatSwitch.Choice {
        guard repeatsMonthly else { return .init() }
        return .init(how: isRefund ? .alone : how, rule: rule, takesEarlier: takesEarlier && !earlierDays.isEmpty)
    }

    /// Kept once the charge has its id.
    private func settleNotice(_ expense: Expense) {
        guard repeatsMonthly, !isRefund else { return }
        notice.settle(RepeatSwitch.chargeID(of: expense, in: context), rule: rule)
    }

    private var stopNote: String {
        if case .waiting = repeatState { return String(localized: "Lo ya anotado se queda; el siguiente ya no se espera.") }
        return String(localized: "Lo ya anotado se queda; el siguiente ya no llega.")
    }

    /// Under a copy of a fixed expense. A stopped original is one of its own
    /// copies, but it was written by hand: «Se anotó solo» was not true of it (2026-11-18).
    private var copyHint: String? {
        guard let expense, expense.isRepeat == true else { return nil }
        let stoppedOriginal = expense.fixedID != nil && expense.fixedOf == expense.fixedID
        if stoppedOriginal { return String(localized: "Fue un cobro que se repetía; ya no se repite.") }
        return String(localized: "Se anotó solo, de un cobro que se repetía.")
    }

    /// «Llegó de Wallet · 28 oct 14:32 · «American Express México…»», one paragraph that fills
    /// the line: the text as it came, its own line breaks read as spaces (owner, 2026-11-22: it
    /// started on a line of its own and broke again inside).
    @ViewBuilder private var walletOrigin: some View {
        if let expense, expense.rawAmount != nil || expense.rawNotice != nil {
            let stamp = Self.stamp(expense.date)
            Group {
                if let notice = expense.rawNotice.map(WalletNotice.oneLine), !notice.isEmpty {
                    HintText("Llegó de Wallet · \(stamp) · «\(notice)»")
                } else if let raw = expense.rawAmount {
                    HintText("Llegó de Wallet · \(stamp) · Monto como llegó: \(raw)")
                } else {
                    HintText("Llegó de Wallet · \(stamp)")
                }
            }
            .accessibilityIdentifier("llego-de-wallet")
        }
    }

    /// «28 oct 14:32», the day in the iPhone's language and the time on the iPhone's own clock:
    /// a 24-hour one forced «14:32» on a 12-hour iPhone, as if it were wrong (2026-11-18).
    static func stamp(_ date: Date, locale: Locale = .current) -> String {
        let day = date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
        return "\(day) \(time)"
    }

    private var showsMerchants: Bool { merchantFocused && !merchantMatches.isEmpty }

    /// What comes and goes in the form by itself or with a tap: what is under it eases (2026-12-23).
    private var rowsShown: [Bool] {
        [showsMerchants, removesPlace, expense?.maybeRepeated == true,
         rememberedCategory == nil, suggestedCategory == nil]
    }

    /// Places already paid at, one tap away while the name is typed.
    private var merchantSuggestions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(merchantMatches, id: \.self) { name in
                    TicketChip(name) {
                        merchant = name
                        // The merchant is done: the keyboard would only cover the categories.
                        merchantFocused = false
                    }
                    .accessibilityHint("Usa este comercio")
                }
            }
        }
        .scrollIndicators(.hidden)
        // In line with «Categoría»: at the edge, the form's round corner bit the first one's border.
        .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent)
        .accessibilityIdentifier("comercios-sugeridos")
    }

    /// The suggested one and the ones used most first, the rest behind «Ver más».
    private var categorySplit: (shown: [String], rest: [String]) {
        let offered = CategoryStyle.offered(known: Array(knownCategories.prefix(8)),
                                            custom: customCategories, current: category,
                                            hidden: UserCatalog.decodeNames(storedHidden))
        // The same order from one sheet to the next (owner, 2026-12-09): picking one marks it,
        // nothing moves. What the expense had, the suggestion or a new one go at the end.
        return CategoryShortlist.stable(offered: offered, mostUsed: knownCategories,
                                        extra: pinnedCategories + [suggestedCategory ?? "",
                                                                   categoryAutofilled ? category : ""])
    }

    /// The most-used order taken once a day for every sheet (`CategoryOrderMemo`).
    @MainActor private static var categoryOrder = CategoryOrderMemo()
    /// Takes today's order while «Hoy» is on screen, off the main thread, so the first sheet of
    /// the day already opens with it (2026-12-23). An empty store has none to keep yet.
    static func takeCategoryOrder(from container: ModelContainer) async {
        guard categoryOrder.kept(for: orderDay) == nil else { return }
        let reading = Task.detached(priority: .utility) {
            try await ExpenseSheetHistory(modelContainer: container).knownCategories()
        }
        guard let known = try? await reading.value, !known.isEmpty else { return }
        _ = categoryOrder.order(for: orderDay, fresh: known)
    }
    private static var orderDay: String {
        AppClock.now.formatted(.iso8601.year().month().day())
    }

    /// How many fit side by side, measured from the grid: what of the rest fills the last row
    /// of the ones in view.
    @State private var categoryColumns = 1
    private var categoryGridColumns: [GridItem] { CategoryTile.columns(for: typeSize) }
    /// One per row with accessibility sizes (`CategoryTile.columns`), whatever was measured.
    private var columnsInView: Int { typeSize.isAccessibilitySize ? 1 : categoryColumns }

    /// How many of the rest fit in the last row of the ones in view: they show there from the
    /// start, and the others go in a row of their own behind «Ver más».
    private func categoryFill(_ split: (shown: [String], rest: [String])) -> Int {
        let columns = columnsInView
        let open = (columns - split.shown.count % columns) % columns
        return min(open, split.rest.count)
    }

    /// The suggested one and the ones used most, then «Ver más» for the rest; one tap picks
    /// one, another tap clears it.
    private func categoryGrid(_ split: (shown: [String], rest: [String]), fill: Int) -> some View {
        let names = split.shown + split.rest.prefix(fill)
        return LazyVGrid(columns: categoryGridColumns, spacing: Theme.Space.s) {
            // The last row is always full: what of the rest fits there shows from the start, so no
            // square is left empty until a category is picked (owner, 2026-11-11).
            ForEach(names, id: \.self) { categoryButton($0) }
        }
        .onGeometryChange(for: Int.self) { proxy in
            Int((proxy.size.width + Theme.Space.s) / (Theme.Size.categoryGridMinimum + Theme.Space.s))
        } action: { categoryColumns = max($0, 1) }
    }

    private func moreCategories(_ names: [String]) -> some View {
        ArrivingRow(leaving: fadingCategories) { shown in
            LazyVGrid(columns: categoryGridColumns, spacing: Theme.Space.s) {
                ForEach(names, id: \.self) { name in
                    categoryButton(name).arriving(shown: shown)
                }
            }
        }
    }

    private func categoryButton(_ name: String) -> some View {
        categoryChip(name, icon: CategoryStyle.icon(for: name, custom: customCategories),
                     selected: category == name, tint: colors.category(name)) {
            // Only the mark changes: no tile moves, so nothing animates (owner, 2026-12-09).
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                // One filled in from the merchant keeps its square when another is picked.
                if categoryAutofilled, !category.isEmpty { pinnedCategories.append(category) }
                category = category == name ? "" : name
                categoryAutofilled = false
                categoryCleared = category.isEmpty
            }
        }
        // A light tap when it becomes the chosen one (AN-B).
        .sensoryFeedback(.selection, trigger: category == name) { _, new in new }
    }

    /// «Nueva categoría» writes a new one; «Ver más» opens the rest. Beside the section's title,
    /// so the squares are all the grid holds (G1, 2026-12-22).
    @ViewBuilder private func categoryActions(more count: Int) -> some View {
        Button { creating = .category } label: {
            LinkActionLabel("Nueva", systemImage: "plus", fillsWidth: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Nueva categoría")
        .accessibilityIdentifier("categoria-Nueva categoría")
        if count > 0 {
            Button {
                // Opening, the room opens at once and the rest shows once it is there; closing,
                // the rest fades first and the room closes after, so nothing draws over what moves.
                if showsAllCategories {
                    withAnimation(Theme.Motion.animation(Theme.Motion.revealOut, reduceMotion: reduceMotion)) {
                        fadingCategories = true
                    } completion: {
                        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
                            showsAllCategories = false
                        }
                        fadingCategories = false
                    }
                } else {
                    // The keypad covered what this opens: on a Duo closed nothing seemed to
                    // happen (2026-12-23).
                    amountFocused = false
                    merchantFocused = false
                    withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) {
                        showsAllCategories = true
                    }
                }
            } label: {
                HStack(spacing: Theme.Space.xs) {
                    // Swapped at once: blended while the button moves, both read as one blur.
                    Text(moreTitle(count))
                        .contentTransition(.identity)
                    Image(systemName: "chevron.down") // ds-allow: parte de «Ver 6 más ⌄»
                        .rotationEffect(.degrees(showsAllCategories ? 180 : 0))
                        .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: showsAllCategories)
                        .movesAsOne()
                        .accessibilityHidden(true)
                }
                // The words change width at once, and the arrow goes with them.
                .transaction(value: showsAllCategories) { $0.animation = nil }
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: Theme.Size.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(moreHint(count))
            .accessibilityIdentifier("ver-todas-categorias")
        }
    }

    /// «Ver 6 más» or «Ver menos», on the button that opens the rest of the categories.
    private func moreTitle(_ count: Int) -> String {
        if showsAllCategories { return String(localized: "Ver menos") }
        return String(localized: "Ver \(count) más")
    }

    private func moreHint(_ count: Int) -> String {
        if showsAllCategories { return String(localized: "Muestra solo las más usadas") }
        return String(localized: "\(count) categorías más")
    }

    /// The card or cash, with its own icon and color, on a row that opens the others: the ones set
    /// up in «Pagos y categorías», plus any other a payment came with (Wallet names the card).
    /// The default one is already chosen on a new expense.
    private var sourceRow: some View {
        let sources = paymentSources
        let names = PaymentChoices.names(sources: sources, known: knownCards, current: card)
        let chosen = names.first { UserCatalog.same(card, $0) } ?? ""
        return Menu {
            Picker("Con qué", selection: Binding(get: { chosen }, set: { card = $0 })) {
                ForEach(names, id: \.self) { name in
                    Label(CategoryStyle.shown(name), systemImage: PaymentChoices.icon(for: name, sources: sources))
                        .tag(name)
                }
                Text("Sin especificar").tag("")
            }
            Divider()
            Button("Nueva forma de pago", systemImage: "plus") { creating = .source }
        } label: {
            sourceLabel(chosen, icon: PaymentChoices.icon(for: chosen, sources: sources))
                .frame(minHeight: Theme.Size.tapTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Con qué")
        .accessibilityValue(chosen.isEmpty ? String(localized: "Sin especificar") : CategoryStyle.shown(chosen))
        .accessibilityIdentifier("con-que")
    }

    private func sourceLabel(_ name: String, icon: String) -> some View {
        AdaptiveStack {
            SectionLabel("Con qué")
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Theme.Space.s) {
                if !name.isEmpty {
                    Image(systemName: icon)
                        .font(Theme.Symbol.regular)
                        .foregroundStyle(colors.source(name))
                }
                Text(name.isEmpty ? String(localized: "Elegir") : CategoryStyle.shown(name))
                    .font(.ticket(.body))
                    .foregroundStyle(name.isEmpty ? Theme.muted : Theme.ink)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(Theme.Symbol.regular)
                    .imageScale(.small)
                    .foregroundStyle(Theme.faint)
            }
        }
    }

    /// `tint`: the category's own color.
    private func categoryChip(_ name: String, icon: String, selected: Bool, tint: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // The app's own names in the iPhone's language; the identifier keeps the stored one.
            CategoryTile(name: CategoryStyle.shown(name), icon: icon, color: tint, selected: selected)
        }
        .buttonStyle(.tilePress)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("categoria-\(name)")
    }

    // MARK: Reading and saving

    /// Said where «Dejar de repetir» was, when the sheet stays open for changes still to save.
    private static let stoppedWithChanges = String(localized: "Ya no se repite. Tus cambios a este gasto siguen sin guardar: toca «Guardar» para guardarlos.")

    private func stopRepeating() {
        if let original {
            // The original keeps counting as the fixed charge it was (`RecurringExpenses.stopRepeating`).
            RecurringExpenses.stopRepeating(original)
            guard persist(retry: stopRepeating) else { return }
        } else if let followingPlan {
            FixedPlan.save(FixedPlan.saved.filter { $0.id != followingPlan.id })
        } else {
            return
        }
        // Only the original was saved: with changes typed here, closing threw them away without
        // the «¿Descartar cambios?» every other way out asks (2026-11-18). The sheet stays open.
        guard hasChanges else {
            dismiss()
            return
        }
        self.original = nil
        followingPlan = nil
        stoppedHere = true
        if voiceOver { AccessibilityNotification.Announcement(Self.stoppedWithChanges).post() }
    }

    /// «Dejar de repetir» said yes to: on a copy, its original stops; on the original itself,
    /// with «Se repite» turned off, «Guardar» goes on and stops it the same way.
    private func confirmStop() {
        if repeatState.how != nil {
            stopConfirmed = true
            save()
        } else {
            stopRepeating()
        }
    }

    /// The date as «Más detalles» changes it: picked, it is kept as it is on «Guardar».
    private var chosenDate: Binding<Date> {
        Binding(get: { shownDate }, set: { new in
            date = new
            dateChosen = true
            dateProposed = false
        })
    }

    /// «Se repite» as its toggle sets it. On a date only proposed, the fixed expense starts on
    /// a day of its own (`proposedFixedDate`), shown in «Fecha» and in the line under it: from
    /// September, rent was «cada mes, el día 30» at 23:59, a day nobody chose (2026-11-19).
    private var repeatsChoice: Binding<Bool> {
        Binding(get: { repeatsMonthly }, set: { on in
            // Off again, the month's own proposal comes back (2026-10-13: its last day).
            if dateProposed { date = on ? Self.proposedFixedDate(in: date) : (initialDate ?? date) }
            repeatsMonthly = on
        })
    }

    /// Today's day in the month of `proposed` (the last one in a shorter month), at noon, and
    /// never after now.
    static func proposedFixedDate(in proposed: Date, now: Date = AppClock.now,
                                  calendar: Calendar = .current) -> Date {
        let length = calendar.range(of: .day, in: .month, for: proposed)?.count ?? 28
        var parts = calendar.dateComponents([.year, .month], from: proposed)
        parts.day = min(calendar.component(.day, from: now), length)
        parts.hour = 12
        return min(calendar.date(from: parts) ?? proposed, now)
    }

    private func deleteExpense(_ expense: Expense) {
        if let onDelete {
            onDelete(expense)
            dismiss()
        } else {
            let alone = RepeatSwitch.onlyPaid(by: expense, in: context)
            let gone = PairedSave.Row(expense)
            context.delete(expense)
            guard persist(gone: gone, settle: { if let alone { SubscriptionBook.remove(alone.id) } },
                          retry: { deleteExpense(expense) }) else { return }
            dismiss()
        }
    }

    /// «¿Borrar este gasto fijo?»: one still repeating stops with it, and the question says so;
    /// the plain one read as any expense's (2026-11-18).
    private func fixedDeleteQuestion(_ expense: Expense) -> TicketQuestion {
        let note: String
        if onDelete != nil {
            note = String(localized: "Deja de repetirse. Este cobro se borra; los siguientes ya anotados se quedan. Podrás deshacerlo unos segundos.")
        } else {
            note = String(localized: "Deja de repetirse. Este cobro se borra; los siguientes ya anotados se quedan. No se puede deshacer.")
        }
        return TicketQuestion(title: String(localized: "¿Borrar este cobro?"),
                              figure: ledgerAmount(for: expense, primary: CurrencyPreference.current),
                              name: expense.shownName,
                              note: note)
    }

    /// Said once the sheet is down, for VoiceOver: the list's own focus change would cut it off
    /// if said while the sheet goes (2026-11-18: saving said nothing at all).
    /// With a budget, today's figure follows, worked out from what was just saved:
    /// «Anotado: $89.00 · Oxxo. Hoy puedes gastar $180.», as Siri says it.
    private func announceSaved(_ text: String) {
        guard voiceOver else { return }
        var today: String?
        if let budget = MonthStatus.savedBudget {
            today = try? MonthStatus.todaySentence(in: context, budget: budget)
        }
        let spoken = [text + ".", today].compactMap { $0 }.joined(separator: " ")
        Task { @MainActor in
            try? await Task.sleep(for: Self.announceAfter)
            AccessibilityNotification.Announcement(spoken).post()
        }
    }

    /// Every change someone makes is saved right then, not left to autosave: if it fails, it's
    /// said and nothing half-done stays behind. `retry` does the whole change again (the rollback
    /// undid it), from the alert's «Intentar otra vez».
    @discardableResult
    private func persist(after expense: Expense? = nil, gone: PairedSave.Row? = nil, settle: @MainActor () -> Void = {},
                         retry: @escaping @MainActor () -> Void) -> Bool {
        do {
            try PairedSave.save(context, after: expense, gone: gone, settle: settle)
            return true
        } catch {
            context.rollback()
            saveProblem = SaveProblem(title: "No se guardó el gasto", detail: SaveProblem.unchangedPersisting,
                                      retry: retry)
            return false
        }
    }

    /// «No es repetida, son dos».
    private func markNotRepeated(_ expense: Expense) {
        expense.maybeRepeated = nil
        persist(retry: { markNotRepeated(expense) })
    }

    /// The merchant's matches and remembered category, once per change of «Comercio».
    private static let merchantRow = "comercio-renglon"
    private static let amountRow = "monto-renglon"
    /// The keyboard's rise: the form is moved once it is up, or the system's own scroll undoes it.
    private static let keyboardRise = Duration.milliseconds(350)
    /// The sheet's way down, and a beat for VoiceOver to land on the list.
    private static let announceAfter = Duration.milliseconds(700)

    private func reveal(_ row: String, in form: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.keyboardRise)
            guard merchantFocused == (row == Self.merchantRow), !draggedAway, !savedOnce else { return }
            withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                form.scrollTo(row, anchor: .top)
            }
        }
    }

    private func refreshMerchant(_ typed: String) {
        let rules = CategoryRules(stored: storedRules)
        merchantMatches = MerchantSuggestions.matches(for: typed, in: merchantIndex)
        rememberedCategory = CategoryMemory.remembered(for: typed, rules: rules, latest: latestCategories,
                                                       hidden: notAutoAssigned)
        // With nothing remembered only the catalog is left: an empty history spares a second
        // pass over every expense on every key (2026-11-18, with 5,000 expenses).
        suggestedCategory = rememberedCategory
            ?? CategoryMemory.suggestion(for: typed, rules: rules, history: [], hidden: notAutoAssigned)
    }

    /// What the sheet opens with, at once: the history it suggests from comes after, off the
    /// main thread (`readHistory`). Read here, 5,000 expenses held the sheet and its keyboard
    /// while it came up (2026-11-18).
    private func load() {
        // Before the first frame: read later, the categories changed places as the sheet came up.
        if let kept = Self.categoryOrder.kept(for: Self.orderDay) { knownCategories = kept }
        let drafts = draftsAtOpen ?? keepsDraft
        draftsAtOpen = drafts
        todayPace = try? MonthStatus.pace(in: context, budget: MonthStatus.savedBudget)
        guard let expense else {
            if let initialDate {
                date = initialDate
                dateProposed = true
            }
            card = defaultSource
            dateChosen = initialDate != nil
            if prefill == nil, drafts, let draft = ExpenseDraftStore.saved {
                // Opened as if empty: «Cancelar» asks before throwing the draft away.
                openedState = fieldsState
                restore(draft)
                refreshMerchant(merchant)
                amountFocused = amountText.isEmpty
                return
            }
            guard let prefill else {
                refreshMerchant("")
                openedState = fieldsState
                amountFocused = true
                return
            }
            if let when = prefill.date {
                date = when
                dateChosen = true
                dateProposed = false
            }
            if let name = prefill.card?.trimmingCharacters(in: .whitespaces), !name.isEmpty { card = name }
            if let code = prefill.currency { currency = code }
            isRefund = prefill.isRefund
            // It came from Wallet, so the next one will too.
            how = .payment
            // «Tipo» is under «Más detalles»: open, so a refund is seen as one.
            showsDetails = prefill.isRefund
            merchant = prefill.merchant ?? ""
            // The catalog's guess for now; `readHistory` puts in the one you chose, if any.
            refreshMerchant(merchant)
            // The category this shop usually gets, set here and not by `onChange(of: merchant)`
            // after: what the sheet opens with is not a change the person made.
            if let suggestedCategory {
                category = suggestedCategory
                categoryAutofilled = true
            }
            amountText = prefill.amountText ?? ""
            openedState = fieldsState
            // Only what is missing asks for the keyboard: the amount, when the notice had none.
            amountFocused = amountText.isEmpty
            return
        }
        // A bare "$" from Wallet is the month's currency; anything else keeps its own.
        currency = CurrencyResolver.isoCode(for: expense.currencyMarker,
                                            primary: CurrencyPreference.current)
            ?? CurrencyPreference.current
        isRefund = expense.amount < 0
        counts = !expense.isUncounted
        reason = expense.reason ?? .reimbursed
        // Grouped as the field itself writes it («1,234.13»): compared as loaded, the field's own
        // regrouping read as a retyped amount from 1,000 up and rewrote 1,234.125 as 1,234.13.
        amountText = AmountTyping.grouped(expense.amount.magnitude
            .formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(AmountTyping.written)))
        loadedAmountText = amountText
        // As the person reads it: «No merchant» in English, kept as «Sin comercio» (`trimmedMerchant`).
        merchant = Expense.shownMerchant(expense.merchant)
        repeatState = RepeatSwitch.state(of: expense, in: context)
        repeatsMonthly = repeatState.how != nil
        how = repeatState.how ?? (expense.cameFromWallet ? .payment : .alone)
        switch repeatState {
        case .off, .alone: rule = expense.rule
        case .waiting(let id, let due), .ended(let id, let due):
            let terms = SubscriptionBook.saved.first { $0.id == id }?.current
            rule = terms?.repeatRule ?? .monthly
            paidCharge = PaidCharge(due: due, day: terms?.day)
        }
        loadedRule = rule
        if repeatState.how != nil { notice = NoticeChoice(id: RepeatSwitch.chargeID(of: expense, in: context), rule: rule) }
        card = expense.card ?? ""
        category = expense.category ?? ""
        pinnedCategories = [category]
        date = expense.date
        original = originalOfCopy(expense)
        if original == nil, expense.isRepeat == true, let of = expense.fixedOf {
            followingPlan = FixedPlan.saved.first { $0.id.uuidString == of }
        }
        // A fixed expense and its copies are not a merchant's payments: they follow their plan.
        // The others from the same merchant come with the history (`readHistory`).
        if !expense.isFixed {
            merchantTexts = MerchantRules.texts(for: expense.merchant, renames: UserCatalog.merchantRenames)
        }
        refreshMerchant(expense.merchant)
        // Anything set in «Más detalles» is shown, not hidden behind it.
        showsDetails = isRefund || (expense.latitude != nil && expense.longitude != nil)
    }

    /// What a draft held, back in the fields (`keepDraft`).
    private func restore(_ draft: ExpenseDraft) {
        amountText = draft.amountText
        currency = draft.currency
        merchant = draft.merchant
        card = draft.card
        category = draft.category
        categoryAutofilled = draft.categoryAutofilled
        categoryCleared = draft.categoryCleared ?? false
        if !draft.category.isEmpty { pinnedCategories = [draft.category] }
        // A date picked in the month on screen comes back; any other (one only proposed, or of
        // another month) leaves the sheet's own, for the month «+» was tapped in (2026-11-19).
        // From «Hoy» of this month a date picked by hand comes back whatever its month: «ayer»
        // chosen on the 1st is the 31st of the month before (independent review, 2026-11-19).
        let when: Date?
        if let initialDate {
            when = draft.restoredDate(visible: initialDate)
        } else {
            when = draft.dateProposed ? nil : draft.date
        }
        if let when {
            date = when
            dateChosen = true
            dateProposed = false
        }
        isRefund = draft.isRefund
        counts = draft.counts
        reason = draft.uncountedReason
        repeatsMonthly = draft.repeats
        rule = draft.repeatRule
        if let noted = draft.howNoted.flatMap(HowNoted.init(rawValue:)) { how = noted }
        notice.chosen = draft.warnsBefore
        // «Se repite» on a proposed date starts on a day of its own, as its toggle does.
        if repeatsMonthly, dateProposed { date = Self.proposedFixedDate(in: date) }
        // Anything set in «Más detalles» is shown, as for an expense opened to correct; a date
        // too, picked or proposed by a past month, which the reopened sheet would otherwise hide.
        let dated = draft.date != nil || draft.dateProposed
        let detailed = draft.isRefund || !draft.counts
        showsDetails = draft.showsDetails || detailed || dated
    }

    /// What the fields hold now, as a draft. A date left alone stays unpicked: it is the moment
    /// of «Guardar», not of the day it was typed. One only proposed by the month being browsed
    /// is not kept either: the next «+» proposes for its own month (2026-11-19).
    private var currentDraft: ExpenseDraft {
        let picked: Date? = dateChosen && !dateProposed ? date : nil
        var draft = ExpenseDraft(amountText: amountText, currency: currency, merchant: merchant, card: card,
                            category: category, categoryAutofilled: categoryAutofilled, date: picked,
                            dateProposed: dateProposed, isRefund: isRefund, counts: counts,
                            reason: reason.rawValue, repeats: repeatsMonthly, rule: rule.stored,
                            showsDetails: showsDetails, categoryCleared: categoryCleared,
                            howNoted: repeatsMonthly ? how.rawValue : nil)
        draft.warnsBefore = repeatsMonthly ? notice.chosen : nil
        return draft
    }

    /// The app goes away, or the sheet closes without «Guardar» nor «Descartar»: what was typed
    /// is kept on this iPhone; with nothing typed, no draft is left.
    private func keepDraft() {
        guard keepsDrafts, expense == nil, !draftDone else { return }
        if hasChanges {
            ExpenseDraftStore.keep(currentDraft)
        } else {
            ExpenseDraftStore.clear()
        }
    }

    /// Saved, or let go by the person: the draft goes, and is not kept again.
    /// Done here whatever the sheet is: nothing is kept after it.
    private func finishDraft() {
        draftDone = true
        guard keepsDrafts, expense == nil else { return }
        ExpenseDraftStore.clear()
    }

    /// Whether this sheet keeps a draft: as it was when it opened (`draftsAtOpen`).
    private var keepsDrafts: Bool { draftsAtOpen ?? keepsDraft }

    /// The history the sheet suggests from, read once it is up, off the main thread
    /// (`ExpenseSheetHistory`). Until it comes, suggestions are the catalog's and «Cambiar
    /// también los otros» isn't offered: saving meanwhile changes only this expense.
    private func readHistory() async {
        // A fixed expense and its copies are not a merchant's payments: they follow their plan.
        var texts: Set<String>?
        if let expense, !expense.isFixed {
            texts = Set(MerchantRules.texts(for: expense.merchant, renames: UserCatalog.merchantRenames))
        }
        let siblingTexts = texts
        let container = context.container
        let own = expense?.persistentModelID
        // Made and asked inside a detached task: a `@ModelActor` made on the main thread may run
        // its context there, and the sheet would hold again (independent review, 2026-11-19).
        let reading = Task.detached(priority: .userInitiated) {
            try await ExpenseSheetHistory(modelContainer: container).read(siblingTexts: siblingTexts, excluding: own)
        }
        guard let read = try? await reading.value else { return }
        // A new sheet nobody touched yet opens as it is after this, too: «Cancelar» just closes.
        let untouched = expense == nil && openedState == fieldsState
        pastExpenses = read.past
        merchantIndex = read.index
        latestCategories = read.latest
        knownCategories = Self.categoryOrder.order(for: Self.orderDay, fresh: read.known)
        knownCards = read.cards
        siblings = read.siblings.compactMap { context.model(for: $0) as? Expense }
        refreshMerchant(merchant)
        // What the merchant fills in, now that what you chose for it before is known.
        if expense == nil, !categoryCleared, trimmedCategory.isEmpty || categoryAutofilled {
            autofillCategory()
        }
        if untouched { openedState = fieldsState }
    }

    /// The category the merchant brings: yours, else the catalog's guess; none clears one that
    /// was filled in. Said to VoiceOver once typing settles: it changed rows away, unsaid (2026-11-18).
    private func autofillCategory() {
        let before = category
        category = suggestedCategory ?? ""
        categoryAutofilled = suggestedCategory != nil
        categoryAnnouncement?.cancel()
        guard voiceOver, let suggestedCategory, category != before else { return }
        let spoken = String(localized: "Categoría sugerida: \(CategoryStyle.shown(suggestedCategory)).")
        categoryAnnouncement = Task { @MainActor in
            try? await Task.sleep(for: Self.typingSettles)
            guard !Task.isCancelled else { return }
            AccessibilityNotification.Announcement(spoken).post()
        }
    }

    /// How many others «Cambiar también los otros» would change, once typing settles.
    private func countOthers() async {
        try? await Task.sleep(for: Self.countSettles)
        guard !Task.isCancelled else { return }
        let count = backfill?.pending(in: siblings).count ?? 0
        withAnimation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion)) { pendingOthers = count }
    }

    /// What `countOthers` is worked out again for.
    private struct OthersKey: Equatable {
        let name: String
        let category: String
        let siblings: Int
    }

    private var othersKey: OthersKey {
        OthersKey(name: savedName, category: trimmedCategory, siblings: siblings.count)
    }

    /// A pause in typing: what is said for it waits this long, not every key (2026-11-18).
    private static let typingSettles = Duration.milliseconds(600)
    /// A shorter one for the count of others: the toggle comes soon after a name is fixed.
    private static let countSettles = Duration.milliseconds(250)

    /// The note under the amount after a paste (2026-11-18).
    struct PasteNote: Equatable {
        let text: String
        /// For a paste with no amount in it: what the field went back to.
        var restored: String?

        /// Whether the amount now in the field (`amount`) answers it. A currency not read stays
        /// until the amount is emptied: the field's own rewrite of the paste is a change too. A
        /// paste not read stays while the field holds what it went back to, or the paste itself
        /// on its way out (never an amount); anything else typed answers it.
        func clears(with amount: String) -> Bool {
            guard let restored else { return amount.isEmpty }
            guard amount != restored else { return false }
            return amount.isEmpty || AmountParser.parseTyped(amount) != nil
        }
    }

    /// The fixed expense a copy came from, by its id (`RecurringExpenses.original(of:in:)`).
    private func originalOfCopy(_ expense: Expense) -> Expense? {
        RecurringExpenses.original(of: expense, in: context)
    }

    /// «No cuenta»: leaves it out for the chosen reason; counting again counts it in full and
    /// keeps the reason for next time.
    private func setCounts(_ expense: Expense) {
        if counts {
            if expense.isUncounted { expense.markCounted() }
        } else if !expense.isUncounted || reason != (expense.reason ?? .reimbursed) {
            // Untouched, an expense that came without a reason (an old CSV) keeps none.
            expense.markUncounted(reason)
        }
    }

    private struct PaidCharge: Equatable {
        let due: Date
        let day: Int?
    }

    /// The day of the month a fixed expense already repeating was asked for («31» charged on
    /// the 30th), while its date and rule stay: what `setRepeats` keeps, and what is said.
    private var askedDay: Int? {
        if let paidCharge, date == expense?.date { return rule.kind == .months ? paidCharge.day : nil }
        guard let expense, expense.repeatsMonthly == true, expense.date == date, expense.rule == rule
        else { return nil }
        return expense.repeatDay
    }

    /// Turning it on starts counting from the expense's own month; turning it off stops it.
    ///
    /// - `dateUnchanged`: the date wasn't moved. A fixed expense already repeating by the same
    ///   rule keeps the day asked for: rent «día 31» first charged on Nov 30 went to the 30th on
    ///   any save, even one that only changed the amount (2026-11-18).
    /// - Turned off on an original still repeating, it stops as «Dejar de repetir» does
    ///   (`RecurringExpenses.stopRepeating`): with its fields only emptied, the rent became
    ///   everyday spending and «Hoy puedes gastar» dropped at once (2026-11-18).
    static func setRepeats(_ expense: Expense, repeats: Bool, rule: RepeatRule, date: Date,
                           dateUnchanged: Bool = false, now: Date = AppClock.now) {
        guard repeats else {
            if expense.repeatsMonthly == true {
                RecurringExpenses.stopRepeating(expense)
            } else {
                expense.repeatsMonthly = nil
                expense.repeatsThrough = nil
                expense.repeatDay = nil
                expense.repeatRule = nil
            }
            return
        }
        let keepsDay = dateUnchanged && expense.repeatsMonthly == true && expense.rule == rule
        let asked = keepsDay ? expense.repeatDay : nil
        let day = rule.kind == .months ? (asked ?? Calendar.current.component(.day, from: date)) : nil
        expense.repeatsThrough = RecurringExpenses.repeatsThrough(
            for: date, rule: rule, day: day, wasRepeating: expense.repeatsMonthly == true,
            current: expense.repeatsThrough, now: now)
        expense.repeatsMonthly = true
        expense.repeatRule = rule.stored
        // The day of the month matters only to what repeats by months.
        expense.repeatDay = day
    }

    private func save() {
        guard let parsed, !savedOnce else { return }
        // Deleted while the sheet was open (Siri, another device): nothing left to change, and
        // «Cambios guardados» would be untrue.
        if let expense, expense.modelContext == nil || expense.isDeleted {
            dismiss()
            return
        }
        // «Se repite» turned off on a fixed expense still repeating: asked first, as «Dejar de
        // repetir» is (2026-11-18).
        if expense != nil, repeatState.how != nil, !repeatsMonthly, !stopConfirmed {
            confirmingStop = true
            return
        }
        let name = savedName
        // With no merchant typed the category names it; that is not a merchant to learn.
        let typedMerchant = !trimmedMerchant.isEmpty
        let cardName = card.trimmingCharacters(in: .whitespaces)
        let categoryName = trimmedCategory
        let value = isRefund ? -parsed.value.magnitude : parsed.value.magnitude
        // Saved as its ISO code, never "$": a bare "$" would follow the month's currency and
        // change meaning if that is switched later.
        if let expense {
            // The amount as it was, unless it was typed again (only the sign may change).
            let magnitude = amountText == loadedAmountText ? expense.amount.magnitude : parsed.value.magnitude
            expense.amount = isRefund ? -magnitude : magnitude
            let before = CurrencyResolver.isoCode(for: expense.currencyMarker,
                                                  primary: CurrencyPreference.current)
            if before != currency { expense.currencyMarker = currency }
            // What this correction teaches, read before the expense changes under it.
            let sent = expense.merchant
            let renamed = name != sent
            let choseCategory = categoryName != (expense.category ?? "")
            let categoryIsTheirs = choseCategory || !expense.hasSuggestedCategory
            let others = changesOthers ? (backfill?.pending(in: siblings) ?? []) : []
            // A name typed here reads as typed, and the model leaves it alone.
            if renamed { expense.displayName = name }
            expense.merchant = name
            expense.card = cardName.isEmpty ? nil : cardName
            // Another category is a choice; keeping the suggested one leaves it a suggestion,
            // and taking it off means none, not «suggest another».
            if choseCategory {
                expense.categorySource = categoryName.isEmpty ? Expense.clearedCategory : nil
            }
            expense.category = categoryName.isEmpty ? nil : categoryName
            let dateUnchanged = expense.date == date
            expense.date = date
            let counted = !expense.isUncounted
            setCounts(expense)
            let settle = RepeatSwitch.apply(repeatChoice, to: expense, from: repeatState, dateUnchanged: dateUnchanged,
                                            sent: renamed ? sent : nil, countsChanged: counted == expense.isUncounted, in: context)
            if removesPlace {
                expense.latitude = nil
                expense.longitude = nil
                expense.placeName = nil
            }
            // The others asked for, in the same save: all of it is kept, or none of it.
            for other in others { MerchantBackfill.apply(other.change, to: other.expense) }
            guard persist(after: expense, settle: settle, retry: save) else { return }
            // Only once it is saved: what Wallet sends as the old name comes in with this one
            // from now on, under this category. The newest choice wins, even when this expense
            // is older than others from the same place (`MerchantRules.learn`).
            if typedMerchant, renamed || choseCategory {
                UserCatalog.learnRule(sent: sent, name: name, category: categoryName,
                                      choseCategory: choseCategory, categoryIsTheirs: categoryIsTheirs)
            }
            settleNotice(expense)
            announceSaved(String(localized: "Cambios guardados"))
        } else {
            // Left alone, the date is the moment of «Guardar», not of opening the sheet.
            if !dateChosen { date = AppClock.now }
            let summary = summaryLine(withCategory: true)
            let new = Expense(
                amount: value,
                currencyMarker: currency,
                merchant: name,
                card: cardName.isEmpty ? nil : cardName,
                date: date,
                category: categoryName.isEmpty ? nil : categoryName
            )
            // A place picked from the suggestions reads as it did before.
            if typedMerchant {
                var same = FetchDescriptor<Expense>(predicate: #Predicate { $0.merchant == name },
                                                    sortBy: [SortDescriptor(\.date, order: .reverse)])
                same.fetchLimit = 1
                new.displayName = (try? context.fetch(same))?.first?.displayName
            }
            setCounts(new)
            savedOnce = true
            context.insert(new)
            let settle = RepeatSwitch.apply(repeatChoice, to: new, from: .off, dateUnchanged: false, in: context)
            guard persist(after: new, settle: settle, retry: save) else {
                // Not saved: «Guardar» can be tried again with what was typed.
                savedOnce = false
                return
            }
            // Only once it is saved, as on a correction: a failed save taught «Oxxo → Antojos»
            // for an expense that never was (2026-11-18). Only a category picked is learned: one
            // filled in from the merchant is not a choice.
            if typedMerchant, !categoryName.isEmpty, !categoryAutofilled {
                UserCatalog.learnCategory(categoryName, for: name)
            }
            settleNotice(new)
            onSave?(new.persistentModelID)
            finishDraft()
            announceSaved(String(localized: "Anotado: \(summary)"))
            // Written down as it happens: where the iPhone is, if «Guardar dónde pagas» is on.
            // After it's saved, so waiting for the place never holds the expense.
            if abs(date.timeIntervalSinceNow) < 15 * 60 {
                Task { @MainActor in
                    ExpenseRecorder.addPlace(await PaymentPlace.current(), to: new, in: context)
                }
            }
        }
        dismiss()
    }
}

/// The ways to pay offered to pick from, the same in the expense sheet and «Nuevo gasto fijo».
enum PaymentChoices {
    /// The ones set up, cash (always there, nothing to set up), then cards past payments came
    /// with, then the current one; each name once.
    static func names(sources: [LabeledIcon], known: [String], current: String) -> [String] {
        var names = sources.map(\.name)
        if !names.contains(where: { UserCatalog.same($0, "Efectivo") }) { names.append("Efectivo") }
        for name in known + [current] where !name.isEmpty && !names.contains(where: { UserCatalog.same($0, name) }) {
            names.append(name)
        }
        return names
    }

    static func icon(for name: String, sources: [LabeledIcon]) -> String {
        sources.first { UserCatalog.same($0.name, name) }?.icon
            ?? (UserCatalog.same(name, "Efectivo") ? "banknote" : "creditcard")
    }

    /// Cards from past payments, most used first.
    static func mostUsedCards(_ cards: [String?], limit: Int = 4) -> [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for card in cards {
            guard let name = card?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
            counts[UserCatalog.fold(name), default: (name, 0)].count += 1
        }
        let ranked = counts.values.sorted { $0.count > $1.count }
        return ranked.prefix(limit).map(\.name)
    }
}

/// What the expense sheet reads from the history once it is up, read off the main thread
/// (2026-11-18): with 5,000 expenses, reading them as the sheet came up held it and its keyboard.
/// Only values cross back; the others from the same merchant as their ids, found again in the
/// sheet's own context.
@ModelActor
actor ExpenseSheetHistory {
    struct Read: Sendable {
        var past: [CategorizedExpense]
        var index: MerchantSuggestions.Index
        var latest: [String: String]
        var known: [String]
        var cards: [String]
        var siblings: [PersistentIdentifier]
    }

    func knownCategories() throws -> [String] {
        CategoryMemory.known(in: try modelContext.fetch(FetchDescriptor<Expense>()).map(\.categorized))
    }

    /// - `siblingTexts`: the texts the expense's merchant arrives as (`MerchantRules.texts`);
    ///   `nil` for a new expense or a fixed one, which have no others to change.
    func read(siblingTexts: Set<String>?, excluding own: PersistentIdentifier?) throws -> Read {
        let history = try modelContext.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
        let past = history.map(\.categorized)
        var siblings: [PersistentIdentifier] = []
        if let siblingTexts {
            siblings = history.filter { other in
                other.persistentModelID != own && !other.isFixed
                    && siblingTexts.contains(MerchantKey.normalized(other.merchant))
            }.map(\.persistentModelID)
        }
        return Read(past: past, index: MerchantSuggestions.Index(past),
                    latest: CategoryMemory.latest(in: past), known: CategoryMemory.known(in: past),
                    cards: PaymentChoices.mostUsedCards(history.prefix(300).map(\.card)),
                    siblings: siblings)
    }
}

/// The map under an expense, as Wallet shows it under a charge, with the place's name.
private struct PlaceMap: View {
    let expense: Expense
    let coordinate: CLLocationCoordinate2D
    /// Marks the place to go on «Guardar»; nothing changes until then.
    let onRemove: () -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 400,
                                                           longitudinalMeters: 400)),
                interactionModes: []) {
                Marker(expense.shownName, coordinate: coordinate)
                    .tint(Theme.brass)
            }
            .frame(height: Theme.Size.mapPreview)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel))
            .accessibilityLabel("Mapa de dónde se pagó")
            if let name = expense.placeName {
                Text(name)
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("lugar")
            }
            DestructiveRowButton("Quitar ubicación", action: onRemove)
        }
        .padding(.vertical, Theme.Space.xs)
        .task { await nameThePlace() }
    }

    /// The street and neighborhood, once, kept with the expense.
    private func nameThePlace() async {
        guard expense.placeName == nil else { return }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let place = try? await request.mapItems.first else { return }
        // The short address is the street and neighborhood; the city follows when it isn't in it.
        let parts = [place.address?.shortAddress ?? place.name, place.addressRepresentations?.cityName]
            .compactMap { $0 }
        var seen: [String] = []
        for part in parts where !seen.contains(part) { seen.append(part) }
        // Looked up over the network: the expense may have been deleted meanwhile (2026-12-22).
        guard !seen.isEmpty, expense.modelContext != nil, !expense.isDeleted else { return }
        expense.placeName = seen.joined(separator: ", ")
        try? context.save()
    }
}

private extension View {
    /// A row of the category section: no separator, the form's side margins, and the vertical
    /// room given here so the grid's rows read as one.
    /// `sides`: in from the card's round corners, which cut the tiles at its edges (2026-12-23).
    func categoryRow(top: CGFloat, bottom: CGFloat, sides: CGFloat = Theme.Space.none) -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: top, leading: sides, bottom: bottom, trailing: sides))
    }

    /// A row on the paper itself, with no card, line or air of its own.
    func plainRow() -> some View {
        categoryRow(top: Theme.Space.none, bottom: Theme.Space.none)
    }
}

/// A row the list slides in. What it holds is told when to show (`shown`): the categories arrive
/// one by one while the room opens (`arriving`), and leave together, quickly, before it closes.
private struct ArrivingRow<Content: View>: View {
    var leaving: Bool
    @ViewBuilder var content: (Bool) -> Content
    @State private var arrived = false

    var body: some View {
        content(arrived && !leaving)
            .onAppear { arrived = true }
    }
}

private extension View {
    /// The categories «Ver más» brings: all together, one quick fade once the room is open
    /// (owner, 2026-12-10: one by one did not please, and the per-tile delay also slowed every
    /// later pick in that area). The animation rides only on `shown`, never on a choice.
    func arriving(shown: Bool) -> some View {
        modifier(Arriving(shown: shown))
    }
}

private struct Arriving: ViewModifier {
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? Theme.Opacity.visible : Theme.Opacity.hidden)
            .animation(Theme.Motion.animation(shown ? Theme.Motion.revealIn : Theme.Motion.revealOut, reduceMotion: reduceMotion),
                       value: shown)
    }
}
