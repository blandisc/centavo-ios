import CentavoCore
import Foundation

/// What VoiceOver reads for the month's budget, sentence by sentence: on screen it is spread
/// between the figure, its sentence and the boleto.
struct SpokenBudget {
    let spent: MoneyTotal
    let isCurrentMonth: Bool
    var outside: Decimal = 0

    /// Money VoiceOver says: the screen's own in Spanish; in English with the currency's name,
    /// since «$» alone is read «dollars» (2026-11-19).
    private func said(_ amount: Decimal) -> String {
        spokenMoney(amount, isoCode: spent.isoCode, label: spent.label)
    }

    /// Whole money, said.
    private func saidWhole(_ amount: Decimal) -> String {
        guard let isoCode = spent.isoCode else {
            return spent.label + amount.formatted(.number.precision(.fractionLength(0)))
        }
        return spokenWholeMoney(amount, isoCode: isoCode)
    }

    /// What VoiceOver reads for the ticket, sentence by sentence (one expression was too much
    /// for the compiler). Each sentence is whole, for the catalog.
    func text(_ pace: BudgetPace, isOver: Bool) -> String {
        // A month where more came back than went out is 0 %, not "-5 %".
        let share = max(0, NSDecimalNumber(decimal: pace.spent / pace.budget).doubleValue)
        let remainingText = said(pace.remaining.magnitude)
        let budgetText = said(pace.budget)
        let spentText = said(pace.spent)
        let shareText = share.formatted(.percent.precision(.fractionLength(0)))
        var parts = [String(localized: "Presupuesto de \(budgetText). Has gastado \(spentText), el \(shareText).")]
        if isOver {
            let over = saidWhole(pace.overspentShown)
            parts.append(String(localized: "Te pasaste por \(over)."))
        } else if pace.remaining >= 0 {
            // Fixed expenses past the budget, charged: below zero without overspending; the
            // fixed sentence below says it.
            if isCurrentMonth {
                parts.append(String(localized: "Te quedan \(remainingText)."))
            } else {
                parts.append(String(localized: "Te quedaron \(remainingText)."))
            }
        }
        if isCurrentMonth {
            parts.append(contentsOf: spokenToday(pace, isOver: isOver))
        }
        if outside != 0 {
            let outsideText = said(outside)
            parts.append(String(localized: "Fuera del presupuesto, \(outsideText)."))
        }
        return parts.joined(separator: " ")
    }

    /// The sentences only this month has: the pace, what is set apart, and today.
    private func spokenToday(_ pace: BudgetPace, isOver: Bool) -> [String] {
        var parts: [String] = []
        let expected = saidWhole(pace.expectedShown)
        if pace.isAheadOfPace {
            parts.append(String(localized: "A hoy deberías llevar \(expected)."))
        } else {
            parts.append(String(localized: "A hoy podrías llevar \(expected)."))
        }
        if pace.reserved > 0 {
            let reserved = said(pace.reserved)
            switch pace.setApartFor {
            case .fixed: parts.append(String(localized: "Se apartan \(reserved) de gastos fijos por venir."))
            case .subscriptions: parts.append(String(localized: "Ya se apartaron \(reserved) para suscripciones."))
            case .both: parts.append(String(localized: "Ya se apartaron \(reserved) para fijos y suscripciones."))
            }
        }
        if let start = pace.countsFrom {
            let day = start.formatted(.dateTime.day().month(.wide).locale(Locale.current))
            parts.append(String(localized: "Tu presupuesto cuenta desde el \(day)."))
        }
        if pace.rhythm != nil, case let rhythm = pace.gapShown, rhythm != 0 {
            let gap = saidWhole(rhythm.magnitude)
            if rhythm > 0 {
                parts.append(String(localized: "Vas \(gap) abajo del ritmo."))
            } else {
                parts.append(String(localized: "Vas \(gap) arriba del ritmo."))
            }
        }
        if !isOver, let excess = pace.fixedOverBudgetShown {
            if excess > 0 {
                let excessText = saidWhole(excess)
                parts.append(pace.subscriptionsMonth > 0
                    ? String(localized: "Tus fijos y suscripciones pasan el presupuesto por \(excessText).")
                    : String(localized: "Tus fijos pasan el presupuesto por \(excessText)."))
            } else {
                parts.append(pace.subscriptionsMonth > 0
                    ? String(localized: "Tus fijos y suscripciones se llevan todo el presupuesto.")
                    : String(localized: "Tus fijos se llevan todo el presupuesto."))
            }
        } else if !isOver {
            if pace.isOverToday {
                let over = saidWhole(pace.dailyAllowance.magnitude)
                parts.append(String(localized: "Hoy te pasaste por \(over)."))
            } else {
                let allowance = saidWhole(pace.dailyAllowance)
                parts.append(String(localized: "Hoy puedes gastar \(allowance)."))
            }
        }
        return parts
    }
}
