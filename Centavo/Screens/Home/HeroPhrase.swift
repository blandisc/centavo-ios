import CentavoCore
import SwiftUI

/// The sentence under the hero's figure (H1, 2026-12-22): where the figure stands in the month,
/// with the amount in ink and the rest quiet. One for each moment, and always about the budget:
/// «Quedan $5,634 de $8,000 · 11 días»; past today's share, what is left and what a day may
/// spend to make it to the end (E2); past the budget, «Llevas $X de $Y»; in a month that is
/// over, what was left or by how much it went past (E3).
struct HeroPhrase: View {
    let pace: BudgetPace
    let isCurrentMonth: Bool
    /// "$4,903": whole money, as the figure over it.
    let wholeMoney: (Decimal) -> String

    /// A sentence with its amounts between «**», whole for the catalog, and the color they take.
    private typealias Line = (text: AttributedString, tint: Color, id: String)

    private var main: Line? {
        let sum = pace.sum
        let budget = wholeMoney(sum.budget)
        guard isCurrentMonth else { return closed(budget) }
        let days = pace.daysLeft
        if pace.isOverspent {
            let spent = wholeMoney(pace.spentShown)
            if days == 1 {
                return (AttributedString(localized: "Llevas **\(spent)** de \(budget) · último día"), Theme.ink, "llevas")
            }
            return (AttributedString(localized: "Llevas **\(spent)** de \(budget) · \(days) días"), Theme.ink, "llevas")
        }
        // With the fixed expenses taking it all the figure already says so.
        guard !pace.isFixedOverBudget else { return nil }
        let left = wholeMoney(sum.remaining)
        if pace.isOverToday {
            if let each = pace.perDayToClose {
                let daily = wholeMoney(each)
                return (AttributedString(localized: "Te quedan **\(left)** de \(budget). Con **\(daily)** al día llegas a fin de mes."),
                        Theme.ink, "te-quedan")
            }
            return (AttributedString(localized: "Te quedan **\(left)** de \(budget)."), Theme.ink, "te-quedan")
        }
        if days == 1 {
            return (AttributedString(localized: "Quedan **\(left)** de \(budget) · último día"), Theme.ink, "te-quedan")
        }
        return (AttributedString(localized: "Quedan **\(left)** de \(budget) · \(days) días"), Theme.ink, "te-quedan")
    }

    /// A month that is over: what was left of its budget, or by how much it went past.
    private func closed(_ budget: String) -> Line {
        if pace.isOverspent {
            let over = wholeMoney(pace.overspentShown)
            return (AttributedString(localized: "Te pasaste **\(over)** de \(budget)"), Theme.danger, "llevas")
        }
        let left = pace.sum.remaining
        if left > 0 {
            let amount = wholeMoney(left)
            return (AttributedString(localized: "Te sobraron **\(amount)** de \(budget)"), Theme.good, "llevas")
        }
        return (AttributedString(localized: "Tu presupuesto era de **\(budget)**"), Theme.ink, "llevas")
    }

    /// With «Se reparte», how far from where an even month would be by today. With «Se acumula»
    /// the figure already is that gap, so there is none (alternative C).
    private var rhythm: Line? {
        guard isCurrentMonth, !pace.isOverspent, pace.rhythm != nil else { return nil }
        let gap = pace.gapShown
        if gap == 0 { return (AttributedString(localized: "Vas **justo** al ritmo"), Theme.good, "veredicto") }
        if gap > 0 {
            let under = wholeMoney(gap)
            return (AttributedString(localized: "Vas **\(under) abajo** del ritmo"), Theme.good, "veredicto")
        }
        let over = wholeMoney(-gap)
        return (AttributedString(localized: "Vas **\(over) arriba** del ritmo"), Theme.danger, "veredicto")
    }

    var body: some View {
        if let main { sentence(main) }
        if let rhythm { sentence(rhythm) }
    }

    /// Too long for one line, it breaks at the dot: «9» and «días» ended apart with large type.
    private func sentence(_ line: Line) -> some View {
        ViewThatFits(in: .horizontal) {
            said(line, line.text).lineLimit(1)
            said(line, line.text.brokenAtDot())
        }
    }

    private func said(_ line: Line, _ text: AttributedString) -> some View {
        Text(text.strongParts(line.tint))
            .font(.ticket(.callout))
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.identity)
            // A comma, not the drawn «·», as in every other sentence VoiceOver reads.
            .accessibilityLabel(String(line.text.characters).replacingOccurrences(of: " · ", with: ", "))
            .accessibilityIdentifier(line.id)
    }
}

extension AttributedString {
    /// «a · b» in two lines, without the dot.
    func brokenAtDot() -> AttributedString {
        var result = self
        while let dot = result.range(of: " · ") {
            result.replaceSubrange(dot, with: AttributedString("\n"))
        }
        return result
    }

    /// The app's name never breaks between two lines.
    func keepingNameWhole() -> AttributedString {
        var result = self
        while let name = result.range(of: "Al día") {
            result.replaceSubrange(name, with: AttributedString("Al\u{00A0}día"))
        }
        return result
    }

    /// A sentence in grey, and its «**» parts in `tint` and a step stronger.
    func strongParts(_ tint: Color = Theme.ink) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            let marked = run.inlinePresentationIntent?.contains(.stronglyEmphasized) ?? false
            var piece = AttributedString(self[run.range])
            piece.inlinePresentationIntent = nil
            piece.foregroundColor = marked ? tint : Theme.muted
            result.append(piece)
        }
        return result
    }
}
