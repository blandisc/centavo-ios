import CoreLocation
import SwiftData
import XCTest
@testable import Centavo

/// «Guardar dónde pagas» on a new iPhone (2026-12-24): the switch travelled, the permission didn't,
/// and it looked on and saved nothing.
@MainActor
final class PaymentPlaceTests: XCTestCase {
    func testNeverAskedIsNotOn() {
        let access = PaymentPlace.Access(.notDetermined)
        XCTAssertFalse(PaymentPlace.works(isOn: true, access: access), "Se ve encendido sin permiso")
        XCTAssertTrue(PaymentPlace.asksOnOpening(isOn: true, access: access, hasAsked: false), "No lo pide al abrir")
        XCTAssertFalse(PaymentPlace.asksOnOpening(isOn: true, access: access, hasAsked: true), "Pregunta una y otra vez")
    }

    func testDeniedSaysSoAndDoesNotAsk() {
        for status in [CLAuthorizationStatus.denied, .restricted] {
            let access = PaymentPlace.Access(status)
            XCTAssertFalse(PaymentPlace.works(isOn: true, access: access))
            XCTAssertFalse(PaymentPlace.asksOnOpening(isOn: true, access: access, hasAsked: false))
            XCTAssertNotNil(PaymentPlace.warning(isOn: true, access: access), "Falló en silencio")
        }
    }

    func testAllowedWorksQuietly() {
        for status in [CLAuthorizationStatus.authorizedWhenInUse, .authorizedAlways] {
            let access = PaymentPlace.Access(status)
            XCTAssertTrue(PaymentPlace.works(isOn: true, access: access))
            XCTAssertFalse(PaymentPlace.asksOnOpening(isOn: true, access: access, hasAsked: false))
            XCTAssertNil(PaymentPlace.warning(isOn: true, access: access))
        }
    }

    func testOffAsksAndSaysNothing() {
        for access in [PaymentPlace.Access.allowed, .unasked, .denied] {
            XCTAssertFalse(PaymentPlace.works(isOn: false, access: access))
            XCTAssertFalse(PaymentPlace.asksOnOpening(isOn: false, access: access, hasAsked: false))
            XCTAssertNil(PaymentPlace.warning(isOn: false, access: access))
        }
    }

    // MARK: Every way out without a place says which it was

    private func found(isOn: Bool = true, _ access: PaymentPlace.Access, _ location: CLLocation?) async -> PlaceNote.Reason? {
        switch await PaymentPlace.find(isOn: isOn, access: access, fetch: { location }) {
        case .place: nil
        case .missing(let reason): reason
        }
    }

    func testEachWayOutHasItsReason() async {
        let here = CLLocation(latitude: 19.4, longitude: -99.1)
        let off = await found(isOn: false, .allowed, here)
        let unasked = await found(.unasked, here)
        let denied = await found(.denied, here)
        let slow = await found(.allowed, nil)
        let fine = await found(.allowed, here)
        XCTAssertEqual([off, unasked, denied, slow, fine], [.off, .unasked, .denied, .noFix, nil])
    }

    private func written(_ found: PaymentPlace.Found) async throws -> (latitude: Double?, note: PlaceNote?) {
        let before = UserDefaults.standard.data(forKey: PlaceNote.key)
        UserDefaults.standard.removeObject(forKey: PlaceNote.key)
        defer { UserDefaults.standard.set(before, forKey: PlaceNote.key) }
        let container = try ModelContainer(for: Expense.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let expense = Expense(amount: 50, currencyMarker: "$", merchant: "Tienda", date: .now, category: nil)
        context.insert(expense)
        try context.save()
        await ExpenseRecorder.addPlace(to: expense, by: .wallet, in: context) { found }
        return (expense.latitude, PlaceNote.all().last)
    }

    func testAnExpenseWithoutPlaceKeepsWhy() async throws {
        let missing = try await written(.missing(.noFix))
        XCTAssertNil(missing.latitude)
        XCTAssertEqual(missing.note?.reason, .noFix)
        XCTAssertEqual(missing.note?.way, .wallet)
        let kept = try await written(.place(.init(latitude: 19.4, longitude: -99.1)))
        XCTAssertEqual(kept.latitude, 19.4)
        XCTAssertNotNil(kept.note, "Tampoco dice cuándo sí se guardó")
        XCTAssertNil(kept.note?.reason)
        let off = try await written(.missing(.off))
        XCTAssertNil(off.note, "Apagado no hay nada que explicar")
    }

    /// The sheet says why only where something went wrong, and only of that expense (LU1).
    func testTheSheetSaysWhyItHasNoPlace() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "lugares-prueba"))
        defer { defaults.removePersistentDomain(forName: "lugares-prueba") }
        let paid = Date(timeIntervalSince1970: 1_798_000_000.123456)
        PlaceNote(expense: paid, reason: .denied, way: .wallet).keep(defaults: defaults)
        PlaceNote(expense: paid.addingTimeInterval(60), way: .wallet).keep(defaults: defaults)
        PlaceNote(expense: paid.addingTimeInterval(120), reason: .off, way: .hand).keep(defaults: defaults)
        XCTAssertNotNil(PlaceNote.why(paid, defaults: defaults))
        XCTAssertNil(PlaceNote.why(paid.addingTimeInterval(60), defaults: defaults), "Tiene lugar y dice que no")
        XCTAssertNil(PlaceNote.why(paid.addingTimeInterval(120), defaults: defaults), "Apagado no se explica")
        XCTAssertNil(PlaceNote.why(paid.addingTimeInterval(1), defaults: defaults), "Es de otro gasto")
        let other = paid.addingTimeInterval(-3 * 86_400)
        PlaceNote.move(from: paid, to: other, defaults: defaults)
        XCTAssertNotNil(PlaceNote.why(other, defaults: defaults), "Al cambiar el día se perdió el porqué")
        XCTAssertNil(PlaceNote.why(paid, defaults: defaults))
    }

    /// Nothing private in it: no place, shop or amount.
    func testTheNoteHoldsNoPlaceNorShop() throws {
        let data = try JSONEncoder().encode(PlaceNote(expense: .now, reason: .noFix, way: .hand))
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        XCTAssertEqual(Set(keys), ["expense", "reason", "way", "access", "isPrecise", "inFront"])
        XCTAssertTrue(PlaceNote.key.contains("."), "Sin punto en su nombre viajaría en el respaldo")
    }
}
