import CentavoCore
import XCTest
@testable import Centavo

final class ReportTests: XCTestCase {
    /// Lo que se promete en la página de privacidad: ni montos, ni comercios, ni tarjetas.
    func testNothingOfAPaymentTravels() throws {
        let pending = [PendingPayment(kind: .unsaved, text: "$319.45 en Zapatería", date: .now, amount: "$319.45",
                                      merchant: "Zapatería", card: "Banco azul"),
                       PendingPayment(kind: .unread, text: "Florería", date: .now)]
        let body = Report.body(pending: pending)
        for secret in ["319", "Zapatería", "Banco azul", "Florería"] { XCTAssertFalse(body.contains(secret), secret) }
        XCTAssertEqual(Report.copied(pending: pending), "\(Report.address)\n\n\(body)")
        XCTAssertTrue(body.contains("Avisos de Wallet sin monto: 1"))
        XCTAssertTrue(body.contains("Pagos que no se pudieron guardar: 1"))
        XCTAssertTrue(try XCTUnwrap(Report.url(pending: pending)).absoluteString.hasPrefix("mailto:\(Report.address)?subject="))
    }
}
