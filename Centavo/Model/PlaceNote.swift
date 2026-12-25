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
    private(set) var expense: Date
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
        guard let note = all(defaults: defaults).last(where: { $0.isOf(expense) }) else { return nil }
        switch note.reason {
        case .unasked, .denied: return "Sin lugar: faltaba el permiso de ubicación."
        case .noFix: return "Sin lugar: tu iPhone no encontró dónde estabas."
        case .notNow: return "Sin lugar: se anotó después del pago."
        case .notSaved: return "Sin lugar: no se pudo guardar."
        case .off, .gone, nil: return nil
        }
    }

    /// The expense was moved to another day: its note goes along.
    static func move(from old: Date, to new: Date, defaults: UserDefaults = .standard) {
        let notes = all(defaults: defaults)
        guard old != new, notes.contains(where: { $0.isOf(old) }) else { return }
        store(notes.map { $0.isOf(old) ? $0.moved(to: new) : $0 }, defaults: defaults)
    }

    /// Within a millisecond: written and read back, a date may lose its last digits.
    private func isOf(_ date: Date) -> Bool { abs(expense.timeIntervalSince(date)) < 0.001 }

    private func moved(to date: Date) -> PlaceNote {
        var note = self
        note.expense = date
        return note
    }

    private static func store(_ notes: [PlaceNote], defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(notes) else { return }
        defaults.set(data, forKey: key)
    }

    func keep(defaults: UserDefaults = .standard) {
        Self.store((Self.all(defaults: defaults) + [self]).suffix(Self.kept), defaults: defaults)
    }
}
