import CentavoCore
import SwiftUI

/// The sum behind «Hoy puedes gastar», line by line, opened by «ver cuenta ⌄» beside the tabs
/// (`CarouselTabs`; H4, 2026-12-22). What judges the month in one sentence is under the figure
/// (`HeroPhrase`), and the days are the boleto's (`MonthCodeView`).
struct MonthSum: View {
    let pace: BudgetPace
    let isCurrentMonth: Bool
    /// "$4,903": whole money, so the lines add up to the peso.
    let wholeMoney: (Decimal) -> String
    /// What was left out of the budget («No cuenta»), shown under the sum so nothing goes
    /// missing without a word. Zero shows nothing.
    var outside: Decimal = 0

    /// The same rule as the hero, the widgets and Siri: fixed expenses past the budget, charged,
    /// are not «te pasaste» (independent review).
    private var isOver: Bool { pace.isOverspent }
    private var days: Int { isCurrentMonth && !isOver ? min(max(pace.daysLeft, 1), 31) : 0 }

    var body: some View { sum }

    // MARK: Words

    /// This month and within the budget: no line under the rhythm, and the sum opens with the
    /// rhythm's own account, where the month should be by now (L3, 2026-11-08).
    private var showsExpected: Bool { isCurrentMonth && !isOver }

    /// The sum behind «Hoy puedes gastar», like a ticket's lines: what is left of the month,
    /// then the day's amount, what the days before left over or overspent, and today.
    private var sum: some View {
        let sum = pace.sum
        // With «Repartir» the day's block starts from the budget and what went: the first block
        // would say it twice right above it (L3).
        let opensWithBudget = !(showsExpected && days > 0 && pace.fixedOverBudgetShown == nil && pace.mode == .spread)
        return VStack(spacing: Theme.Space.xs) {
            if showsExpected {
                // Where «Vas $665 abajo del ritmo» comes from, then where today's figure does (L3).
                sumHeading("El ritmo")
                sumLine(expectedLabel, wholeMoney(pace.expectedShown))
                sumLine("− Llevas", wholeMoney(pace.spentShown))
                sumLine(gapLabel, wholeMoney(pace.gapShown.magnitude), tint: pace.gapShown < 0 ? Theme.danger : Theme.good)
                Perforation(tear: true)
                sumHeading("Hoy")
            }
            if opensWithBudget {
                sumLine("Presupuesto", wholeMoney(sum.budget))
                sumLine("− Llevas", wholeMoney(sum.spent))
                sumLine(remainingLabel, wholeMoney(sum.remaining.magnitude))
            }
            if days > 0, let excess = pace.fixedOverBudgetShown {
                // Fixed expenses past the budget: nothing to cut into days (second audit).
                Perforation(tear: true)
                sumLine("Presupuesto", wholeMoney(sum.budget))
                // Whole, so the lines subtract to the peso: the fixed ones are the budget plus
                // the excess, rounded up like it (independent review).
                setApartLines(sum.budget + excess, subscriptions: pace.subscriptionsMonth,
                              fixed: "− Fijos del mes", theirs: "− Suscripciones del mes")
                sumLine(fixedExcessLabel(excess), wholeMoney(excess), strong: true)
            } else if days > 0, pace.mode == .spread {
                // «Repartir»: what was left when the day began, shared over the days left.
                if opensWithBudget { Perforation(tear: true) }
                sumLine("Presupuesto", wholeMoney(sum.budget))
                sumLine("− Llevas antes de hoy", wholeMoney(sum.spentBeforeToday))
                if pace.reserved > 0 {
                    setApartLines(pace.reserved, subscriptions: pace.subscriptionsToCome,
                                  fixed: "− Fijos por venir", theirs: "− Suscripciones por venir")
                }
                sumLine("÷ Días que faltan", "\(pace.daysLeft)")
                sumLine("= Para hoy", wholeMoney(sum.forToday))
                if sum.variableToday != 0 {
                    sumLine(todayLabel, wholeMoney(sum.variableToday.magnitude))
                }
                Perforation(tear: true)
                sumLine("= Hoy puedes gastar", wholeMoney(pace.dailyAllowance), strong: true)
            } else if days > 0 {
                Perforation(tear: true)
                if pace.fixedMonth > 0 {
                    sumLine("Presupuesto", wholeMoney(sum.budget))
                    setApartLines(pace.fixedMonth, subscriptions: pace.subscriptionsMonth,
                                  fixed: "− Fijos del mes", theirs: "− Suscripciones del mes")
                }
                sumLine("÷ Días del mes", "\(pace.daysInMonth)")
                sumLine("= Por día", wholeMoney(sum.perDay))
                if pace.countedDays > 1 {
                    // A budget begun after the 1st only has its own days to carry: said with the day.
                    sumLine(carriedLabel, wholeMoney(sum.carriedOver.magnitude))
                }
                if sum.heldBack > 0 {
                    // Its days add up to more than what is left of the month: today gets what is left.
                    sumLine("− Ya no queda en el mes", wholeMoney(sum.heldBack))
                }
                if sum.variableToday != 0 {
                    sumLine(todayLabel, wholeMoney(sum.variableToday.magnitude))
                }
                Perforation(tear: true)
                sumLine(allowanceLabel, wholeMoney(pace.dailyAllowance.magnitude), strong: true)
            }
            if showsExpected, let startText {
                // A budget first set halfway through the month (owner, 2026-11-11): the days
                // before it are not money left over, and the sum says from when it counts.
                Perforation(tear: true)
                Text("Tu presupuesto cuenta desde el \(startText).")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("presupuesto-cuenta-desde")
            }
            if outside != 0 {
                // Not part of the sum: what was spent but doesn't count, said apart.
                Perforation(tear: true)
                sumLine("Fuera del presupuesto", wholeMoney(outside))
                    .accessibilityIdentifier("fuera-del-presupuesto")
            }
        }
        .font(.ticket(.detail))
        // Under the tear line it is the same paper, torn open: no panel, only its dots (P1).
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("la-cuenta")
    }

    /// «14 nov»: the day this month's budget counts from, when it began after the 1st.
    private var startText: String? {
        pace.countsFrom?.formatted(.dateTime.day().month(.abbreviated).locale(Locale.current))
    }

    // The sum's labels that depend on the month, each a whole line for the catalog.

    private var expectedLabel: LocalizedStringResource {
        if pace.isAheadOfPace { return "A hoy deberías llevar" }
        return "A hoy podrías llevar"
    }

    private var gapLabel: LocalizedStringResource {
        if pace.gapShown > 0 { return "= Vas abajo del ritmo" }
        if pace.gapShown < 0 { return "= Vas arriba del ritmo" }
        return "= Vas justo al ritmo"
    }

    private var remainingLabel: LocalizedStringResource {
        if pace.sum.remaining < 0 { return "= Te pasaste" }
        return "= Te quedan"
    }

    private func fixedExcessLabel(_ excess: Decimal) -> LocalizedStringResource {
        if excess > 0 { return pace.subscriptionsMonth > 0 ? "= Pasan por" : "= Tus fijos pasan por" }
        return "= Para los días"
    }

    private var todayLabel: LocalizedStringResource {
        if pace.sum.variableToday > 0 { return "− Gastado hoy" }
        return "+ Devuelto hoy"
    }

    /// What the days before left over or overspent, from the day the budget counts when it
    /// began after the 1st.
    private var carriedLabel: LocalizedStringResource {
        let leftOver = pace.sum.carriedOver >= 0
        if let start = startText {
            if leftOver { return "+ Sobró desde el \(start)" }
            return "− Te pasaste desde el \(start)"
        }
        if leftOver { return "+ Sobró de otros días" }
        return "− Te pasaste otros días"
    }

    private var allowanceLabel: LocalizedStringResource {
        if pace.isOverToday { return "= Hoy te pasaste" }
        return "= Hoy puedes gastar"
    }

    /// What comes off the budget before it is cut into days, each thing by its name (2026-12-24):
    /// with subscriptions, all of it read «Fijos», and who had none did not know what it was.
    @ViewBuilder
    private func setApartLines(_ total: Decimal, subscriptions: Decimal, fixed: LocalizedStringResource,
                               theirs: LocalizedStringResource) -> some View {
        if subscriptions > 0 {
            let parts = BudgetPace.split(total, subscriptions: subscriptions)
            if parts.fixed > 0 { sumLine(fixed, wholeMoney(parts.fixed)) }
            sumLine(theirs, wholeMoney(parts.subscriptions))
        } else {
            sumLine(fixed, wholeMoney(total))
        }
    }

    private func sumLine(_ label: LocalizedStringResource, _ value: String, strong: Bool = false,
                         tint: Color? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(strong ? Theme.brass : Theme.muted)
            Spacer()
            Text(value).foregroundStyle(tint ?? (strong ? Theme.brass : Theme.ink)).monospacedDigit()
        }
        .fontWeight(strong ? .semibold : .regular)
    }

    /// «EL RITMO», «HOY»: the two accounts in the sum, named like the page's block captions.
    private func sumHeading(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .ticketKey(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
