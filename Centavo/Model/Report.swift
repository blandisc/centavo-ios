import CentavoCore
import Foundation

/// «Algo no se anotó bien»: the app sends nothing by itself, so a payment that went wrong is only
/// known if the person says so. This writes the mail for them; they read it whole and send it.
/// Never an amount, a shop, a card or a notice's text.
enum Report {
    static let address = "blandisc@yahoo.com.mx"

    static func url(pending: [PendingPayment]) -> URL? {
        ReportMail.url(to: address, subject: String(localized: "Al día: algo no se anotó bien"), body: body(pending: pending))
    }

    /// For whoever has no mail app here: where it goes and what it says.
    static func copied(pending: [PendingPayment]) -> String { address + "\n\n" + body(pending: pending) }

    static func body(pending: [PendingPayment]) -> String {
        let counts = ReportMail.counts(pending)
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let patch = system.patchVersion > 0 ? ".\(system.patchVersion)" : ""
        return [
            String(localized: "Cuéntanos qué pasó. No hace falta que escribas montos ni comercios:"),
            "", "", "",
            String(localized: "Esto nos ayuda a encontrar la falla. Borra lo que no quieras mandar:"),
            AppVersion.shownLine,
            "\(model) · iOS \(system.majorVersion).\(system.minorVersion)\(patch)",
            String(localized: "Idioma y región: \(Locale.current.identifier)"),
            String(localized: "Moneda: \(CurrencyPreference.current)"),
            String(localized: "Avisos de Wallet sin monto: \(counts.unread)"),
            String(localized: "Pagos que no se pudieron guardar: \(counts.unsaved)")
        ].joined(separator: "\n")
    }

    /// «iPhone18,3»: which iPhone it is, not whose.
    private static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
