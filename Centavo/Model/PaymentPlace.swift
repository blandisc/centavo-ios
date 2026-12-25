import CoreLocation
import Foundation

/// Where a payment happened: the iPhone's own position the moment it was logged, the way
/// Wallet shows a map under each charge. Wallet does not hand its location to Atajos, so
/// this is where the person was: right for a payment in a shop, their own place for one
/// online. Only with «Guardar dónde pagas» on and the location permission given.
@MainActor
enum PaymentPlace {
    static let key = "guardarUbicacion"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    /// What this iPhone lets the app do. The switch travels to a new iPhone and the permission
    /// doesn't: «on» with a permission nobody was asked for saved no place, and
    /// the switch said it did (2026-12-24).
    enum Access: Equatable {
        case allowed
        /// Never asked on this iPhone (a new one), or allowed only once.
        case unasked
        /// The person said no (or the iPhone doesn't let it): only Ajustes of the iPhone turns it on.
        case denied

        init(_ status: CLAuthorizationStatus) {
            switch status {
            case .authorizedWhenInUse, .authorizedAlways: self = .allowed
            case .notDetermined: self = .unasked
            default: self = .denied
            }
        }
    }

    static var access: Access { Access(CLLocationManager().authorizationStatus) }

    /// Whether the place really gets saved: what the switch in Ajustes shows, never the wish alone.
    static func works(isOn: Bool, access: Access) -> Bool { isOn && access == .allowed }

    /// On, and this iPhone was never asked: opening the app asks, once. When iOS takes the question
    /// away unanswered the app comes back to the front, and asking again right there never ended:
    /// question after question, with the app stuck (2026-12-24).
    static func asksOnOpening(isOn: Bool, access: Access, hasAsked: Bool) -> Bool {
        isOn && access == .unasked && !hasAsked
    }

    /// Already asked since the app opened.
    private(set) static var hasAsked = false

    /// What «Hoy» says while it is on and nothing is saved; `nil` when there is nothing to say.
    static func warning(isOn: Bool, access: Access) -> String? {
        guard isOn, access == .denied else { return nil }
        return String(localized: "Ya no se guarda dónde pagas: falta el permiso de ubicación. Revísalo en ··· › Ajustes.")
    }

    /// Posted when the location permission changes (the answer to the system's question).
    static let permissionChanged = Notification.Name("PaymentPlace.permissionChanged")

    /// Where the iPhone is now, or why it isn't known.
    static func find(timeout: Duration = .seconds(8)) async -> Found {
        await find(isOn: isOn, access: access) { await OneShotLocation().fetch(timeout: timeout) }
    }

    /// Apart from `find()` so every way out can be tried without the system's location.
    static func find(isOn: Bool, access: Access, fetch: () async -> CLLocation?) async -> Found {
        guard isOn else { return .missing(.off) }
        switch access {
        case .unasked: return .missing(.unasked)
        case .denied: return .missing(.denied)
        case .allowed: break
        }
        guard let location = await fetch() else { return .missing(.noFix) }
        return .place(location.coordinate)
    }

    enum Found {
        case place(CLLocationCoordinate2D)
        case missing(PlaceNote.Reason)
    }

    /// Asks for the permission, from the switch in Ajustes or on opening.
    static func requestPermission() {
        hasAsked = true
        Permission.shared.request()
    }

    @MainActor
    private final class Permission: NSObject, CLLocationManagerDelegate {
        static let shared = Permission()
        private let manager = CLLocationManager()
        /// The system's question is up.
        private var isAsking = false

        func request() {
            isAsking = access == .unasked
            manager.delegate = self
            manager.requestWhenInUseAuthorization()
        }

        nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            Task { @MainActor in self.settle() }
        }

        /// A «no» to the question turns the switch off: it was just answered, so nothing insists.
        private func settle() {
            if isAsking, access != .unasked {
                isAsking = false
                if access == .denied { UserDefaults.standard.set(false, forKey: key) }
            }
            NotificationCenter.default.post(name: PaymentPlace.permissionChanged, object: nil)
        }
    }
}

/// One position, then it stops: a recent and good one if the iPhone already has it, else the one it
/// is asked for, else the best at hand when the time is up. At six seconds the app used to give up
/// with nothing (2026-12-24).
@MainActor
private final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    /// How old a position may be and still say where the payment was.
    private static let freshSeconds: TimeInterval = 120
    /// Meters: the shop, not only the neighborhood.
    private static let good: CLLocationAccuracy = 100
    /// Past this it would put the pin on another part of the city.
    private static let worst: CLLocationAccuracy = 1000

    private static func isFresh(_ location: CLLocation) -> Bool {
        // The system's clock, not `AppClock`: the position carries the real time.
        location.horizontalAccuracy >= 0 && -location.timestamp.timeIntervalSinceNow < freshSeconds
    }

    func fetch(timeout: Duration) async -> CLLocation? {
        if let last = manager.location, Self.isFresh(last), last.horizontalAccuracy <= Self.good { return last }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            // `requestLocation`, which is what has worked for a payment with the app closed.
            manager.requestLocation()
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                self.finish(self.manager.location)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        guard let continuation else { return }
        self.continuation = nil
        manager.stopUpdatingLocation()
        continuation.resume(returning: location.flatMap { isWorthKeeping($0) ? $0 : nil })
    }

    /// With an approximate permission kilometers is all there is, and the person chose it.
    private func isWorthKeeping(_ location: CLLocation) -> Bool {
        guard Self.isFresh(location) else { return false }
        return location.horizontalAccuracy <= Self.worst || manager.accuracyAuthorization == .reducedAccuracy
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.finish(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(self.manager.location) }
    }
}
