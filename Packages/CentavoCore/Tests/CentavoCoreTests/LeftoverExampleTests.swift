@testable import CentavoCore
import Foundation
import Testing

@Suite("El ejemplo de acumular y repartir, con tu cifra")
struct LeftoverExampleTests {
    @Test("Se acumula: lo que sobra hoy pasa completo a mañana y a nadie más")
    func carry() {
        let example = LeftoverExample(perDay: 258, daysAfter: 10, mode: .carry)
        #expect(example.left == 77)
        #expect(example.spent == 181)
        #expect(example.allowance(after: 1) == 335)
        #expect(example.allowance(after: 2) == 258)
    }

    @Test("Se reparte: lo que sobra se divide entre los días que quedan, en pesos enteros")
    func spread() {
        let example = LeftoverExample(perDay: 258, daysAfter: 10, mode: .spread)
        #expect(example.each == 7)
        #expect(example.left == 70)
        #expect(example.allowance(after: 1) == 265)
        #expect(example.allowance(after: 10) == 265)
        #expect(example.allowance(after: 11) == 258)
    }

    @Test("Siempre suma justo, sin pasarse del día", arguments: [0, 7, 12, 80, 258, 4_000], [0, 1, 3, 30])
    func exact(perDay: Int, daysAfter: Int) {
        for mode in [AllowanceMode.carry, .spread] {
            let example = LeftoverExample(perDay: Decimal(perDay), daysAfter: daysAfter, mode: mode)
            #expect(example.each * Decimal(example.days) == example.left)
            #expect(example.left > 0 && example.left < example.perDay)
            #expect(example.each >= 1)
        }
    }
}
