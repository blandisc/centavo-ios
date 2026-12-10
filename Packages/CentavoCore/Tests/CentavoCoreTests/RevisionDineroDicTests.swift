import Foundation
import Testing
@testable import CentavoCore

/// Revisión de la lógica de dinero (9 dic 2026): cada prueba falla sin su arreglo.
struct RevisionDineroDicTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// «Registrar gasto» con «Importe» vacío y el comercio sí: el pago queda pendiente con la tienda.
    @Test func importeVacioConComercioQuedaPendiente() throws {
        let kept = try #require(PendingPayment.unreadCharge("  ", merchant: "Oxxo", card: "BBVA", date: now))
        #expect(kept.merchant == "Oxxo")
        #expect(kept.card == "BBVA")
        #expect(!kept.mayAgeOut)
        // Lo que sí llegó como texto se guarda como llegó.
        #expect(PendingPayment.unreadCharge("Google", merchant: "Oxxo", card: nil, date: now)?.text == "Google")
        // Sin nada de nada, no hay qué guardar.
        #expect(PendingPayment.unreadCharge("", merchant: nil, card: " ", date: now) == nil)
    }

    /// Un reembolso dicho en pasado resta, no suma, y la palabra no se come el comercio.
    @Test func reembolsoEnPasadoResta() throws {
        for text in ["Reembolsado Amazon\nMXN 50.00", "Te devolvieron\nAmazon\nMXN 50.00", "Refunded Amazon\n$50.00"] {
            let read = try #require(WalletNotice.parse(text))
            #expect(read.amount.value == -50, "\(text)")
            #expect(read.merchant == "Amazon", "\(text)")
        }
    }

    /// Una cifra dañada en un respaldo no vuelve como otra cifra: el archivo no pasa por entero.
    @Test func cifraDanadaDelRespaldoNoSeLee() {
        for bad in ["1.2.3", "5-3", "-", ".", "--5", "12-", "1.", ".5", "1e5", ""] {
            #expect(BackupNumber.value(bad) == nil, "\(bad)")
        }
        #expect(BackupNumber.value("-1234.56") == Decimal(string: "-1234.56"))
        #expect(BackupNumber.value(BackupNumber.text(Decimal(string: "0.001")!)) == Decimal(string: "0.001"))
        // Lo que se teclea en «Mi dinero» sigue leyendo.
        #expect(MoneyMath.decimal("18.") == 18)
        #expect(MoneyMath.decimal(".5") == Decimal(string: "0.5"))
    }
}
