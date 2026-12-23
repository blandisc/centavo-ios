import CentavoCore
import SwiftData
import SwiftUI

/// «Pagos y categorías»: the ways someone pays (one of them the default for what they
/// write down by hand), the categories of their own, each with its icon, and the way into
/// «Lo que recuerdo» (what each merchant is called and filed under).
struct CatalogSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @AppStorage(UserCatalog.sourcesKey) private var storedSources = ""
    @AppStorage(UserCatalog.defaultSourceKey) private var defaultSource = ""
    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.hiddenCategoriesKey) private var storedHidden = ""
    @AppStorage(UserCatalog.categoryColorsKey) private var storedCategoryColors = ""
    @AppStorage(UserCatalog.sourceColorsKey) private var storedSourceColors = ""
    /// Read here only to count what «Lo que recuerdo» holds, as it changes.
    @AppStorage(UserCatalog.merchantRenamesKey) private var storedRenames = ""
    @AppStorage(UserCatalog.categoryRulesKey) private var storedRules = ""
    /// The categories and cards the expenses use, read with only those two fields when the
    /// screen opens (audit 2026-11-02: a live query loaded every expense whole).
    @State private var used = UsedNames()
    @State private var editing: Editing?
    /// A card or category about to be deleted, waiting for «Borrar».
    @State private var confirmingRemoval: Editing?

    private enum Editing: Identifiable {
        case source(LabeledIcon?), category(LabeledIcon?)
        var id: String {
            switch self {
            case .source(let item): "s-" + (item?.name ?? "")
            case .category(let item): "c-" + (item?.name ?? "")
            }
        }
    }

    private var sources: [LabeledIcon] { UserCatalog.decode(storedSources) }
    private var categories: [LabeledIcon] { UserCatalog.decode(storedCategories) }
    private var hidden: [String] { UserCatalog.decodeNames(storedHidden) }

    /// The app's own categories and any other already used, less the ones made here (those
    /// are deleted instead): what can be hidden from the picker.
    private var others: [String] {
        var names: [String] = []
        for name in CategoryStyle.common.map(\.name) + used.categories
        where !names.contains(where: { UserCatalog.same($0, name) })
            && !categories.contains(where: { UserCatalog.same($0.name, name) }) {
            names.append(name)
        }
        return names
    }

    private var colors: CatalogColors {
        CatalogColors(categories: storedCategoryColors, sources: storedSourceColors)
    }

    /// The color of a card or category, for its «Color» menu.
    private func color(_ name: String, _ kind: CatalogColors.Kind) -> Binding<Int> {
        Binding(get: { colors.index(name, kind: kind) },
                set: { CatalogColors.set($0, for: name, kind: kind) })
    }

    private func shows(_ name: String) -> Binding<Bool> {
        Binding(get: { !hidden.contains { UserCatalog.same($0, name) } }, set: { show in
            var list = hidden.filter { !UserCatalog.same($0, name) }
            if !show { list.append(name) }
            storedHidden = UserCatalog.encodeNames(list, keepingUnreadFrom: storedHidden)
        })
    }

    /// Cards that came with payments (Wallet names them) but were never set up here: they
    /// show beside the saved ones, so the screen is never empty for someone using Wallet.
    /// `used.cards` already comes one per card, not one per expense, and the saved ones are
    /// folded once: with thousands of expenses this ran on every redraw (2026-11-18).
    private var detectedCards: [String] {
        let saved = Set(sources.map { UserCatalog.fold($0.name) })
        return used.cards.filter { !saved.contains(UserCatalog.fold($0)) }
    }

    /// Every category in one place: yours first, then the usual ones and any other used.
    private var allCategories: [(name: String, icon: String, isCustom: Bool)] {
        categories.map { ($0.name, $0.icon, true) }
            + others.map { ($0, CategoryStyle.icon(for: $0, custom: categories), false) }
    }

    /// The ones used most this month first; the hidden ones last (C1, 2026-12-22).
    private var categoriesByUse: [(name: String, icon: String, isCustom: Bool)] {
        let ranked = allCategories.enumerated().map { place, item in
            let isHidden = hidden.contains { UserCatalog.same($0, item.name) }
            return (item: item, place: place, isHidden: isHidden, amount: used.month(category: item.name))
        }
        return ranked.sorted { a, b in
            if a.isHidden != b.isHidden { return !a.isHidden }
            if a.amount != b.amount { return a.amount > b.amount }
            return a.place < b.place
        }.map(\.item)
    }

    /// «$1,004»: what went to a category this month, whole.
    private func monthText(_ name: String) -> String {
        used.month(category: name).formatted(currencyStyle(CurrencyPreference.current).precision(.fractionLength(0)))
    }

    /// A card that came with payments gets a banknote if it is cash, a card otherwise.
    static func guessIcon(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.contains("efectivo") || folded.contains("cash") ? "banknote" : "creditcard"
    }

    /// Beside the way into «Lo que recuerdo»: how many have a name of the owner's («3 con
    /// nombre»), or with none named, how many it remembers at all.
    private var rememberedText: String {
        let sections = MerchantRules.sections(MerchantRules.list(renames: MerchantRenames(stored: storedRenames),
                                                                 categories: CategoryRules(stored: storedRules)))
        let mexico = Locale(identifier: "es_MX")
        if !sections.named.isEmpty {
            let named = sections.named.count.formatted(.number.locale(mexico))
            return String(localized: "\(named) con nombre")
        }
        switch sections.categoryOnly.count {
        case 0: return String(localized: "Nada aún")
        case 1: return String(localized: "1 comercio")
        default:
            let merchants = sections.categoryOnly.count.formatted(.number.locale(mexico))
            return String(localized: "\(merchants) comercios")
        }
    }

    /// Three across on an iPhone, the same grid as the expense sheet (owner, 2026-11-11): at
    /// four, «Suscripciones» did not fit and came out in smaller letters than the rest.
    /// One per row with accessibility sizes, where a name needs the whole width.
    private var columns: [GridItem] { CategoryTile.columns(for: typeSize) }

    /// Under the ways of paying: with none, what to add; with some, only the marks that are on
    /// screen get their line (owner, 2026-11-11: it explained ★ and ))) to an empty square).
    @ViewBuilder private var sourcesFooter: some View {
        let sources = self.sources
        let detectedCards = self.detectedCards
        let hasDefault = sources.contains { UserCatalog.same($0.name, defaultSource) }
        let star = Text("\(Image(systemName: "star.fill")) ya viene elegida.")
        let wave = Text("\(Image(systemName: "wave.3.right")) llegó de Wallet.")
        // VoiceOver says what each mark means, not the symbol's name («Tres ondas de señal hacia
        // la derecha llegó en tus pagos…», fourth QA round, 2026-11-19).
        let starSpoken = String(localized: "Con estrella: ya viene elegida.")
        let waveSpoken = String(localized: "Con ondas: llegó de Wallet.")
        if sources.isEmpty && detectedCards.isEmpty {
            HintText("Agrega tus formas de pago (débito, crédito, efectivo…).")
        } else if hasDefault && !detectedCards.isEmpty {
            HintText(Text("\(star) \(wave)"))
                .accessibilityLabel(starSpoken + " " + waveSpoken)
        } else if hasDefault {
            HintText(star)
                .accessibilityLabel(starSpoken)
        } else if !detectedCards.isEmpty {
            HintText(wave)
                .accessibilityLabel(waveSpoken)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                sourcesSection
                categoriesSection
                merchantsSection
            }
            .ticketForm()
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Pagos y categorías")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                        .font(.ticket(.footnoteStrong))
                }
            }
            .sheet(item: $editing) { editor($0) }
            .confirmsRemoval(of: $confirmingRemoval, question: removalQuestion) { item in
                switch item {
                case .source(let source?): remove(source)
                case .category(let category?): removeCategory(category)
                default: break
                }
            }
            .onAppear { used = UsedNames.read(in: context) }
            // A payment that lands, or iCloud, while it is open.
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
                used = UsedNames.read(in: context)
            }
        }
    }

    // MARK: Sections (apart from `body`: one long chain took the CI's compiler too long)

    private var sourcesSection: some View {
        Section {
            LazyVGrid(columns: columns, spacing: Theme.Space.s) {
                ForEach(sources) { source in
                    let isDefault = UserCatalog.same(source.name, defaultSource)
                    Menu {
                        if !isDefault {
                            Button("Usar por defecto", systemImage: "star") { defaultSource = source.name }
                        }
                        Button("Editar", systemImage: "pencil") { editing = .source(source) }
                        ColorMenu(selection: color(source.name, .source))
                        Button("Borrar", systemImage: "trash", role: .destructive) {
                            confirmingRemoval = .source(source)
                        }
                    } label: {
                        CategoryTile(name: CategoryStyle.shown(source.name), icon: source.icon, color: colors.source(source.name),
                                    badge: isDefault ? "star.fill" : nil, twoLines: true)
                    }
                    .accessibilityLabel(Self.sourceLabel(source.name, isDefault: isDefault))
                    .accessibilityIdentifier("fuente-\(source.name)")
                }
                ForEach(detectedCards, id: \.self) { card in
                    Menu {
                        Button("Usar por defecto", systemImage: "star") {
                            save(LabeledIcon(name: card, icon: Self.guessIcon(card)), replacing: nil)
                            defaultSource = card
                        }
                        Button("Elegir ícono", systemImage: "square.grid.2x2") {
                            editing = .source(LabeledIcon(name: card, icon: Self.guessIcon(card)))
                        }
                        ColorMenu(selection: color(card, .source))
                    } label: {
                        CategoryTile(name: CategoryStyle.shown(card), icon: Self.guessIcon(card), color: colors.source(card),
                                    badge: "wave.3.right", twoLines: true)
                    }
                    .accessibilityLabel("\(CategoryStyle.shown(card)), llegó en tus pagos")
                    .accessibilityIdentifier("fuente-\(card)")
                }
            }
            .listRowInsets(EdgeInsets())
        } header: {
            CaptionHeader("Formas de pago") {
                Button { editing = .source(nil) } label: {
                    LinkActionLabel("Nueva", systemImage: "plus", fillsWidth: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Nueva forma de pago")
                .accessibilityIdentifier("agregar-fuente")
            }
        } footer: {
            sourcesFooter
        }
        .listRowBackground(Color.clear)
    }

    private var categoriesSection: some View {
        Section {
            LazyVGrid(columns: columns, spacing: Theme.Space.s) {
                ForEach(categoriesByUse, id: \.name) { item in
                    let shown = shows(item.name)
                    Menu {
                        Button(Self.visibilityTitle(shown: shown.wrappedValue),
                               systemImage: shown.wrappedValue ? "eye.slash" : "eye") {
                            withAnimation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion)) {
                                shown.wrappedValue.toggle()
                            }
                        }
                        ColorMenu(selection: color(item.name, .category))
                        if item.isCustom, let custom = categories.first(where: { $0.name == item.name }) {
                            Button("Editar", systemImage: "pencil") { editing = .category(custom) }
                            Button("Borrar", systemImage: "trash", role: .destructive) {
                                confirmingRemoval = .category(custom)
                            }
                        }
                    } label: {
                        CategoryTile(name: CategoryStyle.shown(item.name), icon: item.icon, color: colors.category(item.name),
                                    badge: shown.wrappedValue ? nil : "eye.slash",
                                    dimmed: !shown.wrappedValue, twoLines: true,
                                    detail: monthText(item.name))
                    }
                    .accessibilityLabel([Self.categoryLabel(item.name, shown: shown.wrappedValue), monthText(item.name)]
                        .joined(separator: ", "))
                    .accessibilityIdentifier("mostrar-\(item.name)")
                }
            }
            .listRowInsets(EdgeInsets())
        } header: {
            CaptionHeader("Categorías") {
                Button { editing = .category(nil) } label: {
                    LinkActionLabel("Nueva", systemImage: "plus", fillsWidth: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Nueva categoría")
                .accessibilityIdentifier("agregar-categoria")
            }
        } footer: {
            HintText("Lo que llevas este mes en cada una. Toca una para cambiarla u ocultarla.")
        }
        .listRowBackground(Color.clear)
    }

    private var merchantsSection: some View {
        Section {
            NavigationLink {
                Deferred { MerchantRulesView() }
            } label: {
                IconRow("Lo que recuerdo", systemImage: "bookmark") {
                    Text(rememberedText)
                        .font(.ticket(.detail))
                        .foregroundStyle(Theme.muted)
                }
            }
            .accessibilityIdentifier("lo-que-recuerdo")
        } header: {
            Text("Comercios").ticketCaption()
        } footer: {
            HintText("El nombre y la categoría que le pusiste a cada comercio.")
        }
        .listRowBackground(Theme.surface)
    }

    /// The sheet of a card or a category, new or to change.
    @ViewBuilder private func editor(_ item: Editing) -> some View {
        switch item {
        case .source(let source):
            LabeledIconSheet(title: "Forma de pago",
                             prompt: "Débito, crédito, efectivo…", icons: UserCatalog.sourceIcons,
                             taken: sources.map(\.name), initial: source,
                             // One that only arrived in payments isn't in the list: nothing to delete.
                             onDelete: source.flatMap { item in
                                 sources.contains { UserCatalog.same($0.name, item.name) } ? { remove(item) } : nil
                             },
                             deleteQuestion: source.map { removalQuestion(.source($0)) },
                             isDefault: source.map { UserCatalog.same($0.name, defaultSource) }
                                ?? sources.isEmpty,
                             onSetDefault: setDefault, colorKind: .source,
                             siblings: sources.map(\.name) + detectedCards, commit: { saved in
                // The expenses first: if they can't be saved, nothing else changes.
                if let source {
                    guard rename(.card, from: source.name, to: saved.name) else { return false }
                }
                save(saved, replacing: source)
                return true
            }, onSave: { _ in })
        case .category(let category):
            LabeledIconSheet(title: Self.categorySheetTitle(isNew: category == nil),
                             prompt: "Mascotas, Gimnasio…", icons: UserCatalog.categoryIcons,
                             taken: categories.map(\.name) + CategoryStyle.common.map(\.name),
                             initial: category,
                             onDelete: category.map { item in { removeCategory(item) } },
                             deleteQuestion: category.map { removalQuestion(.category($0)) },
                             colorKind: .category, siblings: allCategories.map(\.name), commit: { saved in
                var list = categories
                if let category, let index = list.firstIndex(of: category) {
                    // The expenses first: if they can't be saved, nothing else changes.
                    guard rename(.category, from: category.name, to: saved.name) else { return false }
                    list[index] = saved
                    UserCatalog.renameCategory(category.name, to: saved.name)
                    // A hidden one stays hidden under its new name.
                    if hidden.contains(where: { UserCatalog.same($0, category.name) }) {
                        let renamed = hidden.map { UserCatalog.same($0, category.name) ? saved.name : $0 }
                        storedHidden = UserCatalog.encodeNames(renamed, keepingUnreadFrom: storedHidden)
                    }
                } else { list.append(saved) }
                storedCategories = UserCatalog.encode(list, keepingUnreadFrom: storedCategories)
                UserCatalog.markDeleted(saved.name, false)
                return true
            }, onSave: { _ in })
        }
    }

    private enum Renamed { case category, card }

    /// A category or card renamed here renames it in the expenses that have it too, all in one
    /// save, and in the fixed expenses still to start: otherwise the old name stays on them and
    /// the category is split in two (audit 2026-11-02). Same comparison as everywhere: case,
    /// accents and spaces don't count. A card's new name is also remembered, so Wallet's next
    /// payment with the old one arrives renamed. `false` if the expenses couldn't be saved:
    /// then nothing changed, and it can be tried again.
    private func rename(_ kind: Renamed, from old: String, to new: String) -> Bool {
        guard old != new else { return true }
        let field: ReferenceWritableKeyPath<Expense, String?> = kind == .card ? \.card : \.category
        // Only the expenses that have that field at all, and a fetch that fails is a failed
        // rename (not «no expenses»): otherwise the catalog changes and the expenses keep the
        // old name. Accents and case can't go in a store predicate, so the exact comparison
        // stays in memory, over the narrowed list.
        let descriptor = kind == .card
            ? FetchDescriptor<Expense>(predicate: #Predicate { $0.card != nil })
            : FetchDescriptor<Expense>(predicate: #Predicate { $0.category != nil })
        let all: [Expense]
        do { all = try context.fetch(descriptor) } catch { return false }
        let matching = all.filter { $0[keyPath: field].map { UserCatalog.same($0, old) } ?? false }
        if !matching.isEmpty {
            for expense in matching { expense[keyPath: field] = new }
            do {
                try context.save()
            } catch {
                context.rollback()
                return false
            }
        }
        let plans = FixedPlan.saved
        let renamedPlans = plans.map { plan -> FixedPlan in
            var plan = plan
            switch kind {
            case .category: if plan.category.map({ UserCatalog.same($0, old) }) == true { plan.category = new }
            case .card: if plan.card.map({ UserCatalog.same($0, old) }) == true { plan.card = new }
            }
            return plan
        }
        if renamedPlans != plans { FixedPlan.save(renamedPlans) }
        if kind == .card { UserCatalog.learnCardRename(old, to: new) }
        used = UsedNames.read(in: context)
        return true
    }

    /// What «Borrar» asks first. Deleting never touches the expenses, so one that expenses
    /// still have does not leave the screen: a card comes back as one that «llegó en tus pagos»,
    /// a category as one already used. Said before, with how many, so it does not look like
    /// the delete failed (owner, 2026-11-11).
    private func removalQuestion(_ item: Editing) -> TicketQuestion {
        switch item {
        case .source(let source):
            let count = used.count(card: source?.name ?? "")
            let note: String
            if count > 0 {
                note = String(localized: "Seguirá en la lista porque llegó en tus pagos. Tus gastos no cambian.")
            } else {
                note = String(localized: "Los gastos que ya la tienen no cambian.")
            }
            return TicketQuestion(
                title: String(localized: "¿Borrar esta forma de pago?"), name: source.map { CategoryStyle.shown($0.name) },
                detail: count > 0 ? Self.haveIt(count) : nil, note: note)
        case .category(let category):
            let count = used.count(category: category?.name ?? "")
            let note: String
            if count > 0 {
                note = String(localized: "Seguirá en la lista porque tus gastos la usan. Tus gastos no cambian.")
            } else {
                note = String(localized: "Los gastos que ya la tienen no cambian.")
            }
            return TicketQuestion(
                title: String(localized: "¿Borrar esta categoría?"), name: category.map { CategoryStyle.shown($0.name) },
                detail: count > 0 ? Self.haveIt(count) : nil, note: note)
        }
    }

    /// «1 gasto la tiene», «12 gastos la tienen».
    static func haveIt(_ count: Int) -> String {
        if count == 1 { return String(localized: "1 gasto la tiene") }
        let shown = count.formatted(.number.locale(Locale(identifier: "es_MX")))
        return String(localized: "\(shown) gastos la tienen")
    }

    /// What VoiceOver says of a card: its name, and whether it is the default one.
    /// The app's own names («Efectivo») in the iPhone's language.
    static func sourceLabel(_ name: String, isDefault: Bool) -> String {
        let title = CategoryStyle.shown(name)
        if isDefault { return String(localized: "\(title), por defecto") }
        return title
    }

    /// What VoiceOver says of a category: its name, and whether it is hidden when writing one down.
    static func categoryLabel(_ name: String, shown: Bool) -> String {
        let title = CategoryStyle.shown(name)
        if shown { return title }
        return String(localized: "\(title), oculta")
    }

    /// The menu's first button: hide it when writing one down, or show it again.
    static func visibilityTitle(shown: Bool) -> String {
        if shown { return String(localized: "Ocultar al anotar") }
        return String(localized: "Mostrar al anotar")
    }

    /// The category sheet's title: a new one, or one of yours being changed.
    static func categorySheetTitle(isNew: Bool) -> LocalizedStringResource {
        if isNew { return "Nueva categoría" }
        return "Editar categoría"
    }

    /// «Usar por defecto» in the card's sheet: on makes it the one already chosen; off on the
    /// current one leaves none chosen.
    private func setDefault(_ name: String, _ on: Bool) {
        if on {
            defaultSource = name
        } else if UserCatalog.same(defaultSource, name) {
            defaultSource = ""
        }
    }

    private func save(_ source: LabeledIcon, replacing old: LabeledIcon?) {
        var list = sources
        if let old, let index = list.firstIndex(of: old) {
            list[index] = source
            if UserCatalog.same(defaultSource, old.name) { defaultSource = source.name }
        } else {
            list.append(source)
            // The first one is the default until another is chosen.
            if defaultSource.isEmpty { defaultSource = source.name }
        }
        storedSources = UserCatalog.encode(list, keepingUnreadFrom: storedSources)
    }

    /// Expenses that have a deleted category keep it, and if any does it stays in the picker;
    /// it is just never filled in on its own again.
    private func removeCategory(_ category: LabeledIcon) {
        storedCategories = UserCatalog.encode(categories.filter { $0 != category }, keepingUnreadFrom: storedCategories)
        UserCatalog.markDeleted(category.name, true)
        UserCatalog.setColor(nil, for: category.name, key: UserCatalog.categoryColorsKey)
    }

    private func remove(_ source: LabeledIcon) {
        let list = sources.filter { $0 != source }
        storedSources = UserCatalog.encode(list, keepingUnreadFrom: storedSources)
        UserCatalog.setColor(nil, for: source.name, key: UserCatalog.sourceColorsKey)
        if UserCatalog.same(defaultSource, source.name) { defaultSource = list.first?.name ?? "" }
    }
}

/// The names the expenses use, newest first: categories most used first, cards as they come.
/// Only those fields are read from the store.
private struct UsedNames {
    var categories: [String] = []
    /// Each card once, as it first came (newest first, trimmed), never empty. Before it was one
    /// per expense and the screen compared thousands of them on every redraw (2026-11-18).
    var cards: [String] = []
    /// How many expenses have each card, by `UserCatalog.fold` of its name.
    var cardCounts: [String: Int] = [:]
    /// How many expenses have each category, by its name as the app compares them.
    var categoryCounts: [String: Int] = [:]
    /// What went to each category this month, in the main currency.
    var monthTotals: [CategoryTotal] = []

    func month(category name: String) -> Decimal {
        monthTotals.reduce(0) { sum, total in
            total.category.map { UserCatalog.same($0, name) } == true ? sum + total.amount : sum
        }
    }

    /// How many expenses have this card, compared as everywhere (case, accents and spaces don't count).
    func count(card name: String) -> Int {
        cardCounts[UserCatalog.fold(name)] ?? 0
    }

    func count(category name: String) -> Int {
        categoryCounts.reduce(0) { $0 + (UserCatalog.same($1.key, name) ? $1.value : 0) }
    }

    static func read(in context: ModelContext) -> UsedNames {
        var descriptor = FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.propertiesToFetch = [\.category, \.card, \.date]
        let rows = (try? context.fetch(descriptor)) ?? []
        let history = rows.map { CategorizedExpense(merchant: "", category: $0.category, date: $0.date) }
        var counts: [String: Int] = [:]
        var cards: [String] = []
        var cardCounts: [String: Int] = [:]
        for row in rows {
            if let card = row.card?.trimmingCharacters(in: .whitespaces), !card.isEmpty {
                let key = UserCatalog.fold(card)
                if cardCounts[key] == nil { cards.append(card) }
                cardCounts[key, default: 0] += 1
            }
            guard let category = row.category, !category.isEmpty else { continue }
            counts[category, default: 0] += 1
        }
        return UsedNames(categories: CategoryMemory.known(in: history), cards: cards,
                         cardCounts: cardCounts, categoryCounts: counts, monthTotals: monthTotals(in: context))
    }

    private static func monthTotals(in context: ModelContext) -> [CategoryTotal] {
        guard let month = Calendar.current.dateInterval(of: .month, for: AppClock.now) else { return [] }
        let start = month.start, end = month.end
        let rows = (try? context.fetch(FetchDescriptor<Expense>(
            predicate: #Predicate { $0.date >= start && $0.date < end }))) ?? []
        return MonthSummarizer.summarize(rows.map(\.asAmount), inMonthOf: AppClock.now,
                                         primary: CurrencyPreference.current).categories
    }
}
