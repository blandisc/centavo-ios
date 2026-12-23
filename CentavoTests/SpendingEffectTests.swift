@testable import Centavo
import CentavoCore
import XCTest

/// «Después te quedan… para hoy», under the amount while an expense is typed (G6, 2026-12-22).
final class SpendingEffectTests: XCTestCase {
    private func effect(_ amount: Decimal, replacing: Decimal = 0, spent: Decimal = 0) -> SpendingEffect? {
        // $100 a day, on the first day of a month of 31.
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12)) ?? .now
        guard let pace = BudgetPace(budget: 3100, spent: spent, on: day) else { return nil }
        return SpendingEffect(pace: pace, amount: amount, replacing: replacing) { value, _ in "\(value)" }
    }

    func testDiceCuantoQuedaDespues() {
        XCTAssertEqual(effect(30)?.text.contains("70"), true)
        XCTAssertEqual(effect(30)?.isOver, false)
    }

    func testPasarseLoDiceEnPositivo() {
        XCTAssertEqual(effect(130)?.isOver, true)
        XCTAssertEqual(effect(130)?.text.contains("30"), true)
        XCTAssertEqual(effect(130)?.text.contains("-"), false)
    }

    func testCorregirUnGastoNoLoCuentaDosVeces() {
        XCTAssertEqual(effect(50, replacing: 50, spent: 50)?.text.contains("50"), true)
    }

    func testSinCifraDeHoyNoDiceNada() {
        XCTAssertNil(effect(10, spent: 4000))
    }
}
