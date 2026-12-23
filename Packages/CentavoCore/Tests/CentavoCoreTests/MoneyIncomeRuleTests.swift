@testable import CentavoCore
import Foundation
import Testing

@Suite("Editar un ingreso de «Mi dinero»")
struct MoneyIncomeRuleTests {
    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    @Test("Un aumento en otro mes empieza otra versión; en el mismo mes se corrige")
    func versions() {
        let since = day(2026, 9, 1)
        #expect(MoneyIncomeRule.startsNewVersion(oldAmount: 30000, oldCurrency: "MXN", since: since,
                                                 newAmount: 32000, newCurrency: "MXN", now: day(2026, 11, 2), calendar: calendar))
        #expect(!MoneyIncomeRule.startsNewVersion(oldAmount: 30000, oldCurrency: "MXN", since: day(2026, 11, 1),
                                                  newAmount: 32000, newCurrency: "MXN", now: day(2026, 11, 2), calendar: calendar))
        #expect(!MoneyIncomeRule.startsNewVersion(oldAmount: 30000, oldCurrency: "MXN", since: since,
                                                  newAmount: 30000, newCurrency: "MXN", now: day(2026, 11, 2), calendar: calendar))
        #expect(MoneyIncomeRule.startsNewVersion(oldAmount: 30000, oldCurrency: "MXN", since: since,
                                                 newAmount: 30000, newCurrency: "USD", now: day(2026, 11, 2), calendar: calendar))
    }
}
