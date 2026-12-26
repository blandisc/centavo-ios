import CentavoCore
import XCTest
@testable import Centavo

/// Every test starts without what the simulator's own app had saved that changes today's figure:
/// a reused one kept the demo's subscriptions and sixteen tests of the budget failed by $1
/// (2026-12-24). What was there comes back at the end. The bundle's `NSPrincipalClass`.
@objc(CleanSettings)
final class CleanSettings: NSObject, XCTestObservation {
    private static let keys = [Subscription.key, Subscription.dismissedKey, FixedPlan.key, FixedPlan.removedKey, PairedSave.journalKey, AllowanceMode.key,
                               ReminderChoice.key, AnsweredCharges.key,
                               // What a test sets aside, the app of the simulator took for missed, and wrote it down (2026-12-25).
                               SetAside.key, RecurringExpenses.retiredKey]
    private var before: [String: Any] = [:]

    override init() {
        super.init()
        XCTestObservationCenter.shared.addTestObserver(self)
    }

    func testBundleWillStart(_ testBundle: Bundle) {
        for key in Self.keys { before[key] = UserDefaults.standard.object(forKey: key) }
    }

    func testCaseWillStart(_ testCase: XCTestCase) {
        for key in Self.keys { UserDefaults.standard.removeObject(forKey: key) }
    }

    func testBundleDidFinish(_ testBundle: Bundle) {
        for key in Self.keys { UserDefaults.standard.set(before[key], forKey: key) }
    }
}

@MainActor
final class CleanSettingsTests: XCTestCase {
    /// Before the test starts, as the simulator would have it.
    override class func setUp() {
        super.setUp()
        let saved = Subscription(name: "De otra corrida", icon: "cloud", color: 1,
                                 terms: .init(from: .now, amount: 100, currency: "USD", first: .now))
        UserDefaults.standard.set(Subscription.encode([saved], keepingUnreadFrom: ""), forKey: Subscription.key)
    }

    func testATestDoesNotReadTheSimulatorsSubscriptions() {
        XCTAssertEqual(SubscriptionBook.saved, [], "La prueba leyó lo que guardó la app del simulador")
    }
}
