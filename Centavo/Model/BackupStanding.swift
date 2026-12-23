import Foundation

/// How the backup stands, in one line at the top of «Respaldo» (A2, 2026-12-22). «A salvo» only
/// when it is true: a recent copy, known to be in iCloud, and nothing failed or set aside since.
enum BackupStanding: Equatable {
    case notSetUp, never, uploading, attention, safe

    /// A nightly backup is late after this many days.
    static let lateAfter = 2

    init(isSetUp: Bool, last: Date?, cloud: DailyBackup.CloudState?, lastFailure: Date?, isAside: Bool,
         now: Date = AppClock.now) {
        guard isSetUp else { self = .notSetUp; return }
        guard let last else { self = lastFailure == nil ? .never : .attention; return }
        let late = Calendar.current.date(byAdding: .day, value: Self.lateAfter, to: last).map { now > $0 } ?? true
        let failed = lastFailure.map { $0 > last } ?? false
        if late || failed || isAside { self = .attention; return }
        switch cloud {
        case .uploaded: self = .safe
        case .uploading: self = .uploading
        case .local, .failed, nil: self = .attention
        }
    }

    var title: String {
        switch self {
        case .notSetUp: String(localized: "Respalda tus gastos")
        case .never: String(localized: "Listo para respaldar")
        case .uploading: String(localized: "Subiendo a iCloud")
        case .attention: String(localized: "Revisa tu respaldo")
        case .safe: String(localized: "Tus gastos están a salvo")
        }
    }
}
