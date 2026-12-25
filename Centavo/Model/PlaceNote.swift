import CoreLocation
import Foundation
import UIKit

/// Why an expense was left without its place, kept on this iPhone only (2026-12-24: from one day to
/// the next none had it, and nothing said why). No coordinates, no merchant, no amount: when, by
/// which way, and what the iPhone allowed. Its key keeps it out of the backup and of iCloud.
struct PlaceNote: Codable, Equatable {
    enum Reason: String, Codable {
        case off, unasked, denied
        /// Allowed, and no position came in time.
        case noFix
        /// Written down with a time of its own, not as it happened.
        case notNow
        /// The expense was deleted meanwhile.
        case gone
        /// The place came and the store didn't keep it.
        case notSaved
    }

    enum Way: String, Codable { case wallet, notice, hand }

    /// The expense's own time: what tells which one it is.
    let expense: Date
    /// `nil`: it kept its place.
    var reason: Reason?
    let way: Way
    let access: String
    let isPrecise: Bool
    let inFront: Bool

    static let key = "respaldo.esteIPhone.lugares"
    /// A few weeks of expenses.
    static let kept = 200

    @MainActor
    init(expense: Date, reason: Reason? = nil, way: Way) {
        self.expense = expense
        self.reason = reason
        self.way = way
        access = String(describing: PaymentPlace.access)
        isPrecise = CLLocationManager().accuracyAuthorization == .fullAccuracy
        inFront = UIApplication.shared.applicationState == .active
    }

    static func all(defaults: UserDefaults = .standard) -> [PlaceNote] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PlaceNote].self, from: data)) ?? []
    }

    /// Why the expense of that moment has no map, to say it on its sheet (owner, 2026-12-24, LU1).
    /// `nil`: it has its place, nobody noted anything (an older one), or there is nothing to explain.
    static func why(_ expense: Date, defaults: UserDefaults = .standard) -> LocalizedStringResource? {
        // Within a millisecond: written and read back, a date may lose its last digits.
        guard let note = all(defaults: defaults).last(where: { abs($0.expense.timeIntervalSince(expense)) < 0.001 }) else { return nil }
        switch note.reason {
        case .unasked, .denied: return "Sin lugar: faltaba el permiso de ubicación."
        case .noFix: return "Sin lugar: tu iPhone no encontró dónde estabas."
        case .notNow: return "Sin lugar: se anotó después del pago."
        case .notSaved: return "Sin lugar: no se pudo guardar."
        case .off, .gone, nil: return nil
        }
    }

    func keep(defaults: UserDefaults = .standard) {
        let notes = (Self.all(defaults: defaults) + [self]).suffix(Self.kept)
        guard let data = try? JSONEncoder().encode(Array(notes)) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
