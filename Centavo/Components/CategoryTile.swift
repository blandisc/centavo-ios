import SwiftUI

/// A category or a way of paying as a small tile: its icon in its own color over its name.
/// The same tile in the expense sheet (pick one) and in «Pagos y categorías» (manage them).
///
/// - `selected` rings it in brass over a wash of its own color, which it keeps (G3, 2026-12-22:
///   filled in brass, the chosen one lost the color it is known by).
/// - `isAction` («Nueva», «Agregar») is outlined with the ticket's dashes, in brass.
/// - `badge` marks a corner (★ the default card, a crossed eye a hidden category); `dimmed`
///   fades a hidden one.
/// - `twoLines` lets a name of two words wrap («American / Express»); every tile in a grid
///   keeps the same height either way.
struct CategoryTile: View {
    let name: String
    let icon: String
    var color: Color = Theme.brass
    var selected = false
    var isAction = false
    var badge: String?
    var dimmed = false
    var twoLines = false
    /// A line under the name: what went there this month (C1, 2026-12-22).
    var detail: String?

    /// A literal name («Nueva»): looked up in the catalog.
    init(name: LocalizedStringResource, icon: String, color: Color = Theme.brass, selected: Bool = false,
         isAction: Bool = false, badge: String? = nil, dimmed: Bool = false, twoLines: Bool = false) {
        self.init(name: String(localized: name), icon: icon, color: color, selected: selected,
                  isAction: isAction, badge: badge, dimmed: dimmed, twoLines: twoLines)
    }

    /// A name made at run time (the person's category or card), shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(name: S, icon: String, color: Color = Theme.brass, selected: Bool = false,
                            isAction: Bool = false, badge: String? = nil, dimmed: Bool = false,
                            twoLines: Bool = false, detail: String? = nil) {
        self.name = String(name)
        self.icon = icon
        self.color = color
        self.selected = selected
        self.isAction = isAction
        self.badge = badge
        self.dimmed = dimmed
        self.twoLines = twoLines
        self.detail = detail
    }

    @ScaledMetric(relativeTo: .body) private var symbolBox = Theme.Size.categorySymbol
    @ScaledMetric(relativeTo: .body) private var tallHeight = Theme.Size.catalogTileHeight
    @ScaledMetric(relativeTo: .body) private var shortHeight = Theme.Size.categoryTile

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The mark changes at once (owner, 2026-12-10): a fade left the old name fading
    /// out dark-on-grey while the new one was still filling in, and the choice felt late.
    /// The light tap in the sheet says it took.
    private var lit: Bool { selected }

    private var symbolColor: Color { isAction ? Theme.brass : color }
    private var nameColor: Color { isAction ? Theme.brass : Theme.ink }
    private var nameStyle: TicketStyle { lit ? .label : .detail }

    private var symbol: some View {
        Image(systemName: icon)
            .font(Theme.Symbol.regular)
            .foregroundStyle(symbolColor)
            .frame(height: symbolBox)
            .accessibilityHidden(true)
    }

    private func detailText(_ detail: String) -> some View {
        Text(detail)
            .font(.ticket(.micro))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(Theme.MinimumScale.figure)
    }

    /// Icon over the name, the size of a square in the grid.
    private var stacked: some View {
        VStack(spacing: Theme.Space.xs) {
            symbol
            // One word stays on one line and shrinks a little rather than break («Suscripcione/s»).
            Text(name)
                .font(.ticket(nameStyle))
                .foregroundStyle(nameColor)
                .multilineTextAlignment(.center)
                .lineLimit(twoLines && detail == nil && name.contains(" ") ? 2 : 1)
                .minimumScaleFactor(Theme.MinimumScale.figure)
                // A name that shrinks keeps its line's height, so the amounts under a row of
                // tiles stay level.
                .background { Text(verbatim: " ").font(.ticket(nameStyle)).hidden() }
            if let detail { detailText(detail) }
        }
    }

    /// With accessibility sizes, one tile per row: the icon beside the whole name, which wraps
    /// instead of shrinking (2026-11-18: «Transporte» was cut to «Transp…»).
    private var wide: some View {
        HStack(spacing: Theme.Space.m) {
            symbol
                .frame(minWidth: symbolBox)
            Text(name)
                .font(.ticket(nameStyle))
                .foregroundStyle(nameColor)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let detail { detailText(detail) }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    var body: some View {
        let height = twoLines ? tallHeight : shortHeight
        let large = typeSize.isAccessibilitySize
        Group {
            if large { wide } else { stacked }
        }
        .padding(.horizontal, large ? Theme.Space.m : Theme.Space.xs)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: large ? nil : height)
        // On the paper itself, one plane (S4, 2026-12-22): it was a box inside a card.
        .background(lit ? color.opacity(Theme.Opacity.tagFill) : Color.clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .background(isAction ? Color.clear : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay {
            if lit {
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(Theme.brass, lineWidth: Theme.Stroke.strong)
            } else if isAction {
                TicketOutline()
            }
        }
        .overlay(alignment: .topTrailing) {
            if let badge {
                Image(systemName: badge)
                    .font(.ticket(.micro))
                    .foregroundStyle(badge == "star.fill" ? Theme.brass : Theme.faint)
                    .padding(Theme.Space.xs)
                    .accessibilityHidden(true)
            }
        }
        .opacity(dimmed ? Theme.Opacity.unselected : Theme.Opacity.visible)
        .contentShape(Rectangle())
    }
}

extension CategoryTile {
    /// The grid the tiles go in, in the expense sheet and in «Pagos y categorías»: squares
    /// side by side, or one per row with accessibility sizes, where a name needs the width.
    static func columns(for typeSize: DynamicTypeSize) -> [GridItem] {
        typeSize.isAccessibilitySize
            ? [GridItem(.flexible(), spacing: Theme.Space.s)]
            : [GridItem(.adaptive(minimum: Theme.Size.categoryGridMinimum), spacing: Theme.Space.s)]
    }
}

#Preview("Mosaicos") {
    HStack(spacing: Theme.Space.s) {
        CategoryTile(name: "Despensa", icon: "cart", color: Theme.categories[0])
        CategoryTile(name: "Comida", icon: "fork.knife", color: Theme.categories[1], selected: true)
        CategoryTile(name: "Nueva", icon: "plus", isAction: true)
    }
    .padding(Theme.Space.screen)
    .ticketPreview()
}
