import CentavoCore
import Foundation
import SwiftData

/// Lo que viaja de un gasto, campo por campo.
struct Fields: Equatable {
    static let paths: [(String, (Expense) -> AnyHashable?, (Expense, AnyHashable?) -> Void)] = [
        ("monto", { $0.amount }, { $0.amount = $1 as! Decimal }),
        ("moneda", { $0.currencyMarker }, { $0.currencyMarker = $1 as? String }),
        ("comercio", { $0.merchant }, { $0.merchant = $1 as! String }),
        ("tarjeta", { $0.card }, { $0.card = $1 as? String }),
        ("fecha", { $0.date }, { $0.date = $1 as! Date }),
        ("categoría", { $0.category }, { $0.category = $1 as? String }),
        ("wallet", { $0.rawAmount }, { $0.rawAmount = $1 as? String }),
        ("repite", { $0.repeatsMonthly }, { $0.repeatsMonthly = $1 as? Bool }),
        ("hasta", { $0.repeatsThrough }, { $0.repeatsThrough = $1 as? Date }),
        ("día", { $0.repeatDay }, { $0.repeatDay = $1 as? Int }),
        ("regla", { $0.repeatRule }, { $0.repeatRule = $1 as? String }),
        ("copia", { $0.isRepeat }, { $0.isRepeat = $1 as? Bool }),
        ("id", { $0.fixedID }, { $0.fixedID = $1 as? String }),
        ("serie", { $0.fixedOf }, { $0.fixedOf = $1 as? String }),
        ("nombre", { $0.displayName }, { $0.displayName = $1 as? String }),
        ("cuenta", { $0.countedAmount }, { $0.countedAmount = $1 as? Decimal }),
        ("razón", { $0.uncountedReason }, { $0.uncountedReason = $1 as? String })
    ]
    var values: [AnyHashable?]
    init(_ one: Expense) { values = Self.paths.map { $0.1(one) } }
    func make() -> Expense {
        let one = Expense(amount: 0, merchant: "", date: .distantPast)
        for (index, path) in Self.paths.enumerated() { path.2(one, values[index]) }
        return one
    }
}

/// Un cambio que sube a iCloud. iCloud junta por campo, gana el último, y redondea un poco las fechas (las cuenta desde 1970).
struct Change {
    let record: Int
    /// `nil`: se borró.
    var fields: [Int: AnyHashable?]?
    /// De qué iPhone y en qué orden llegó a iCloud.
    var from = "", order = 0
}

@MainActor
final class Cloud {
    var log: [Change] = []
    var gone: Set<Int> = []
    var keys: [String: (value: String, version: Int)] = [:]
    var version = 0
    var records = 0
}

@MainActor
final class Phone {
    let name: String
    let context: ModelContext
    /// Con la 454 instalada (`--con-454`): sin notas de lo que se borra o se mueve, ni nada apartado.
    let isOld: Bool
    /// Donde anda su dueño (`--zonas`).
    let calendar: Calendar
    unowned let cloud: Cloud
    var rows: [Int: Expense] = [:]
    var known: [Int: Fields] = [:]
    var outbox: [Change] = []
    var inbox: [Change] = []
    var read = 0
    private var defaults: [String: Any] = [:]
    private var keys: [String: String] = [:]
    private var dirty: Set<String> = []
    private var seen: [String: Int] = [:]
    /// Lo último que este iPhone subió de cada campo: lo suyo no le regresa, y lo que el otro subió antes no lo pisa.
    private var sent: [Int: [Int: Int]] = [:]

    init(_ name: String, container: ModelContainer, cloud: Cloud, zone: String = "America/Mexico_City", isOld: Bool = false) {
        (self.name, self.cloud, self.isOld) = (name, cloud, isOld)
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: zone)!
        self.calendar = calendar
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    /// Lo que pasa en este iPhone, con sus ajustes; lo que cambió queda por subir.
    func use<T>(_ body: () throws -> T) rethrows -> T {
        NSTimeZone.default = calendar.timeZone
        UserDefaults.standard.values = defaults
        let store = NSUbiquitousKeyValueStore.default
        (store.values, store.dirty) = (keys, dirty)
        defer {
            defaults = UserDefaults.standard.values
            (keys, dirty) = (store.values, store.dirty)
        }
        let result = try body()
        try? noteChanges()
        return result
    }

    var all: [Expense] { (try? context.fetch(FetchDescriptor<Expense>())) ?? [] }
    var sorted: [Expense] { all.sorted { ($0.date, $0.merchant, $0.fixedID ?? "", $0.amount) < ($1.date, $1.merchant, $1.fixedID ?? "", $1.amount) } }

    private func noteChanges() throws {
        let now = all, ids = Dictionary(uniqueKeysWithValues: rows.map { (ObjectIdentifier($0.value), $0.key) })
        var here = Set<Int>()
        for one in now.sorted(by: { ($0.date, $0.merchant, $0.fixedID ?? "") < ($1.date, $1.merchant, $1.fixedID ?? "") }) {
            let fields = Fields(one)
            guard let id = ids[ObjectIdentifier(one)] else {
                cloud.records += 1
                rows[cloud.records] = one
                known[cloud.records] = fields
                here.insert(cloud.records)
                outbox.append(Change(record: cloud.records, fields: Dictionary(uniqueKeysWithValues: fields.values.enumerated().map { ($0, $1) })))
                continue
            }
            here.insert(id)
            guard let before = known[id], before != fields else { continue }
            var changed: [Int: AnyHashable?] = [:]
            for index in fields.values.indices where fields.values[index] != before.values[index] { changed.updateValue(fields.values[index], forKey: index) }
            known[id] = fields
            outbox.append(Change(record: id, fields: changed))
        }
        for id in rows.keys.filter({ !here.contains($0) }).sorted() {
            rows[id] = nil
            known[id] = nil
            outbox.append(Change(record: id, fields: nil))
        }
    }

    func upload(_ count: Int) {
        for change in outbox.prefix(count) {
            guard !cloud.gone.contains(change.record) else { continue }
            if change.fields == nil { cloud.gone.insert(change.record) }
            var change = change
            (change.from, change.order) = (name, cloud.log.count)
            for field in change.fields?.keys.map({ $0 }) ?? [] { sent[change.record, default: [:]][field] = change.order }
            cloud.log.append(change)
        }
        outbox.removeFirst(min(count, outbox.count))
    }

    /// Lo que hay en iCloud viene en camino. En desorden entre gastos distintos, nunca dentro del mismo.
    func receive(_ azar: inout Azar) {
        for change in cloud.log[read...] where change.from != name {
            let last = inbox.lastIndex { $0.record == change.record } ?? -1
            inbox.insert(change, at: Int.random(in: (last + 1)...inbox.count, using: &azar))
        }
        read = cloud.log.count
    }

    /// Llega hasta `count` cambios.
    func download(_ count: Int, _ azar: inout Azar) throws {
        receive(&azar)
        for change in inbox.prefix(count) { apply(change) }
        inbox.removeFirst(min(count, inbox.count))
        try context.save()
        for (id, one) in rows { known[id] = Fields(one) }
    }

    private func apply(_ change: Change) {
        guard let fields = change.fields else {
            if let one = rows.removeValue(forKey: change.record) { context.delete(one) }
            known[change.record] = nil
            outbox.removeAll { $0.record == change.record }
            return
        }
        // Lo mío todavía por subir va después: gana.
        let mine = outbox.filter { $0.record == change.record }
        guard !mine.contains(where: { $0.fields == nil }) else { return }
        let pending = Set(mine.flatMap { $0.fields?.keys.map { $0 } ?? [] })
        if rows[change.record] == nil {
            guard fields.count == Fields.paths.count else { return }
            let one = Expense(amount: 0, merchant: "", date: .distantPast)
            context.insert(one)
            rows[change.record] = one
        }
        guard let one = rows[change.record] else { return }
        for (index, value) in fields where !pending.contains(index) && sent[change.record]?[index] ?? -1 < change.order {
            if let date = value as? Date {
                Fields.paths[index].2(one, Date(timeIntervalSince1970: date.timeIntervalSince1970))
            } else {
                Fields.paths[index].2(one, value)
            }
        }
    }

    /// Los ajustes: lo mío sube entero (gana el último) y lo que haya nuevo se adopta como en la app.
    func syncKeys() {
        use {
            let store = NSUbiquitousKeyValueStore.default
            for key in store.dirty.sorted() {
                cloud.version += 1
                cloud.keys[key] = (store.values[key] ?? "", cloud.version)
                seen[key] = cloud.version
            }
            store.dirty = []
            var news: [String] = []
            for (key, one) in cloud.keys where one.version > seen[key] ?? 0 && !(isOld && key == Story.answersKey) {
                store.values[key] = one.value
                seen[key] = one.version
                news.append(key)
            }
            BudgetSync.rejoin(news)
        }
    }

    var isQuiet: Bool {
        outbox.isEmpty && inbox.isEmpty && read == cloud.log.count && dirty.isEmpty
            && !cloud.keys.contains { $0.value.version > seen[$0.key] ?? 0 && !(isOld && $0.key == Story.answersKey) }
    }

    /// Lo que no lo deja quieto, para seguir una historia (`--semilla`).
    func tellWhatIsLeft() {
        for one in outbox { print("  por subir \(one.record): \((one.fields ?? [:]).map { "\(Fields.paths[$0.key].0)=\($0.value.map { "\($0)" } ?? "·")" }.sorted())") }
        for key in dirty.sorted() { print("  ajuste \(key): \(keys[key] ?? "")") }
        print("  por bajar \(inbox.count), ajustes por leer \(cloud.keys.filter { $0.value.version > seen[$0.key] ?? 0 }.map { "\($0.key): \($0.value.value)" })")
    }

    /// Ya bajó todo y ya subió lo suyo.
    var isCaughtUp: Bool { outbox.isEmpty && inbox.isEmpty && read == cloud.log.count }

    func setting(_ key: String) -> String { defaults[key] as? String ?? "" }
}
