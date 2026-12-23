@testable import Centavo
import XCTest

/// «Tus gastos están a salvo» is a promise: it is only said when a recent copy is known to be in
/// iCloud (A2, 2026-12-22).
final class BackupStandingTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func standing(setUp: Bool = true, hoursAgo: Double? = 3, cloud: DailyBackup.CloudState? = .uploaded,
                          failedHoursAgo: Double? = nil, aside: Bool = false) -> BackupStanding {
        BackupStanding(isSetUp: setUp, last: hoursAgo.map { now.addingTimeInterval(-$0 * 3600) }, cloud: cloud,
                       lastFailure: failedHoursAgo.map { now.addingTimeInterval(-$0 * 3600) }, isAside: aside, now: now)
    }

    func testSoloDiceASalvoConUnaCopiaRecienteEnICloud() {
        XCTAssertEqual(standing(), .safe)
        XCTAssertEqual(standing(failedHoursAgo: 10), .safe, "Un intento fallido anterior ya no cuenta")
        for cloud in [DailyBackup.CloudState.local, .failed, nil] {
            XCTAssertEqual(standing(cloud: cloud), .attention)
        }
        XCTAssertEqual(standing(hoursAgo: 72), .attention, "Tres días sin respaldo no es a salvo")
        XCTAssertEqual(standing(failedHoursAgo: 1), .attention)
        XCTAssertEqual(standing(aside: true), .attention)
    }

    func testAntesDelPrimerRespaldo() {
        XCTAssertEqual(standing(setUp: false, hoursAgo: nil, cloud: nil), .notSetUp)
        XCTAssertEqual(standing(hoursAgo: nil, cloud: nil), .never)
        XCTAssertEqual(standing(hoursAgo: nil, cloud: nil, failedHoursAgo: 1), .attention)
        XCTAssertEqual(standing(cloud: .uploading), .uploading)
    }
}
