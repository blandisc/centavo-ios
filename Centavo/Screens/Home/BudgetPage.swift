import CentavoCore
import SwiftUI

/// What goes under the boleto and the calendar: with no budget, the invitation to set one (or
/// why a month that is over has none); then «En qué se va» and the month's note.
struct BudgetPage: View {
    let spent: MoneyTotal
    let pace: BudgetPace?
    /// A month that is over has no "today", and its money already went.
    let isCurrentMonth: Bool
    /// Where the month's money went, biggest first. Empty when nothing is filed.
    var shares: [CategoryShare] = []
    /// What came back this month, which `shares` leave out (`CategoryShare.returned`).
    var returned: Decimal = 0
    /// One thing worth knowing about the month (see `MonthNote`), this month only.
    var note: String?
    /// «Lista», «Mosaico» or «Mínima». Handed down and not read here, so choosing another moves
    /// this and the list under it in the same animation.
    var style: WhereItGoesStyle = .bar
    /// The category whose expenses the list shows, if one was tapped in the mosaic.
    var selectedCategory: CategoryShare?
    var onSelectCategory: (CategoryShare?) -> Void = { _ in }
    let onSetBudget: () -> Void
    /// «En qué se va» shows every category («2 más ⌄»).
    @Binding var showsAll: Bool
    /// The month shown: another one brings its own categories at once.
    let month: Date

    @ScaledMetric(relativeTo: .body) private var scaledBarHeight: CGFloat = Theme.Size.budgetBar
    /// Today's budget: a month that is over and had none doesn't invite to set one that exists.
    @AppStorage(BudgetStore.key) private var storedBudget = ""

    /// Grows a little with the text, but a bar the size of the screen helps nobody.
    private var barHeight: CGFloat { min(scaledBarHeight, Theme.Size.budgetBarMaxHeight) }

    private func money(_ amount: Decimal) -> String {
        formatMoney(amount, isoCode: spent.isoCode, label: spent.label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxl) {
            if pace == nil {
                if !isCurrentMonth, BudgetStore.amount(from: storedBudget) != nil {
                    noBudgetThen
                } else {
                    invitation
                }
            }
            if !shares.isEmpty, style != .hidden {
                whereItGoes
                    .movesAsOne()
                    .transition(.opacity)
            }
            if let note {
                noteLine(note)
                    // «3 más» keeps air under its words, so the note stood 37 pt away and 22 from
                    // the list: the same distance on both sides (2026-12-24).
                    .padding(.top, shares.isEmpty || style == .hidden ? Theme.Space.none : -Theme.Space.s)
                    .padding(.bottom, Theme.Space.xxs)
                    .movesAsOne()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Note

    /// «Nota · Comida va 40 % arriba de lo normal…», the last line of the ticket.
    private func noteLine(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text("Nota").ticketKey()
            Text(text)
                .font(.ticket(.detail))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nota-del-mes")
    }

    // MARK: Where it goes

    private var whereItGoes: some View {
        WhereItGoes(shares: shares, style: style, isCurrentMonth: isCurrentMonth, money: money,
                    returned: returned, selected: selectedCategory, onSelect: onSelectCategory, showsAll: $showsAll,
                    month: month)
    }

    // MARK: Without a budget

    /// A month that closed with no budget (it was set later, or had been taken off): nothing to
    /// judge it with, so only its total, and why (`BudgetHistory`, 2026-11-11).
    private var noBudgetThen: some View {
        Text("Este mes no tenías presupuesto.")
            .font(.ticket(.detail))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("sin-presupuesto-ese-mes")
    }

    private var invitation: some View {
        Button(action: onSetBudget) {
            VStack(spacing: Theme.Space.xs) {
                Text("Fijar presupuesto")
                    .font(.ticket(.footnoteStrong))
                    .foregroundStyle(Theme.brass)
                Text("Para ver cuánto te queda")
                    .font(.ticket(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: barHeight)
            .ticketOutline(.emphasis)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("fijar-presupuesto")
    }
}
