import CentavoCore
import SwiftData
import UIKit
import UserNotifications

/// Which charges are told before they come (`ReminderChoice`), kept next to the subscriptions.
enum ReminderBook {
    /// The answer to «¿Quieres un aviso…?» for the yearly ones there already were: asked once.
    static let suggestionID = "sugerencia-anuales"

    static var stored: String { PairedSave.read(ReminderChoice.key, from: SubscriptionBook.defaults) }

    /// What was said of a charge; `nil`, nothing yet.
    static func choice(_ id: String?) -> Bool? { id.flatMap { ReminderChoice.decode(stored)[$0]?.isOn } }

    /// When it was said; `nil`, nothing yet.
    static func since(_ id: String) -> Date? { ReminderChoice.decode(stored)[id]?.at }

    static func set(_ id: String, to isOn: Bool, at date: Date = AppClock.now) {
        PairedSave.write(ReminderChoice.setting(id, to: isOn, in: stored, now: date), to: ReminderChoice.key,
                         in: SubscriptionBook.defaults)
    }

    /// A charge that goes on under another id keeps what was said of it, and when: said again now, a
    /// yearly one already told would sound twice.
    static func carry(from old: String?, to new: String) {
        guard let old, old != new, let isOn = choice(old), choice(new) == nil else { return }
        set(new, to: isOn, at: since(old) ?? AppClock.now)
    }

    /// Noted by itself again, it is the one it was (`Subscription.series`), with what was last said of it.
    static func carryBack(from one: Subscription) {
        let id = one.id.uuidString, series = one.seriesID.uuidString
        guard id != series, let isOn = choice(id), choice(series) != isOn else { return }
        set(series, to: isOn)
    }
}

/// «Avisarme antes» in a sheet, until it is saved. A yearly charge comes with it on: those are the
/// ones forgotten. One that was already there never turns on by being opened and saved.
struct NoticeChoice: Equatable {
    /// Touched here, or said before.
    var chosen: Bool?
    private let said: Bool?
    /// How it repeated when the sheet opened; `nil`, it is new.
    private let openedRule: RepeatRule?
    /// The day it counted from then, and since when it was asked for.
    private let openedAnchor: Date?
    private let openedSince: Date?

    init() { (chosen, said, openedRule, openedAnchor, openedSince) = (nil, nil, nil, nil, nil) }

    init(id: String?, rule: RepeatRule, anchor: Date) {
        said = ReminderBook.choice(id)
        chosen = said
        openedRule = rule
        openedAnchor = anchor
        openedSince = id.flatMap(ReminderBook.since)
    }

    /// Its days are others than when the sheet opened: what was told of the old ones doesn't count.
    private func isMoved(_ rule: RepeatRule, _ anchor: Date) -> Bool {
        rule != openedRule || openedAnchor.map { !Calendar.current.isDate($0, inSameDayAs: anchor) } ?? true
    }

    /// Since when it would be asked for if it were saved now.
    func since(_ rule: RepeatRule, anchor: Date) -> Date {
        guard let openedSince, said == true, !isMoved(rule, anchor) else { return AppClock.now }
        return openedSince
    }

    func isOn(_ rule: RepeatRule) -> Bool { chosen ?? (ChargeReminders.isYearly(rule) && rule != openedRule) }

    var isTouched: Bool { chosen != said }

    /// Once the charge is saved, under the id it ended up with. The permission is asked here at the
    /// latest, and only if it is on.
    @MainActor func settle(_ id: String?, rule: RepeatRule, anchor: Date) {
        guard let id else { return }
        let isOn = isOn(rule)
        let isNewYearly = ChargeReminders.isYearly(rule) && rule != openedRule
        let isNews = isOn != (ReminderBook.choice(id) ?? false) || (isNewYearly && ReminderBook.choice(id) == nil)
        if isNews || (isOn && isMoved(rule, anchor)) { ReminderBook.set(id, to: isOn) }
        ChargeNotices.refresh()
        if isOn { Task { await ChargeNotices.ask() } }
    }
}

/// The notification before a charge (AV-A, 2026-12-24): worked out and kept by the iPhone, with no
/// server. All of them are put again on every change, so one paid, stopped or changed never sounds
/// as it was.
@MainActor
enum ChargeNotices {
    /// One notification, as it is handed to iOS.
    struct Notice: Equatable, Sendable {
        let id: String
        let title: String
        let body: String
        let fires: DateComponents
        /// What it opens: the charge, or «Cobros» when they are several.
        let link: URL
    }

    enum Access { case unasked, allowed, denied }

    nonisolated static let linkKey = "enlace"
    static let chargeHost = "cobro", listHost = "cobros"

    private struct Charge {
        let id: String
        let name: String
        let price: String
        let isEstimated: Bool
        let rule: RepeatRule
        let dues: [Date]
    }

    // MARK: What to tell

    /// `nil`: the expenses couldn't be read, and what is already waiting stays.
    static func notices(in context: ModelContext, now: Date = AppClock.now) -> [Notice]? {
        let on = Set(ReminderChoice.decode(ReminderBook.stored).values.filter(\.isOn).map(\.id))
        guard !on.isEmpty else { return [] }
        guard let charges = charges(on, in: context, now: now) else { return nil }
        let byID = Dictionary(charges.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return plan(charges, now: now).compactMap { reminder in
            let told = reminder.charges.compactMap { byID[$0] }
            guard let first = told.first else { return nil }
            let words = told.count == 1 ? words(first, lead: reminder.lead) : words(told, lead: reminder.lead)
            return Notice(id: reminder.id, title: words.title, body: words.body, fires: reminder.fires,
                          link: told.count == 1 ? link(first.id) : link(nil))
        }
    }

    /// The next time a charge is told: the day it sounds, and how many before the charge.
    struct Next: Equatable {
        let day: Date
        let lead: Int
    }

    /// For «Próximo aviso: …».
    static func next(of id: String, in context: ModelContext, now: Date = AppClock.now) -> Next? {
        charges([id], in: context, now: now).flatMap { next($0, now: now) }
    }

    /// The same of one still being written.
    static func next(rule: RepeatRule, from anchor: Date, day: Int?, since: Date, now: Date = AppClock.now) -> Next? {
        let dues = [anchor].filter { $0 > now } + RecurringSchedule.upcoming(2, rule: rule, anchor: anchor, day: day, now: now)
        return next(ChargeReminders.plan([.init(id: "", lead: ChargeReminders.lead(for: rule), dues: dues, since: since)], now: now))
    }

    private static func next(_ charges: [Charge], now: Date) -> Next? { next(plan(charges, now: now)) }

    private static func next(_ reminders: [ChargeReminders.Reminder]) -> Next? {
        guard let first = reminders.first, let day = first.day.noon() else { return nil }
        return Next(day: day, lead: first.lead)
    }

    private static func plan(_ charges: [Charge], now: Date) -> [ChargeReminders.Reminder] {
        ChargeReminders.plan(charges.map {
            .init(id: $0.id, lead: ChargeReminders.lead(for: $0.rule), dues: $0.dues, since: ReminderBook.since($0.id) ?? .distantPast)
        }, now: now)
    }

    private static func words(_ one: Charge, lead: Int) -> (title: String, body: String) {
        let title = switch lead {
        case 0: String(localized: "Hoy se cobra \(one.name)")
        case 1: String(localized: "Mañana se cobra \(one.name)")
        default: String(localized: "En 7 días se renueva \(one.name)")
        }
        if ChargeReminders.isYearly(one.rule) {
            // The same morning it may be charged already: nothing is promised.
            if lead == 0 {
                return (title, one.isEstimated ? String(localized: "Cerca de \(one.price) por un año.") : String(localized: "\(one.price) por un año."))
            }
            return (title, one.isEstimated ? String(localized: "Cerca de \(one.price) por un año. Estás a tiempo de cancelar.")
                : String(localized: "\(one.price) por un año. Estás a tiempo de cancelar."))
        }
        if one.isEstimated { return (title, String(localized: "Cerca de \(one.price).")) }
        let often = SubscriptionWords.rule(one.rule)
        return (title, "\(one.price), \(often.prefix(1).lowercased() + often.dropFirst()).")
    }

    private static func words(_ several: [Charge], lead: Int) -> (title: String, body: String) {
        let names = several.map(\.name).formatted(.list(type: .and).locale(Locale.current))
        let title = switch lead {
        case 0: String(localized: "Hoy se cobran \(several.count)")
        case 1: String(localized: "Mañana se cobran \(several.count)")
        default: String(localized: "En 7 días se renuevan \(several.count)")
        }
        return (title, names + ".")
    }

    /// The ones asked for that go on, of the three kinds, with the days still to come and not paid.
    private static func charges(_ ids: Set<String>, in context: ModelContext, now: Date) -> [Charge]? {
        let calendar = Calendar.current, primary = CurrencyPreference.current
        guard let horizon = calendar.date(byAdding: .month, value: 14, to: now) else { return [] }
        func price(_ amount: Decimal, _ marker: String?) -> String {
            SubscriptionWords.price(amount, currency: CurrencyResolver.isoCode(for: marker, primary: primary) ?? marker ?? primary, main: primary)
        }
        var found: [Charge] = []

        let all = SubscriptionBook.saved
        let waiting = all.filter { ids.contains($0.id.uuidString) && !$0.isCancelled(now: now) }
        if !waiting.isEmpty {
            // Next month's too: one of the 1st paid on the 31st is not told.
            let ledger = SubscriptionLedger.read(all, primary: primary, in: context, around: calendar.date(byAdding: .month, value: 1, to: now),
                                                 now: now)
            guard !ledger.isUnread else { return nil }
            for one in waiting {
                let paid = Set(ledger.only(one.id).charges.filter(\.isPaid).map { Subscription.dueKey($0.due) })
                let dues = one.dues(in: DateInterval(start: calendar.startOfDay(for: now), end: horizon)).filter { due in
                    let key = Subscription.dueKey(due.date)
                    return !paid.contains(key) && one.marks[key]?.skipped != true && one.marks[key]?.payment == nil
                }
                let terms = dues.first?.terms ?? one.current
                found.append(Charge(id: one.id.uuidString, name: one.name, price: price(terms.value, terms.currency),
                                    isEstimated: terms.estimated, rule: terms.repeatRule, dues: dues.map(\.date)))
            }
        }

        guard let originals = try? context.fetch(FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true })) else { return nil }
        for original in originals where original.amount > 0 {
            guard let id = original.fixedID, ids.contains(id) else { continue }
            let dues = RecurringSchedule.dates(rule: original.rule, anchor: original.date, day: original.repeatDay,
                                               after: original.repeatsThrough ?? original.date, through: horizon)
            found.append(Charge(id: id, name: original.shownName, price: price(original.amount, original.currencyMarker),
                                isEstimated: false, rule: original.rule, dues: dues))
        }
        // One that just started may still be in the list: it is the expense by now.
        let started = Set(originals.compactMap(\.fixedID))
        for plan in FixedPlan.saved where ids.contains(plan.id.uuidString) && !started.contains(plan.id.uuidString) && plan.value > 0 {
            let later = RecurringSchedule.dates(rule: plan.repeatRule, anchor: plan.firstDate, day: plan.day, after: plan.firstDate, through: horizon)
            found.append(Charge(id: plan.id.uuidString, name: MerchantName.readable(plan.merchant) ?? plan.merchant,
                                price: price(plan.value, plan.currency), isEstimated: false, rule: plan.repeatRule, dues: [plan.firstDate] + later))
        }
        return found
    }

    // MARK: Handing them to iOS

    private static var center: UNUserNotificationCenter { .current() }
    /// What was handed over last: the same again is not worth the trip.
    private static var last: [Notice]?

    /// After every change, and as the app comes to the front (`again`: the time, the language or the
    /// permission may be others). Done before it returns: Atajos may suspend the app right after.
    static func refresh(again: Bool = false, now: Date = AppClock.now) {
        guard let container = try? Store.container, let new = notices(in: container.mainContext, now: now),
              again || new != last else { return }
        last = new
        center.removeAllPendingNotificationRequests()
        for notice in new {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            content.userInfo = [linkKey: notice.link.absoluteString]
            // Without the permission iOS turns it down, and it is handed over again once there is.
            center.add(UNNotificationRequest(identifier: notice.id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: notice.fires, repeats: false)),
                       withCompletionHandler: nil)
        }
    }

    static func access() async -> Access {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-centavo-avisos-apagados") { return .denied }
        #endif
        return switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .unasked
        case .denied: .denied
        default: .allowed
        }
    }

    /// The permission, only ever asked for a charge that was turned on or saved with it on.
    static func ask() async {
        guard await access() == .unasked else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        refresh(again: true)
        NotificationCenter.default.post(name: accessChanged, object: nil)
    }

    /// A switch that is on always works (DESIGN_SYSTEM §5): what was chosen waits for the permission.
    static func works(isOn: Bool, access: Access?) -> Bool { isOn && access != .denied }

    static let accessChanged = Notification.Name("permisoDeAvisos")

    // MARK: Opening one

    /// A charge, or the list.
    static func link(_ id: String?) -> URL {
        var parts = URLComponents()
        parts.scheme = AddExpenseLink.url.scheme
        parts.host = id == nil ? listHost : chargeHost
        if let id { parts.path = "/" + id }
        return parts.url ?? AddExpenseLink.url
    }

    /// Where a notification leads. Gone since it was told, or several: the list.
    static func route(_ url: URL, in context: ModelContext) -> SubscriptionRoute {
        let id = url.lastPathComponent
        guard url.host() == chargeHost else { return .all }
        if let one = SubscriptionBook.saved.first(where: { $0.id.uuidString == id }) { return .detail(one.id) }
        let wanted: String? = id
        let originals = FetchDescriptor<Expense>(predicate: #Predicate { $0.repeatsMonthly == true && $0.fixedID == wanted })
        if let original = (try? context.fetch(originals))?.first { return .expense(original.persistentModelID) }
        if let plan = FixedPlan.saved.first(where: { $0.id.uuidString == id }) { return .plan(plan.id) }
        return .all
    }

    /// Set as the app starts, or a tap that woke it is lost.
    static func start() { center.delegate = opener }
    private static let opener = NoticeOpener()
}

/// Shows them with the app open too, and opens what they are about.
private final class NoticeOpener: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = response.notification.request.content.userInfo[ChargeNotices.linkKey] as? String
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier, let url = link.flatMap(URL.init(string:)) else { return }
        // Not waited for: iOS takes the app as busy until this returns.
        Task { await AddExpenseLink.open(url) }
    }
}
