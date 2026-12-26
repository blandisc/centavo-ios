import CentavoCore
import Foundation
import SwiftData

struct Step { let kind: Kind, phone: Int, a: UInt64, b: UInt64 }

enum Kind: String, CaseIterable {
    case wait = "pasan días", open = "abre la app", up = "sube a iCloud", down = "recibe de iCloud", keys = "sincroniza ajustes"
    case plan = "anota un cobro que se repite", plain = "anota un gasto", move = "cambia de día un cobro", delete = "borra"
    case undo = "deshace el borrado", correct = "corrige el monto", backup = "hace un respaldo", restore = "restaura el respaldo"
    case stop = "deja de repetir"
    // Solo con `--cambia`.
    case switchHow = "cambia cómo se anota", pay = "paga con Wallet", rule = "cambia cada cuándo"
    // Solo con `--cortas`: cada elección por su nombre, y borrar el gasto que lleva la serie.
    case toSolo = "elige «Solo»", toPayment = "elige «Cuando llegue mi pago»", deleteIts = "borra el que lleva la serie", rows = "sincroniza gastos"
    // Con `--detiene` y con `--cortas`.
    case halt = "toca «Dejar de repetir»", fix = "corrige el monto en la hoja"
    // Con `--iguales`: dos cobros iguales en todo, de un mes pasado.
    case twins = "anota dos cobros iguales"

    var weight: Int {
        if Story.switches {
            return switch self {
            case .open, .switchHow: 9
            case .wait, .up, .down: 7
            case .keys, .pay: 5
            case .plan: 3
            case .plain, .rule: 2
            case .halt, .fix: Story.stops ? 3 : 0
            case .deleteIts: Story.twins ? 2 : 0
            default: 0
            }
        }
        return switch self {
        case .open: 9
        case .wait, .up, .down: 7
        case .keys: 5
        case .move, .delete: 4
        case .correct, .plan: 3
        case .plain, .undo, .backup: 2
        case .restore, .stop: 1
        default: 0
        }
    }
}

/// `isAccepted`: los dos cambiaron el mismo cobro sin saber del otro. Queda repetido a propósito: antes repetido que
/// perdido. Se cuenta aparte.
struct Failure: Hashable { let what: String, detail: String; var isAccepted = false }

/// Una historia de dos iPhone y lo que tenía que quedar al final.
@MainActor
final class Story {
    static let calendar = Calendar.current
    static let hasZones = CommandLine.arguments.contains("--zonas"), hasOld = CommandLine.arguments.contains("--con-454")
    /// Se cambia entre «Solo» y «Cuando llegue mi pago». Nadie borra ni mueve: todo lo que se vio tiene que quedar.
    nonisolated static let switches = CommandLine.arguments.contains("--cambia") || isShort || twins
    /// Empieza con dos cobros iguales en todo: mismo comercio, monto, día y periodo, en un iPhone o uno en cada uno.
    nonisolated static let twins = CommandLine.arguments.contains("--iguales")
    private static let twin = "serie igual"
    /// Lo último que se dijo de cada uno, por su identificador. `nil`: se borró, y puede seguir o no.
    private var twinLives: [String: Bool?] = [:]
    /// De qué series se vio cada cobro igual, y cuántos se borraron a mano.
    private var twinSeries: [String: Set<String>] = [:], twinDeleted: [String: Int] = [:]
    /// Todas las combinaciones cortas, una por número (`--cortas <pasos>`), y no al azar.
    nonisolated static let isShort = CommandLine.arguments.contains("--cortas")
    /// También se deja de repetir y se corrige desde la hoja. Aparte, para que las historias fijas de `--cambia` sigan siendo las mismas.
    nonisolated static let stops = CommandLine.arguments.contains("--detiene") || isShort || twins
    /// Lo último que se dijo de cada serie, en cualquiera de los dos: que ya no se repite, o cómo se anota.
    private var isHalted: [String: Bool] = [:]
    /// Los que se borraron a mano, y las series que se fueron con ellos.
    private var deletedRows = Set<String>(), endedSeries = Set<String>()
    private var seenRows = Set<String>()
    #if SIN_AVISOS
    static let answersKey = "cobrosQuitados"
    #else
    static let answersKey = AnsweredCharges.key
    #endif
    private var azar: Azar
    private let cloud = Cloud()
    private let phones: [Phone]
    private var now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 10))!
    private let tells: Bool
    /// Un solo iPhone (`--uno`): lo que vive casi toda la gente. Aquí nada se acepta «aparte».
    private var isAlone: Bool { phones.count == 1 }

    private struct Series {
        let rule: RepeatRule, first: Date, day: Int?
        /// Se borró su primer cobro, se dejó de repetir o el respaldo no la traía: ya no se exige lo que sigue.
        var isOver = false
    }
    private var series: [String: Series] = [:]
    /// De cada renglón que escribió la app, qué cobro es.
    private var charge: [String: String] = [:]
    /// Los que alguien borró alguna vez: pueden no estar. Los que volvieron después (deshacer, respaldo) pueden estar.
    private var deleted = Set<String>(), mayReturn = Set<String>()
    private var plain: [String: Bool] = [:]
    private var changedBy: [String: Set<Int>] = [:], deletedBy: [String: Set<Int>] = [:]
    private var movedBy: [String: [(Int, Date)]] = [:], corrections: [String: [Decimal]] = [:]
    /// En un solo iPhone nunca se ven dos del mismo cobro.
    private var sawTwo: String?
    private var restores = 0, restoredEarly = false
    private var restored: Bool { restores > 0 }
    /// Cuántas veces la app quitó un renglón por su cuenta: hubo choque.
    private(set) var clashes = 0
    /// Borrado en los dos y deshecho en los dos: vuelven los dos, y se acepta (antes repetido que perdido).
    private var undoneBy: [String: Set<Int>] = [:]
    private var names = 0
    private var undoable: [Int: (Fields, String?, wasOriginal: Bool)] = [:]
    private var backup: (rows: [Fields], settings: [String: String], charges: Set<String>)?

    init(seed: UInt64, containers: [ModelContainer], tells: Bool) throws {
        azar = Azar(seed: seed ^ 0xABCD)
        Azar.app = Azar(seed: seed)
        self.tells = tells
        // El segundo anda de viaje (`--zonas`) o sigue en la 454 (`--con-454`).
        let zones = Self.hasZones ? ["America/Tijuana", "America/New_York", "Europe/Madrid", "Asia/Tokyo"] : ["America/Mexico_City"]
        phones = ["A", "B"].prefix(containers.count).enumerated().map { [cloud] in
            Phone($1, container: containers[$0], cloud: cloud, zone: $0 == 0 ? "America/Mexico_City" : zones[Int(seed / 7 % UInt64(zones.count))], isOld: $0 == 1 && Self.hasOld)
        }
        for phone in phones {
            phone.all.forEach(phone.context.delete)
            try phone.context.save()
        }
    }

    /// Con un solo iPhone no hay nada que mandar ni recibir: esos pasos son de abrir la app, dejar pasar días y cambiar cobros.
    static func steps(seed: UInt64, isAlone: Bool) -> [Step] {
        guard isAlone else { return steps(seed: seed) }
        let instead: [Kind: Kind] = [.up: .open, .down: .wait, .keys: switches ? .switchHow : .move]
        return steps(seed: seed).map { Step(kind: instead[$0.kind] ?? $0.kind, phone: 0, a: $0.a, b: $0.b) }
    }

    private static func canSwitch(_ how: HowNoted?, to kind: Kind) -> Bool {
        switch kind {
        case .toSolo: how == .payment
        case .toPayment: how == .alone
        default: how != nil
        }
    }

    /// Lo que se puede hacer en cada paso de una historia corta, después de crear el cobro.
    static func choices(isAlone: Bool, length: Int) -> [(Kind, Int)] {
        // Con cuatro pasos en dos iPhone, sin corregir: ya son 131 mil.
        let acts: [Kind] = [.toSolo, .toPayment, .rule, .pay, .deleteIts, .halt] + (isAlone || length < 4 ? [.fix] : [])
        return isAlone ? (acts + [.wait]).map { ($0, 0) } : [0, 1].flatMap { phone in (acts + [.rows, .keys]).map { ($0, phone) } }
    }

    /// La número `index` de las de `length` pasos. La mitad empieza con el cobro ya en los dos iPhone.
    static func short(_ index: UInt64, length: Int, isAlone: Bool) -> [Step] {
        let all = choices(isAlone: isAlone, length: length), base = UInt64(all.count)
        func one(_ kind: Kind, _ phone: Int, _ a: UInt64 = 1, _ b: UInt64) -> Step { Step(kind: kind, phone: phone, a: a, b: b) }
        // Cada semana, desde hoy: ya anotó el primero.
        var steps = [twins ? one(.twins, 0, index &* 0x9E37_79B9 >> 7, index &* 0xBF58_476D >> 5) : one(.plan, 0, 1, 12 * 97 + 12 * index)], rest = isAlone ? index : index / 2
        if !isAlone, index % 2 == 1 { steps += [one(.rows, 0, 1, index), one(.keys, 0, 1, index), one(.keys, 1, 1, index), one(.rows, 1, 1, index)] }
        for place in 0..<length {
            let (kind, phone) = all[Int(rest % base)]
            steps.append(one(kind, phone, kind == .wait ? 6 : UInt64.max, index &* 31 &+ UInt64(place)))
            rest /= base
        }
        return steps
    }

    static func shortCount(length: Int, isAlone: Bool) -> UInt64 {
        (0..<length).reduce(isAlone ? 1 : 2) { all, _ in all * UInt64(choices(isAlone: isAlone, length: length).count) }
    }

    static func steps(seed: UInt64) -> [Step] {
        var azar = Azar(seed: seed)
        // Una de cada tres, con muchos respaldos; otra, con mucho cambio a mano: ahí chocan.
        let more: [Kind] = switches ? [] : seed % 3 == 1 ? [.backup, .restore, .restore, .open, .down] : seed % 3 == 2 ? [.move, .correct, .delete, .open, .down] : []
        let bag = Kind.allCases.flatMap { kind in Array(repeating: kind, count: kind.weight + 4 * more.filter { $0 == kind }.count) }
        func one(_ kind: Kind, _ phone: Int, _ b: UInt64? = nil) -> Step { Step(kind: kind, phone: phone, a: azar.next(), b: b ?? azar.next()) }
        var start = [one(twins ? .twins : .plan, 0), one(.plain, 1, 0)]
        // La mitad empieza como pasa de verdad: los dos sabían del cobro y cada quien lo anotó sin ver al otro.
        if seed % 2 == 0 {
            start += [one(.keys, 0), one(.keys, 1), one(.wait, 0), one(.open, 0), one(.open, 1)]
            if !switches, seed % 3 == 1 { start.append(one(.backup, Int(seed / 6 % 2))) }
        }
        return start + (0..<Int.random(in: 8...34, using: &azar)).map { _ in
            Step(kind: bag.randomElement(using: &azar)!, phone: Int.random(in: 0...1, using: &azar), a: azar.next(), b: azar.next())
        }
    }

    func run(_ steps: [Step]) throws -> Failure? {
        for (index, step) in steps.enumerated() {
            // Cada paso con su propio azar: quitar uno no cambia los demás.
            Azar.app = Azar(seed: step.a ^ step.b ^ 0x77)
            azar = Azar(seed: step.b ^ 0x55)
            // Un minuto entre una cosa y otra: lo último que se dijo es lo que cuenta.
            if Self.stops { now += 60 }
            if Self.switches { AppClock.story = now }
            let said = try perform(step)
            phones.forEach(see)
            if tells, let said { print(String(format: "%3d. ", index + 1) + "[\(Self.show(now))] iPhone \(phones[step.phone].name) \(step.kind.rawValue)\(said)") }
            if tells, CommandLine.arguments.contains("--cada") { for phone in phones { tell(phone) } }
        }
        // Sin red un mes más, cada quien por su lado; luego se encuentran.
        Azar.app = Azar(seed: 0x99)
        azar = Azar(seed: 0x98)
        for later in [0, 33, 2, 2] {
            now = Self.calendar.date(byAdding: .day, value: later, to: now)!
            if Self.switches { AppClock.story = now }
            if later > 9 { for phone in phones { try open(phone) } }
            if let failure = try settle() { return failure }
        }
        if tells { for phone in phones { tell(phone) } }
        return check()
    }

    // MARK: Lo que hace cada quien

    /// Los primeros de cada serie que cada iPhone escribió por su lado.
    private var started: [String: [Date]] = [:]

    /// Los dos empezaron la serie y sacaron la misma fracción de segundo (1 de cada 800): no se distinguen.
    private func drewTheSame(_ named: String) -> Bool {
        guard named.hasSuffix("|original"), let all = started[String(named.dropLast("|original".count))], all.count > 1 else { return false }
        return all.allSatisfy { abs($0.timeIntervalSince(all[0])) < 0.000_000_3 }
    }

    private func open(_ phone: Phone) throws {
        let gone = phone.outbox.filter { $0.fields == nil }.count
        defer { clashes += max(0, phone.outbox.filter { $0.fields == nil }.count - gone) }
        let before = Set(phone.all.map(ObjectIdentifier.init))
        try phone.use {
            #if CON_454
            if phone.isOld { _ = try Reglas454.logDue(in: phone.context, now: now, calendar: phone.calendar); return }
            #endif
            _ = try RecurringExpenses.logDue(in: phone.context, now: now, calendar: phone.calendar)
        }
        for one in phone.all where one.repeatsMonthly == true && !before.contains(ObjectIdentifier(one)) {
            if let id = one.fixedID { started[id, default: []].append(one.date) }
        }
        learn(phone)
    }

    /// De cada gasto, cuál es: el pago por su nombre, lo que anotó la app por su día.
    private func label(_ one: Expense) -> String { one.rawAmount ?? "\(one.merchant) del \(Self.show(one.date))" }
    private func see(_ phone: Phone) {
        guard Self.switches else { return }
        seenRows.formUnion(phone.all.map(label))
        for one in phone.all where one.merchant == Self.twin && one.isRepeat == true && one.fixedOf != one.fixedID {
            if let of = one.fixedOf { twinSeries[label(one), default: []].insert(of) }
        }
    }

    /// De dos iguales, cada uno sigue o para por lo suyo, y de los dos queda cada cobro.
    private func checkTwins() -> Failure? {
        let rows = phones[0].all.filter { $0.merchant == Self.twin }
        let originals = rows.filter { $0.repeatsMonthly == true }.compactMap(\.fixedID)
        let plans = FixedPlan.decode(phones[0].setting(FixedPlan.key)).filter { $0.merchant == Self.twin }.map(\.id.uuidString)
        let waiting = Subscription.decode(phones[0].setting(Subscription.key)).filter { $0.name == Self.twin && !$0.isCancelled(now: now) }.map(\.id.uuidString)
        let ways = originals + plans + waiting
        if let other = ways.first(where: { twinLives[$0] == nil }) { return Failure(what: "IGUALES: aparece otro cobro", detail: other) }
        if twinLives["faltó"] != nil { return Failure(what: "IGUALES: los dos quedaron en uno", detail: "\(twinLives.count - 1)") }
        for (id, lives) in twinLives.sorted(by: { $0.key < $1.key }) {
            let count = ways.filter { $0 == id }.count
            if count > 1 { return Failure(what: "IGUALES: uno de dos maneras", detail: id) }
            if lives == true, count == 0 { return Failure(what: "IGUALES: uno dejó de repetirse", detail: id) }
            if lives == false, count == 1 { return Failure(what: "IGUALES: sigue el que se detuvo", detail: id) }
        }
        let count = Dictionary(grouping: rows, by: label).mapValues(\.count)
        let paid = Set(rows.filter(\.cameFromWallet).map { Self.show($0.date) })
        for (one, of) in twinSeries.merging([Self.twin + " del " + Self.show(Self.twinDay(now: Self.start)): ["1", "2"]], uniquingKeysWith: { $0.count > $1.count ? $0 : $1 }) {
            let has = count[one] ?? 0, need = of.count - (twinDeleted[one] ?? 0)
            if has < need, !paid.contains(where: { one.hasSuffix(" " + $0) }) { return Failure(what: "IGUALES: SE PERDIÓ uno de los dos", detail: "\(one): \(has) de \(need)") }
            if has > max(2, of.count) { return Failure(what: "IGUALES: repetido", detail: "\(one): \(has)") }
        }
        let copies = Dictionary(grouping: rows.filter { $0.isRepeat == true && $0.fixedOf != $0.fixedID }) { "\($0.fixedOf ?? "") \(label($0))" }
        return copies.filter { $0.value.count > 1 }.keys.sorted().first.map { Failure(what: "IGUALES: repetido", detail: $0) }
    }

    private static let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 10))!
    private static func twinDay(now: Date) -> Date { calendar.date(from: DateComponents(year: 2026, month: 2, day: 10, hour: 12))! }

    /// Lo que hace la hoja del gasto al prender «Se repite» en uno que no se repetía.
    private func turnOn(_ one: Expense, _ how: HowNoted, _ rule: RepeatRule, on phone: Phone) throws {
        let context = phone.context
        try phone.use {
            let settle = RepeatSwitch.apply(.init(how: how, rule: rule), to: one, from: .off, dateUnchanged: true, in: context, primary: "MXN", now: now)
            try PairedSave.save(context, after: one) { settle() }
            // De dos pagos idénticos, cualquiera es el de cualquiera de los dos cobros: se siguen por el cobro.
            let ids = SubscriptionBook.saved.filter { $0.name == Self.twin }.map(\.id.uuidString)
                + phone.all.filter { $0.merchant == Self.twin && $0.repeatsMonthly == true }.compactMap(\.fixedID)
            for id in ids where twinLives[id] == nil { twinLives[id] = true }
        }
    }

    private static func series(_ one: Expense, _ state: RepeatSwitch.State) -> String? {
        switch state {
        case .alone: one.fixedID
        case .waiting(let id, _), .ended(let id, _): id.uuidString
        case .off: nil
        }
    }

    private func checkSwitches() -> Failure? {
        let count = Dictionary(grouping: phones[0].all, by: label).mapValues(\.count)
        // Una copia del mismo día que el pago de verdad es ese pago: que se quite está bien.
        let paid = Set(phones[0].all.filter(\.cameFromWallet).map { "\($0.merchant) del \(Self.show($0.date))" })
        for one in seenRows.sorted() where count[one] == nil && !paid.contains(one) && !deletedRows.contains(one) {
            return Failure(what: one.hasPrefix("pago") ? "SE PERDIÓ un pago real" : "SE PERDIÓ un cobro", detail: one)
        }
        if Self.twins, !twinLives.isEmpty, let failure = checkTwins() { return failure }
        if let twice = count.filter({ $0.value > 1 && !$0.key.hasPrefix(Self.twin + " ") }).keys.sorted().first {
            // La misma fracción de segundo en los dos: no se distinguen (1 de cada 800).
            let ones = phones[0].all.filter { label($0) == twice && $0.repeatsMonthly == true || isStopped($0) && label($0) == twice }.map(\.date).sorted()
            let isSame = zip(ones, ones.dropFirst()).contains { FixedTwins.isSame($0, $1) }
            return Failure(what: isSame ? "aparte: repetido, la misma fracción de segundo" : "REPETIDO un cobro", detail: twice, isAccepted: isSame)
        }
        // Nadie dejó de repetir nada: cada serie sigue, y de una sola manera.
        let alone = phones[0].all.filter { $0.repeatsMonthly == true }.map(\.merchant) + FixedPlan.decode(phones[0].setting(FixedPlan.key)).map(\.merchant)
        let waiting = Subscription.decode(phones[0].setting(Subscription.key)).filter { !$0.isCancelled(now: now) }.map(\.name)
        for name in Set(seenRows.compactMap { $0.components(separatedBy: " del ").first }).sorted() where name.hasPrefix("serie") && name != Self.twin {
            let ways = (alone + waiting).filter { $0 == name }.count
            if isHalted[name] == true {
                if ways > 0 { return Failure(what: "SIGUE lo que se detuvo", detail: name) }
                continue
            }
            if ways == 0, !endedSeries.contains(name) { return Failure(what: "DEJÓ DE REPETIRSE", detail: name) }
            if ways > 1 { return Failure(what: "SE REPITE DE DOS MANERAS", detail: name) }
        }
        return nil
    }

    private func isStopped(_ one: Expense) -> Bool { one.isRepeat == true && one.fixedID != nil && one.fixedID == one.fixedOf }

    /// Qué cobro es cada renglón: el del día en que la app lo escribió.
    private func learn(_ phone: Phone) {
        see(phone)
        for one in phone.all {
            guard let id = one.fixedID, charge[id] == nil, one.isRepeat == true, let of = one.fixedOf, of != id else { continue }
            #if CON_NOMBRE
            // Escrito otra vez, trae el día en que tocaba.
            if let its = ChargeName(id) { charge[id] = due(of, its.due); continue }
            #endif
            charge[id] = due(of, one.date)
        }
    }

    /// El cobro de ese día según la serie, aunque desde otra zona horaria se calcule a otra hora.
    private func due(_ of: String, _ date: Date) -> String {
        guard Self.hasZones, let its = series[of] else { return Self.key(of, date) }
        let day: TimeInterval = 86_400
        let all = [its.first] + RecurringSchedule.dates(rule: its.rule, anchor: its.first, day: its.day, after: its.first, through: date.addingTimeInterval(3 * day), calendar: Self.calendar)
        guard let near = all.min(by: { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }), abs(near.timeIntervalSince(date)) < 1.2 * day else { return Self.key(of, date) }
        return Self.key(of, near)
    }

    private static func key(_ of: String, _ date: Date) -> String { "\(of)|\(Int(date.timeIntervalSinceReferenceDate.rounded(.down)))" }

    private func name(_ one: Expense) -> String? {
        if one.repeatsMonthly == true || (one.fixedOf != nil && one.fixedOf == one.fixedID) { return one.fixedID.map { $0 + "|original" } }
        if let id = one.fixedID, let known = charge[id] { return known }
        return one.isRepeat == true ? nil : one.merchant
    }

    /// Veía dos del mismo cobro y cambió uno: son dos cambios distintos, y quedan los dos.
    private func touchedOne(of named: String, on phone: Phone) {
        if phone.all.filter({ name($0) == named }).count > 1 { changedBy[named] = [0, 1]; if isAlone { sawTwo = named } }
    }

    private func perform(_ step: Step) throws -> String? {
        let phone = phones[step.phone], context = phone.context
        func pick(_ list: [Expense]) -> Expense? { list.isEmpty ? nil : list[Int(step.a % UInt64(list.count))] }
        switch step.kind {
        case .wait:
            let days = 1 + Int(step.a % 18)
            now = Self.calendar.date(byAdding: .day, value: days, to: now)!
            return ": \(days)"
        case .open:
            try open(phone)
            return ""
        case .up:
            let count = step.a % 3 == 0 ? Int(step.b % 4) : .max
            phone.upload(count)
            return count == .max ? "" : " a medias (\(count))"
        case .down:
            let count = step.a % 3 == 0 ? Int(step.b % 4) : .max
            try phone.download(count, &azar)
            return count == .max ? "" : " a medias (\(count))"
        case .keys:
            phone.syncKeys()
            return ""
        case .plain:
            names += 1
            let text = "gasto \(names)"
            plain[text] = true
            try phone.use {
                context.insert(Expense(amount: Decimal(10 + step.a % 90), currencyMarker: "MXN", merchant: text, date: now))
                try context.save()
            }
            return " «\(text)»"
        case .plan:
            names += 1
            let rule: RepeatRule = step.a % 3 == 0 ? .monthly : .weeks(1), days = Int(step.b % 12)
            let day = Self.calendar.date(byAdding: .day, value: days, to: Self.calendar.startOfDay(for: now))!
            // Cerca de medianoche, en otra zona es otro día.
            let hour = Self.hasZones ? [9, 0, 23][Int(step.b / 12 % 3)] : 9
            let first = Self.calendar.date(bySettingHour: hour, minute: hour == 9 ? 0 : 30, second: 0, of: day)!
            // Una de cada cuatro, igual a otra: mismo comercio y mismo monto.
            let alike = step.b % 4 == 0 && !Self.switches
            var plan = FixedPlan(merchant: alike ? "serie" : "serie \(names)", amount: "\(alike ? 100 : 100 * names)", currency: "MXN", rule: rule.stored, firstDate: first)
            plan.day = rule == .monthly ? Self.calendar.component(.day, from: first) : nil
            series[plan.id.uuidString] = Series(rule: rule, first: first, day: plan.day)
            phone.use { FixedPlan.save(FixedPlan.saved + [plan]) }
            if first <= now { try open(phone) }
            return " «\(plan.merchant)», \(rule == .monthly ? "cada mes" : "cada semana") desde \(Self.show(first))"
        case .twins:
            guard twinLives.isEmpty else { return nil }
            // Los dos en el primero, o uno en cada iPhone; encendidos al anotarlos, después, o ya sincronizados.
            let isEach = !isAlone && step.b % 2 == 0, homes = [phones[0], isEach ? phones[1] : phones[0]]
            let when = step.a % 3, rule: RepeatRule = step.a / 3 % 2 == 0 ? .monthly : .weeks(1)
            let hows: [HowNoted] = [step.b / 2 % 2 == 0 ? .alone : .payment, step.b / 4 % 2 == 0 ? .alone : .payment]
            var made: [Expense] = []
            for (place, home) in homes.enumerated() {
                let one = Expense(amount: 3_000, currencyMarker: "MXN", merchant: Self.twin, date: home.use { ChargeWays.moment(Self.twinDay(now: now)) })
                home.context.insert(one)
                made.append(one)
                if when == 0 { try turnOn(one, hows[place], rule, on: home) } else { try home.use { try home.context.save() } }
            }
            if when == 2, !isAlone {
                for phone in phones { phone.upload(.max) }
                for phone in phones { try phone.download(.max, &azar) }
            }
            if when > 0 { for (place, home) in homes.enumerated() { try turnOn(made[place], hows[place], rule, on: home) } }
            // Anotados en cada iPhone en la misma milésima y prendidos antes de sincronizar: 1 de cada 1,000.
            if when == 1, isEach, twinLives.count == 1 { return " (misma milésima)" }
            for home in phones { try open(home) }
if twinLives.count != 2 { twinLives["faltó"] = true }
            return ": \(isEach ? "uno en cada iPhone" : "los dos en A"), \(["al anotarlos", "después", "ya sincronizados"][Int(when)]), \(hows.map { $0 == .alone ? "solo" : "pago" })"
        case .move:
            guard let one = pick(phone.sorted.filter { $0.isRepeat == true && $0.fixedOf != $0.fixedID }), let named = name(one) else { return nil }
            // Con uno solo, también al día exacto del cobro de antes o del que sigue.
            let choices = [-4, -3, -2, -1, 1, 2, 3, 4] + (isAlone ? [-7, 7, 7] : [])
            let days = choices[Int(step.b % UInt64(choices.count))], from = one.date
            let to = Self.calendar.date(byAdding: .day, value: days, to: from)!
            guard to <= now else { return nil }
            touchedOne(of: named, on: phone)
            try phone.use {
                if phone.isOld { one.date = to; try context.save(); return }
                #if SIN_AVISOS
                one.date = to
                try PairedSave.save(context, after: one) {}
                #else
                #if SIN_APARTADO
                let written = RecurringExpenses.chargeID(one)
                one.date = RecurringExpenses.freeDate(to, for: one, in: context)
                let moved = RecurringExpenses.chargeID(one)
                try PairedSave.save(context, after: one) {
                    guard moved != written else { return }
                    RecurringExpenses.answer(written, row: one.fixedID, gone: true, moved: true)
                    RecurringExpenses.answer(moved, row: one.fixedID, gone: false)
                }
                #else
                one.date = RecurringExpenses.freeDate(to, for: one, in: context)
                try PairedSave.save(context, after: one) { RecurringExpenses.answer(moved: one, from: from) }
                RecurringExpenses.keep(changed: one, from: from)
                #endif
                #endif
            }
            changedBy[named, default: []].insert(step.phone)
            mayReturn.insert(named)
            movedBy[named, default: []].append((step.phone, one.date))
            return " \(one.merchant): del \(Self.show(from)) al \(Self.show(one.date))"
        case .delete:
            guard let picked = pick(phone.sorted) else { return nil }
            let said = " \(picked.merchant) del \(Self.show(picked.date))"
            guard let named = name(picked) else { return nil }
            #if SIN_AVISOS
            let one = picked
            #else
            let taken = phone.isOld ? nil : phone.use { RecurringExpenses.Deletion(picked, in: context) }, one = taken?.expense ?? picked
            #endif
            let wasOriginal = one.repeatsMonthly == true
            undoable[step.phone] = (Fields(one), named, wasOriginal)
            // Se ven dos del mismo cobro y se quita uno: el otro se tiene que quedar.
            let alike = phone.all.filter { name($0) == named }.count
            changedBy[named, default: []].insert(step.phone)
            // El que se movió es el que se quitó: el otro se queda en su día.
            movedBy[named]?.removeAll { $0.0 == step.phone }
            corrections[named] = nil
            if alike == 1 { deleted.insert(named) }
            deletedBy[named, default: []].insert(step.phone)
            if alike == 1, wasOriginal, let id = one.fixedID { series[id]?.isOver = true }
            try phone.use {
                let gone = PairedSave.Row(one)
                context.delete(one)
                #if SIN_AVISOS
                try PairedSave.save(context, gone: gone) {}
                #else
                try PairedSave.save(context, gone: gone) { taken?.settle() }
                #endif
            }
            return said
        case .undo:
            guard let (fields, named, _) = undoable.removeValue(forKey: step.phone) else { return nil }
            let one = fields.make()
            if let named { mayReturn.insert(named); changedBy[named, default: []].insert(step.phone); undoneBy[named, default: []].insert(step.phone) }
            try phone.use {
                context.insert(one)
                if phone.isOld { try context.save(); return }
                #if SIN_AVISOS
                try PairedSave.save(context, after: one) {}
                #elseif !SIN_APARTADO
                try PairedSave.save(context, after: one) { RecurringExpenses.answer(putBack: one) }
                #else
                try PairedSave.save(context, after: one) {
                    RecurringExpenses.answer(RecurringExpenses.chargeID(one), row: one.fixedID, gone: false)
                    RecurringExpenses.answer(original: one, gone: false)
                }
                #endif
            }
            return " de \(one.merchant) del \(Self.show(one.date))"
        case .correct:
            guard let one = pick(phone.sorted.filter { $0.isRepeat == true || $0.repeatsMonthly == true }), let named = name(one) else { return nil }
            let amount = Decimal(1_000 + Int(step.b % 9_000))
            touchedOne(of: named, on: phone)
            try phone.use {
                if phone.isOld { one.amount = amount; try context.save(); return }
                #if SIN_AVISOS
                one.amount = amount
                try PairedSave.save(context, after: one) {}
                #else
                let said = RecurringExpenses.words(one)
                one.amount = amount
                try PairedSave.save(context, after: one) {
                    RecurringExpenses.answer(original: one, gone: false, was: said)
                    RecurringExpenses.answer(corrected: one, was: said)
                }
                #if !SIN_APARTADO
                RecurringExpenses.keep(changed: one, from: one.date)
                #endif
                #endif
            }
            changedBy[named, default: []].insert(step.phone)
            corrections[named, default: []].append(amount)
            // Después de borrar el suyo llegó el del otro, y lo cambió: ése se queda.
            mayReturn.insert(named)
            return " de \(one.merchant) del \(Self.show(one.date)): \(amount)"
        case .stop:
            guard let one = pick(phone.sorted.filter { $0.repeatsMonthly == true }), let id = one.fixedID else { return nil }
            series[id]?.isOver = true
            try phone.use {
                RecurringExpenses.stopRepeating(one)
                if phone.isOld { try context.save(); return }
                #if SIN_APARTADO
                try PairedSave.save(context, after: one) {}
                #elseif CON_FORMA
                try PairedSave.save(context, after: one) { SubscriptionBook.choose(.none, for: id, like: one); RecurringExpenses.answer(stopped: one) }
                #else
                try PairedSave.save(context, after: one) { RecurringExpenses.answer(stopped: one) }
                #endif
            }
            return " \(one.merchant)"
        case .pay:
            // El pago de algo que se repite, como llega de Wallet: con su día, su monto y su tarjeta.
            guard let one = pick(phone.sorted.filter { $0.merchant.hasPrefix("serie") }) else { return nil }
            names += 1
            let card = "pago \(names)"
            try phone.use {
                context.insert(Expense(amount: one.amount, currencyMarker: "MXN", merchant: one.merchant, card: "Banco azul", date: now, rawAmount: card))
                try context.save()
            }
            return " «\(card)» de \(one.merchant)"
        case .rows:
            phone.upload(.max)
            try phone.download(.max, &azar)
            try open(phone)
            return ""
        case .deleteIts:
            let its = phone.sorted.filter { $0.merchant == Self.twin && $0.rawAmount == nil }
            guard let one = Self.twins && !its.isEmpty && step.a != .max ? pick(its) : phone.sorted.last(where: { $0.repeatsMonthly == true }) ?? phone.sorted.last(where: { $0.merchant.hasPrefix("serie") }) else { return nil }
            let said = " \(label(one))", name = one.merchant
            try phone.use {
                // Lo que hace la lista al borrar (`ExpenseListView.delete`).
                let waiting = RepeatSwitch.onlyPaid(by: one, in: context, primary: "MXN", now: now)
                if waiting != nil || one.repeatsMonthly == true { endedSeries.insert(name) }
                if name == Self.twin {
                    twinDeleted[label(one), default: 0] += 1
                    if let id = waiting?.id.uuidString ?? (one.repeatsMonthly == true ? one.fixedID : nil) { twinLives[id] = .some(nil) }
                }
                deletedRows.insert(label(one))
                let taken = RecurringExpenses.Deletion(one, in: context), its = taken.expense
                deletedRows.insert(label(its))
                let gone = PairedSave.Row(its)
                context.delete(its)
                try PairedSave.save(context, gone: gone) {
                    taken.settle()
                    if let waiting { SubscriptionBook.remove(waiting.id) }
                }
            }
            return said
        case .switchHow, .rule, .toSolo, .toPayment, .halt, .fix:
            // Lo que hace la hoja del gasto al guardar (`ExpenseEditorView.save`).
            let said: String? = try phone.use {
                let all = phone.sorted.map { ($0, RepeatSwitch.state(of: $0, in: context, primary: "MXN", now: now)) }
                    .filter { one in Self.canSwitch(one.1.how, to: step.kind) }
                guard !all.isEmpty else { return nil }
                let (one, state) = all[step.a == .max ? all.count - 1 : Int(step.a % UInt64(all.count))]
                var rule = one.rule
                if case .waiting(let id, _) = state, let its = SubscriptionBook.saved.first(where: { $0.id == id }) { rule = its.current.repeatRule }
                let choice: RepeatSwitch.Choice = switch step.kind {
                case .rule: .init(how: state.how, rule: rule == .monthly ? .weeks(1) : .monthly)
                case .halt: .init(how: nil, rule: rule)
                case .fix: .init(how: state.how, rule: rule)
                default: .init(how: state.how == .alone ? .payment : .alone, rule: rule)
                }
                let words = RecurringExpenses.words(one), from = one.date, old = Self.series(one, state)
                if step.kind == .fix { one.amount = Decimal(1_000 + Int(step.b % 9_000)) }
                if step.kind != .fix, step.kind != .rule { isHalted[one.merchant] = step.kind == .halt }
                let settle = RepeatSwitch.apply(choice, to: one, from: state, dateUnchanged: true, in: context, primary: "MXN", now: now)
                try PairedSave.save(context, after: one) {
                    settle()
                    RecurringExpenses.answer(original: one, gone: false, was: words)
                    RecurringExpenses.answer(corrected: one, was: words)
                    RecurringExpenses.answer(stopped: one)
                    RecurringExpenses.answer(moved: one, from: from)
                }
                if words != RecurringExpenses.words(one) { RecurringExpenses.keep(changed: one, from: from) }
                if one.merchant == Self.twin, step.kind != .fix, step.kind != .rule {
                    if let old { twinLives[old] = step.kind != .halt }
                }
                return " \(label(one)): \(choice.how.map { $0 == .alone ? "solo" : "cuando llegue mi pago" } ?? "ya no"), \(choice.rule == .monthly ? "cada mes" : "cada semana")"
            }
            return said
        case .backup:
            let rows = phone.sorted
            backup = (rows.map(Fields.init), Dictionary(uniqueKeysWithValues: Self.settings.map { ($0, phone.setting($0)) }), Set(rows.compactMap(name)))
            return " (\(rows.count) gastos)"
        case .restore:
            guard let backup, restores < 3, !phone.isOld else { return nil }
            restores += 1
            // «Deshacer» dura unos segundos en Hoy: después de restaurar ya no está.
            undoable[step.phone] = nil
            // Sin haber recibido todo, lo del respaldo puede quedar junto a lo que venía: la app avisa antes.
            if !isAlone, !phones.allSatisfy(\.isCaughtUp) { restoredEarly = true }
            try restore(backup.rows, backup.settings, in: phone)
            #if !SIN_APARTADO
            try open(phone)
            #endif
            for (text, _) in plain where !backup.charges.contains(text) { deleted.insert(text); mayReturn.insert(text) }
            mayReturn.formUnion(deleted)
            let plans = Set(FixedPlan.decode(backup.settings[FixedPlan.key] ?? "").map(\.id.uuidString))
            for id in series.keys where !backup.charges.contains(id + "|original") && !plans.contains(id) {
                series[id]?.isOver = true
                deleted.insert(id + "|original")
                mayReturn.insert(id + "|original")
            }
            return " (\(backup.rows.count) gastos)"
        }
    }

    #if CON_FORMA
    private static let settings = [FixedPlan.key, FixedPlan.removedKey, AnsweredCharges.key, Subscription.key]
    #elseif SIN_AVISOS
    private static let settings = [FixedPlan.key, FixedPlan.removedKey]
    #else
    private static let settings = [FixedPlan.key, FixedPlan.removedKey, AnsweredCharges.key]
    #endif

    /// Como `DailyBackup.restore` y `Settings.restore`, en lo que toca a los cobros.
    private func restore(_ rows: [Fields], _ settings: [String: String], in phone: Phone) throws {
        try phone.use {
            let defaults = UserDefaults.standard, new = rows.map { $0.make() }, old = phone.all
            #if !SIN_AVISOS
            RecurringExpenses.noteRestored(old, by: new)
            let answered = defaults.string(forKey: AnsweredCharges.key) ?? ""
            #endif
            #if SIN_APARTADO
            old.forEach(phone.context.delete)
            new.forEach(phone.context.insert)
            #else
            if CommandLine.arguments.contains("--restaurar-como-antes") {
                old.forEach(phone.context.delete)
                new.forEach(phone.context.insert)
            } else {
                RecurringExpenses.replace(old, with: new, in: phone.context)
            }
            #endif
            try phone.context.save()
            let plans = FixedPlan.saved, removed = defaults.string(forKey: FixedPlan.removedKey) ?? ""
            #if CON_FORMA
            let subscriptions = SubscriptionBook.stored
            #endif
            for (key, text) in settings { defaults.set(text, forKey: key) }
            #if CON_FORMA
            let alone = Set(new.filter { $0.repeatsMonthly == true }.compactMap(\.fixedID) + FixedPlan.saved.map(\.id.uuidString))
            defaults.set(SubscriptionMerge.restoring(SubscriptionBook.stored, over: subscriptions, alone: alone), forKey: Subscription.key)
            #endif
            let list = defaults.string(forKey: FixedPlan.key) ?? ""
            let known = FixedPlan.removed(FixedPlan.joinRemoved(removed, defaults.string(forKey: FixedPlan.removedKey) ?? ""))
            let back = FixedPlan.replacing(plans, with: FixedPlan.decode(list), removed: known, anew: true)
            if !back.list.isEmpty { defaults.set(FixedPlan.encode(back.list, keepingUnreadFrom: list), forKey: FixedPlan.key) }
            if !back.removed.isEmpty { defaults.set(FixedPlan.encode(removed: back.removed), forKey: FixedPlan.removedKey) }
            #if !SIN_AVISOS
            #if SIN_APARTADO
            let charges = Set(new.compactMap(RecurringExpenses.chargeID)
                + new.filter { $0.repeatsMonthly == true }.compactMap(\.fixedID).map(AnsweredCharges.original))
            #else
            let charges = Set(new.flatMap(RecurringExpenses.charges))
            #endif
            let present = charges.union(FixedPlan.saved.map { AnsweredCharges.original($0.id.uuidString) })
            let taken = AnsweredCharges.restoring(present, over: answered, with: defaults.string(forKey: AnsweredCharges.key) ?? "", now: .now)
            if taken != "[]" { defaults.set(taken, forKey: AnsweredCharges.key) }
            #endif
            for key in Self.settings { BudgetSync.push(defaults.string(forKey: key) ?? "", for: key) }
        }
    }

    // MARK: Al final

    /// Los dos con red y abriendo la app, hasta que nada cambie.
    private func settle() throws -> Failure? {
        for round in 0..<20 {
            for phone in round % 2 == 0 ? phones : phones.reversed() {
                // iCloud entrega por partes, y la app se puede abrir entre una y otra. Los ajustes van por su lado.
                if Bool.random(using: &azar) { phone.syncKeys() }
                phone.upload(.max)
                phone.receive(&azar)
                while !phone.inbox.isEmpty, round < 8 {
                    try phone.download(Int.random(in: 1...3, using: &azar), &azar)
                    if Int.random(in: 0..<3, using: &azar) == 0 { try open(phone) }
                }
                try phone.download(.max, &azar)
                phone.syncKeys()
                try open(phone)
                if tells, CommandLine.arguments.contains("--detalle") { print("— vuelta \(round), \(Self.show(now))"); tell(phone); phone.tellWhatIsLeft() }
            }
            if phones.allSatisfy(\.isQuiet) { return nil }
        }
        if tells { for phone in phones { print("— \(phone.name)"); phone.tellWhatIsLeft() } }
        return Failure(what: "NUNCA SE ESTABILIZAN", detail: "20 vueltas y siguen cambiando")
    }

    private func check() -> Failure? {
        let seen = phones.map { phone in phone.sorted.map { Fields($0).values.map { $0.map { "\($0)" } ?? "·" }.joined(separator: " ") } }
        if !isAlone, seen[0].sorted() != seen[1].sorted() {
            let one = Set(seen[0]).symmetricDifference(seen[1]).sorted().first ?? "uno está dos veces en uno solo"
            return Failure(what: "QUEDAN DISTINTOS", detail: one)
        }
        if Self.switches { return checkSwitches() }
        let rows = Dictionary(grouping: phones[0].all, by: { name($0) ?? "?" })
        var accepted: Failure?
        for (text, _) in plain.sorted(by: { $0.key < $1.key }) {
            let count = rows[text]?.count ?? 0
            // Se veía dos veces (se restauró en los dos) y la persona quitó uno en cada iPhone: dos borrados a mano.
            if count == 0, !deleted.contains(text), deletedBy[text]?.count == 2 {
                accepted = Failure(what: "aparte: borrado a mano en los dos", detail: text, isAccepted: true)
                continue
            }
            if count == 0, !deleted.contains(text) { return Failure(what: "SE PERDIÓ un gasto", detail: text) }
            if count > 1, undoneBy[text]?.count != 2, !restoredEarly { return Failure(what: "REPETIDO un gasto", detail: text) }
        }
        if let sawTwo { return Failure(what: "REPETIDO un cobro", detail: sawTwo) }
        for (id, one) in series.sorted(by: { $0.key < $1.key }) {
            let dates = RecurringSchedule.dates(rule: one.rule, anchor: one.first, day: one.day, after: one.first, through: now, calendar: Self.calendar)
            let title = rows[id + "|original"]?.first?.merchant ?? id
            for (named, date) in [(id + "|original", one.first)] + dates.map({ (Self.key(id, $0), $0) }) {
                let count = rows[named]?.count ?? 0, what = "\(title) del \(Self.show(date))"
                if count == 0, !deleted.contains(named), !one.isOver, date <= now { return Failure(what: "SE PERDIÓ un cobro", detail: what) }
                let moves = movedBy[named] ?? []
                if count > 1, restoredEarly || changedBy[named]?.count == 2 {
                    accepted = Failure(what: restoredEarly ? "aparte: repetido, se restauró sin haber recibido todo" : "aparte: repetido, cambiado distinto en los dos",
                                       detail: what, isAccepted: true)
                    continue
                }
                if count > 1 || (count == 1 && deleted.contains(named) && !mayReturn.contains(named)), drewTheSame(named) {
                    accepted = Failure(what: "aparte: repetido o vuelto, la misma fracción de segundo", detail: what, isAccepted: true)
                    continue
                }
                if count > 1 { return Failure(what: "REPETIDO un cobro", detail: what) }
                if count == 1, deleted.contains(named), !mayReturn.contains(named), changedBy[named]?.count != 2 {
                    if restoredEarly { accepted = Failure(what: "aparte: volvió, se restauró sin haber recibido todo", detail: what, isAccepted: true); continue }
                    return Failure(what: "VOLVIÓ uno borrado", detail: what)
                }
                guard let row = rows[named]?.first, !restored, changedBy[named]?.count == 1, !deleted.contains(named) else { continue }
                if moves.count == 1, abs(row.date.timeIntervalSince(moves[0].1)) > 90 { return Failure(what: "VOLVIÓ a su día uno movido", detail: what) }
                if let said = corrections[named], said.count == 1, row.amount != said[0] { return Failure(what: "SE PERDIÓ una corrección", detail: what) }
            }
        }
        return accepted
    }

    private func tell(_ phone: Phone) {
        print("\niPhone \(phone.name) al final:")
        for one in phone.sorted {
            let apart = String(format: "%.7f", one.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1))
            let how = one.repeatsMonthly == true ? "se repite (\(apart))" : one.isRepeat == true ? "cobro \(one.fixedID?.prefix(5) ?? "")" + (one.fixedOf == one.fixedID ? " parado (\(apart))" : "") : ""
            print("  \(Self.show(one.date))  \(one.merchant)  \(one.amount)  \(how)")
        }
        #if !SIN_APARTADO
        if CommandLine.arguments.contains("--detalle") {
            phone.use {
                for one in SetAside.entries { print("  apartado \(one.row.fixedID?.prefix(5) ?? "")  \(Self.show(one.row.date))  \(one.row.amount)  \(one.byHand ? "a mano" : "")  falta desde \(one.missedSince.map(Self.show) ?? "—")") }
                print("  corregidos " + AnsweredCharges.corrected(UserDefaults.standard.string(forKey: AnsweredCharges.key) ?? "").map { String($0.prefix(5)) }.sorted().joined(separator: " "))
            }
        }
        #endif
    }

    private static func show(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        return "\(parts.day!) \(months[parts.month! - 1])"
    }
}
