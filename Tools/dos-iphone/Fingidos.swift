import CentavoCore
import Foundation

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

struct UUID: Hashable, Codable, Sendable, CustomStringConvertible {
    let uuidString: String
    init() {
        let text = String(Azar.app.next(), radix: 16, uppercase: true)
        uuidString = String(repeating: "0", count: 16 - text.count) + text
    }
    init?(uuidString: String) { self.uuidString = uuidString }
    init(from decoder: Decoder) throws { uuidString = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(uuidString)
    }
    var description: String { uuidString }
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
}
enum SubscriptionBook {
    static let unreadableKey = "k"
    static var defaults: UserDefaults { .standard }
    static func join(mine: String, remote: String) -> (local: String?, cloud: String?) { (remote, nil) }
}
enum ReminderChoice {
    static let key = "l"
    static func join(_ mine: String, _ theirs: String) -> String { theirs }
}
func currencyStyle(_ code: String) -> Decimal.FormatStyle.Currency { .currency(code: code) }
