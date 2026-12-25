@testable import CentavoCore
import XCTest

final class ReportMailTests: XCTestCase {
    func testTheMessageArrivesAsWritten() throws {
        let url = try XCTUnwrap(ReportMail.url(to: "alguien@ejemplo.com", subject: "Al día: ¿qué pasó?", body: "Uno + uno & más\nDos #2"))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, "alguien@ejemplo.com")
        XCTAssertEqual(parts.queryItems?.first { $0.name == "subject" }?.value, "Al día: ¿qué pasó?")
        XCTAssertEqual(parts.queryItems?.first { $0.name == "body" }?.value, "Uno + uno & más\r\nDos #2")
        XCTAssertFalse(url.absoluteString.contains("+"))
        XCTAssertNil(ReportMail.url(to: "", subject: "", body: ""))
    }

    func testOnlyHowManyOfEachKind() {
        let list = [PendingPayment(kind: .unread, text: "Tienda", date: .now), PendingPayment(kind: .unsaved, text: "$319", date: .now),
                    PendingPayment(kind: .unread, text: "Taxi", date: .now)]
        XCTAssertEqual(ReportMail.counts(list).unread, 2)
        XCTAssertEqual(ReportMail.counts(list).unsaved, 1)
    }
}
