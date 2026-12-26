import CentavoCore
import Foundation
import SwiftData

// Lo que la app toma del iPhone y aquí se finge, con el mismo nombre: el código de la app no cambia.

/// Los ajustes del iPhone que está en uso (`Phone.use`).
final class UserDefaults: @unchecked Sendable {
    static let standard = UserDefaults()
    var values: [String: Any] = [:]
    func string(forKey key: String) -> String? { values[key] as? String }
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    func set(_ value: Any?, forKey key: String) {
        // `--sin-apartado`: para medir qué hace el apartado, sin él.
        if key == "respaldo.cobrosApartados", CommandLine.arguments.contains("--sin-apartado") { return }
        values[key] = value
    }
    func removeObject(forKey key: String) { values[key] = nil }
}

/// Los ajustes en iCloud, como los ve el iPhone en uso.
final class NSUbiquitousKeyValueStore: @unchecked Sendable {
    static let `default` = NSUbiquitousKeyValueStore()
    static let didChangeExternallyNotification = Notification.Name("dos-iphone")
    var values: [String: String] = [:]
    var dirty: Set<String> = []
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String, forKey key: String) {
        guard values[key] != value else { return }
        values[key] = value
        dirty.insert(key)
    }
    @discardableResult func synchronize() -> Bool { true }
}

/// Con semilla: la misma historia da los mismos identificadores.
struct Azar: RandomNumberGenerator {
    nonisolated(unsafe) static var app = Azar(seed: 1)
    var state: UInt64
    /// Revuelta antes de empezar: sin eso, dos semillas seguidas daban la misma historia corrida un paso.
    init(seed: UInt64) {
        var z = seed &+ 0x1234_5678_9ABC_DEF1
        z = (z ^ (z >> 33)) &* 0xFF51_AFD7_ED55_8CCD
        z = (z ^ (z >> 33)) &* 0xC4CE_B9FE_1A85_EC53
        state = z ^ (z >> 33)
    }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension Azar {
    /// Como `UUID()`, con semilla (`Tools/dos-iphone.sh` lo cambia al copiar el código).
    static func uuid() -> UUID {
        let n = app.next()
        func byte(_ at: UInt64) -> UInt8 { UInt8(truncatingIfNeeded: n >> (56 - 8 * at)) }
        return UUID(uuid: (byte(0), byte(1), byte(2), byte(3), byte(4), byte(5), byte(6), byte(7), 0, 0, 0, 0, 0, 0, 0, 0))
    }
}

/// La hora de la app: la de verdad, o la de la historia (`--cambia`), donde cada llamada es un poco después.
enum AppClock {
    nonisolated(unsafe) static var story: Date?
    static var now: Date {
        guard let one = story else { return .now }
        story = one.addingTimeInterval(0.01)
        return one
    }
}

extension Double {
    static func random(in range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &Azar.app) }
}

enum DailyBackup { enum Failure: Error { case unreadable(BackupError) } }
enum CloudImport { static func watch() {} }
@MainActor enum ChargeNotices { static func refresh() {} }
enum UserCatalog {
    static let categoriesKey = "a", sourcesKey = "b", defaultSourceKey = "c", hiddenCategoriesKey = "d", categoryRulesKey = "e"
    static let deletedCategoriesKey = "f", merchantRenamesKey = "g", categoryColorsKey = "h", sourceColorsKey = "i", cardRenamesKey = "j"
    static func same(_ left: String, _ right: String) -> Bool { left.lowercased() == right.lowercased() }
}
enum SubscriptionWords { static func look(for name: String, among: [Subscription]) -> (icon: String, color: Int) { ("tag", 0) } }
enum ReminderBook { static func carry(from old: String?, to new: String) {}; static func carryBack(from one: Subscription) {} }
@MainActor enum HomeModel { static var originals: FetchDescriptor<Expense> { FetchDescriptor(predicate: #Predicate { $0.repeatsMonthly == true }) } }
enum ReminderChoice {
    static let key = "l"
    static func join(_ mine: String, _ theirs: String) -> String { theirs }
}
func currencyStyle(_ code: String) -> Decimal.FormatStyle.Currency { .currency(code: code) }
enum ExpenseRecorder { static let maxMerchantLength = 120 }
