import CentavoCore
import Foundation
import SwiftData
import UIKit

/// **The one place where what the app does is written down** (2026-12-25). To tell something new:
/// write its `NewsItem` in `NewsBook`, put it in its version's `releases` and, if it stays, in
/// `everything`. The sheet at opening, «Novedades» in Settings and the tests take it from here.
struct NewsItem: Identifiable {
    /// Never changes and is never used again: it is how the iPhone knows what was told.
    let id: String
    let icon: String
    let title: LocalizedStringResource
    /// What the person gains, in one or two short sentences.
    let gain: LocalizedStringResource
    /// The example that plays in the sheet. Without one it is only listed.
    var demo: NewsDemo?
    /// Where «Pruébalo» goes; it only opens it. `nil`, the gain says how (a widget, Siri).
    var place: NewsPlace?
    /// What its row says it does.
    var verb: LocalizedStringResource = "Pruébalo"
    /// Whoever already uses it isn't told: for them it isn't new.
    var isInUse: @MainActor () -> Bool = { false }
}

/// The examples of the sheet, played with the pieces of «Hoy» (`NewsStage`).
enum NewsDemo { case charge, notice, report }

/// What a row opens. Adding one makes the compiler ask how to open it, here and in Settings.
enum NewsPlace: String, CaseIterable {
    case charges, notice, budget, calendar, categories, expense, wallet, backup, privacy, report
}

/// A version and what it brought. One with only fixes is written too, with no items: it says that
/// somebody thought about it.
struct NewsRelease: Identifiable {
    /// The app's version (`MARKETING_VERSION`), «0.2.0».
    let version: String
    let year: Int
    let month: Int
    let items: [NewsItem]
    var id: String { version }

    /// «Diciembre de 2026», in the app's language.
    var date: String {
        let day = Calendar.current.date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
        let text = day.formatted(.dateTime.month(.wide).year().locale(Locale.current))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

@MainActor
enum NewsBook {
    /// Newest first. In each, what matters most first: the sheet shows three at the most.
    static let releases: [NewsRelease] = [
        NewsRelease(version: "0.2.0", year: 2026, month: 12, items: [charges, notice, report, privacy]),
    ]

    /// «Todo lo que hace Al día».
    static let everything: [(name: LocalizedStringResource, items: [NewsItem])] = [
        ("Tu día", [today, calendar, categories]),
        ("Anotar", [wallet, cash]),
        ("Lo que se repite", [charges, notice, repeats]),
        ("Sin abrir la app", [widgets, siri]),
        ("Tus datos", [backup, privacy, report]),
    ]

    // MARK: 0.2.0

    static let charges = NewsItem(
        id: "cobros", icon: "repeat", title: "Cobros",
        gain: "La renta, el gimnasio y las suscripciones, en una lista. Al día aparta ese dinero antes de que se cobren.",
        demo: .charge, place: .charges, isInUse: { NewsCharges.first() != nil })

    static let notice = NewsItem(
        id: "avisarme-antes", icon: "bell.badge", title: "Avisarme antes",
        gain: "Tu iPhone te avisa un día antes del cobro que elijas. Si es de cada año, una semana antes.",
        demo: .notice, place: .notice,
        isInUse: { ReminderChoice.decode(ReminderBook.stored).values.contains(where: \.isOn) })

    static let report = NewsItem(
        id: "algo-no-se-anoto-bien", icon: "envelope", title: "Algo no se anotó bien",
        gain: "Cuéntanos con un correo ya escrito, sin montos, comercios ni tarjetas. Lo lees antes de mandarlo.",
        demo: .report, place: .report)

    static let privacy = NewsItem(
        id: "privacidad", icon: "hand.raised", title: "Privacidad",
        gain: "Qué se guarda y dónde, en una sola página.", place: .privacy, verb: "Leer")

    // MARK: What was already there

    private static let today = NewsItem(
        id: "hoy-puedes-gastar", icon: "target", title: "Hoy puedes gastar",
        gain: "Tu presupuesto menos tus cobros, entre los días del mes. Lo que hoy no gastas se queda para los días que siguen.", place: .budget)
    private static let calendar = NewsItem(
        id: "calendario", icon: "calendar", title: "Tu mes en calendario",
        gain: "Qué se cobra cada día y cuánto falta por cobrarse.", place: .calendar)
    private static let categories = NewsItem(
        id: "en-que-se-va", icon: "creditcard", title: "En qué se va",
        gain: "Tu gasto por categoría. Al día recuerda la que eliges para cada comercio.", place: .categories)
    private static let wallet = NewsItem(
        id: "wallet", icon: "wallet.pass", title: "Pagos que se anotan solos",
        gain: "Conectas Wallet una vez y lo que pagas con Apple Pay se anota solo. Si falta alguno, agrégalo con «+».", place: .wallet)
    private static let cash = NewsItem(
        id: "efectivo", icon: "banknote", title: "Lo que pagas en efectivo",
        gain: "Toca «+», pon el monto y listo.", place: .expense)
    private static let repeats = NewsItem(
        id: "pagos-que-se-repiten", icon: "square.on.square", title: "Pagos que se repiten",
        gain: "Si un pago se repite, Al día te propone agregarlo a tus cobros. Lo encuentras en el calendario.", place: .calendar)
    private static let widgets = NewsItem(
        id: "widgets", icon: "plus.app", title: "Tu cifra en la pantalla de inicio",
        gain: "Mantén el dedo en la pantalla de inicio, toca «Editar» y agrega el widget de Al día. También hay para la pantalla bloqueada.")
    private static let siri = NewsItem(
        id: "siri", icon: "waveform", title: "Pregúntale a Siri",
        gain: "«Cuánto puedo gastar hoy en Al día». O dile: «Anota un gasto en Al día».")
    private static let backup = NewsItem(
        id: "respaldo", icon: "lock.doc", title: "Respaldo diario",
        gain: "Una copia cada día, protegida con tu contraseña. Se configura una vez, en Ajustes y en la app Atajos.", place: .backup)

    /// Every news of every version, newest first.
    static var told: [NewsItem] { releases.flatMap(\.items) }
}

/// The charges somebody has, of the three kinds «Cobros» puts together: the ones that wait for their
/// payment, the ones Al día writes down and the ones still to start.
@MainActor
enum NewsCharges {
    /// Where they are looked for. The tests look in an empty one: the simulator's keeps the last run's.
    static var place: () -> ModelContext? = { (try? Store.container)?.mainContext }

    /// One to open. `nil`: there is none.
    static func first(in context: ModelContext? = place(), now: Date = AppClock.now) -> SubscriptionRoute? {
        if let one = SubscriptionBook.saved.first(where: { !$0.isCancelled(now: now) }) { return .detail(one.id) }
        let originals = FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true })
        if let one = (try? context?.fetch(originals))?.first(where: { $0.amount > 0 }) { return .expense(one.persistentModelID) }
        return FixedPlan.saved.first.map { .plan($0.id) }
    }
}

/// What this iPhone was told already.
@MainActor
enum NewsShelf {
    /// With a dot, so it stays out of the backup (as `UnreadNotice`): restored in a new iPhone, it
    /// would tell someone who just got here what is new since a version they never opened.
    static let key = "novedades.vistas"
    /// The most the sheet shows at once.
    static let most = 3

    /// At launch, before anything writes `onboarded`: only once the welcome was over can someone
    /// have had an earlier version.
    static func start(in defaults: UserDefaults = .standard, isNewPerson: Bool? = nil) {
        let isNew = isNewPerson ?? !defaults.bool(forKey: "onboarded")
        let stored = NewsLedger.opening(stored: defaults.string(forKey: key), isNewPerson: isNew, known: NewsBook.told.map(\.id))
        defaults.set(stored, forKey: key)
        #if DEBUG
        startExample(in: defaults)
        #endif
    }

    /// Not told yet and not in use, what matters most first.
    static func untold(in defaults: UserDefaults = .standard) -> [NewsItem] {
        let fresh = Set(NewsLedger.untold(NewsBook.told.map(\.id), stored: defaults.string(forKey: key) ?? ""))
        return NewsBook.told.filter { fresh.contains($0.id) && !$0.isInUse() }
    }

    /// The ones the sheet shows: with an example, three at the most. Empty, there is no sheet.
    static func presented(in defaults: UserDefaults = .standard) -> [NewsItem] {
        Array(untold(in: defaults).filter { $0.demo != nil }.prefix(most))
    }

    /// Everything there is today is told, shown or not: the rest is in «Novedades».
    static func markTold(in defaults: UserDefaults = .standard) {
        let stored = defaults.string(forKey: key) ?? ""
        defaults.set(NewsLedger.telling(NewsBook.told.map(\.id), stored: stored), forKey: key)
    }

    #if DEBUG
    /// The demo never tells anything by itself. `-centavo-novedades`: as if it came from an earlier
    /// version; `-centavo-novedades-vistas cobros`: that one was told already.
    private static func startExample(in defaults: UserDefaults) {
        guard DemoData.isRequested else { return }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-centavo-novedades") {
            let at = arguments.firstIndex(of: "-centavo-novedades-vistas").map { $0 + 1 } ?? arguments.endIndex
            defaults.set(at < arguments.endIndex ? arguments[at] : "", forKey: key)
        } else {
            markTold(in: defaults)
        }
    }
    #endif
}
