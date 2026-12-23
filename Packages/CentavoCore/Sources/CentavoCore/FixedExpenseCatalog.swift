import Foundation

/// The category of a fixed expense from what the person calls it («Renta», «Luz»), so it doesn't
/// come out asking for one (2026-12-23). Only the whole name counts: these are everyday words, and
/// inside a shop's name they mean something else («Farmacia La Luz»). A brand it doesn't have is
/// looked up in `MerchantCatalog`.
public enum FixedExpenseCatalog {
    private static let names: [String: String] = [
        "renta": "Hogar", "rent": "Hogar", "hipoteca": "Hogar", "mantenimiento": "Hogar",
        "luz": "Servicios", "electricity": "Servicios", "internet": "Servicios", "celular": "Servicios",
        "phone": "Servicios", "agua": "Servicios", "water": "Servicios", "gas": "Servicios",
        "streaming": "Suscripciones", "musica": "Suscripciones", "music": "Suscripciones",
        "gimnasio": "Salud", "gym": "Salud",
    ]

    public static func category(for name: String) -> String? {
        let whole = MerchantCatalog.tokens(name).joined(separator: " ")
        return names[whole] ?? MerchantCatalog.category(for: name)
    }
}
