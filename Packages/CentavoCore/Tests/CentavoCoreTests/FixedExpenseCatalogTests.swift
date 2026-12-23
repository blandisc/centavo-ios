import XCTest
@testable import CentavoCore

final class FixedExpenseCatalogTests: XCTestCase {
    func testCommonFixedExpensesComeWithTheirCategory() {
        XCTAssertEqual(FixedExpenseCatalog.category(for: "Renta"), "Hogar")
        XCTAssertEqual(FixedExpenseCatalog.category(for: " luz "), "Servicios")
        XCTAssertEqual(FixedExpenseCatalog.category(for: "Música"), "Suscripciones")
        XCTAssertEqual(FixedExpenseCatalog.category(for: "Netflix"), "Suscripciones")
    }

    func testAnEverydayWordInsideAnotherNameSaysNothing() {
        XCTAssertNil(FixedExpenseCatalog.category(for: "Farmacia La Luz"))
        XCTAssertNil(FixedExpenseCatalog.category(for: "Colegiatura"))
    }
}
