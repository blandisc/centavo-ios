import XCTest
@testable import CentavoCore

final class SentenceStopTests: XCTestCase {
    func testASentenceThatEndsInAnHourHasOnePeriod() {
        XCTAssertEqual("Próximo aviso: hoy, 9 a. m.. Los siguientes, una semana antes.".withSingleStops,
                       "Próximo aviso: hoy, 9 a. m. Los siguientes, una semana antes.")
        XCTAssertEqual("Next reminder: today, 9 AM.".withSingleStops, "Next reminder: today, 9 AM.")
        XCTAssertEqual("Espera...".withSingleStops, "Espera...")
    }
}
