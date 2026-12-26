import CentavoCore
import SwiftUI

/// The main screen's view, chosen in the «Más» menu, under «Vista» (2026-10-30): «En qué se va»
/// as a list or a mosaic under the boleto, or the minimal one, with the boleto alone. The
/// calendar is a swipe away in all three.
enum WhereItGoesStyle: String, CaseIterable, Identifiable {
    /// «Lista»: one bar split by category, with a line per category under it.
    case bar
    /// One block per category, as big as what was spent there; tapping one filters the list.
    case mosaic
    /// «Mínima»: the carousel without «En qué se va». The raw value is the old «No mostrar».
    case hidden

    static let key = "whereItGoesStyle"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bar: String(localized: "Lista")
        case .mosaic: String(localized: "Mosaico")
        case .hidden: String(localized: "Mínima")
        }
    }

    var icon: String {
        switch self {
        case .bar: "chart.bar.doc.horizontal"
        case .mosaic: "square.grid.2x2"
        case .hidden: "minus"
        }
    }
}

/// Where the month's money went, in the primary currency: each category in its own color
/// with its own icon, biggest first; past four, the rest go together in grey as «Otras».
struct WhereItGoes: View {
    let shares: [CategoryShare]
    var style: WhereItGoesStyle = .bar
    /// A month that is over: «En qué se fue».
    var isCurrentMonth = true
    let money: (Decimal) -> String
    /// What came back this month (`CategoryShare.returned`): the shares leave it out, so the
    /// figure on top, the same as «Llevas», is the lines minus this.
    var returned: Decimal = 0
    /// The category whose expenses the list shows, if one was tapped.
    var selected: CategoryShare?
    var onSelect: (CategoryShare?) -> Void = { _ in }
    /// Every category, not only the three biggest («2 más ⌄»).
    @Binding var showsAll: Bool
    let month: Date

    @AppStorage(UserCatalog.categoriesKey) private var storedCategories = ""
    @AppStorage(UserCatalog.categoryColorsKey) private var storedColors = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var returnedLine: CGFloat = Theme.Size.shareReturnedLine

    private var total: Decimal { shares.reduce(0) { $0 + $1.amount } - returned }

    private var title: String {
        if isCurrentMonth { return String(localized: "En qué se va") }
        return String(localized: "En qué se fue")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Side by side the total got cut («$2,3…»): the title goes above it.
                    VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                        Text(title)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(money(total))
                            .monospacedDigit()
                            // Letter spacing trails the last digit too: give it back, so the
                            // figure ends on the bar's edge.
                            .padding(.trailing, -Theme.Tracking.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(Theme.MinimumScale.figure)
                    }
                } else {
                    HStack {
                        Text(title)
                            .lineLimit(1)
                            .layoutPriority(1)
                        Spacer(minLength: Theme.Space.s)
                        // Shrinks with large text rather than breaking «$2,366.00» in two.
                        Text(money(total))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(Theme.MinimumScale.figure)
                    }
                }
            }
            // Quiet, its total too (H10, 2026-12-22): the categories' amounts lead.
            .ticketCaption()
            .accessibilityElement(children: .combine)
            switch style {
            case .bar:
                ShareBarChart(lines: lines, money: money, selected: selected, onSelect: onSelect, showsAll: $showsAll,
                              month: month)
            case .mosaic:
                ShareMosaicChart(lines: lines, money: money, selected: selected, onSelect: onSelect)
                    .id(month)
                    .transition(.identity)
            case .hidden:
                EmptyView()
            }
            if returned > 0 {
                HStack {
                    Text("Menos devoluciones")
                    Spacer(minLength: Theme.Space.s)
                    Text("−" + money(returned))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(Theme.MinimumScale.figure)
                }
                .font(.ticket(.detail))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: returnedLine)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("en-que-se-va-devoluciones")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("en-que-se-va")
    }

    private var lines: [CategoryLine] {
        let custom = UserCatalog.decode(storedCategories)
        let colors = CatalogColors(categories: storedColors, sources: "")
        return shares.map { share in
            CategoryLine(
                share: share,
                name: Self.name(of: share),
                key: share.isRest ? "Otras" : share.category ?? "Sin categoría",
                icon: share.isRest ? "ellipsis"
                    : share.category.map { CategoryStyle.icon(for: $0, custom: custom) } ?? "questionmark",
                // Each category keeps its own color all month and every month; «Otras» and
                // what has no category are grey.
                color: share.isRest ? Theme.categoryRest
                    : share.category.map(colors.category) ?? Theme.categoryRest
            )
        }
    }

    /// The name drawn: the category's own (the person's words, or the app's own translated), or «Otras», «Sin categoría».
    private static func name(of share: CategoryShare) -> String {
        if share.isRest { return String(localized: "Otras") }
        // The app's own names in the iPhone's language; stored in Spanish (2026-11-18).
        return share.category.map { CategoryStyle.shown($0) } ?? String(localized: "Sin categoría")
    }
}

/// One category as drawn: its name, icon and color.
private struct CategoryLine: Identifiable {
    let share: CategoryShare
    let name: String
    /// The name as stored, in Spanish for «Otras» and «Sin categoría» in every language: the
    /// tests find each part by it (`parte-…`).
    let key: String
    let icon: String
    let color: Color
    var id: String { key }

    var percent: String { share.share.formatted(.percent.precision(.fractionLength(0))) }
    /// Text on a block of this color: dark on the bright ones, light on the grey.
    var textColor: Color { share.isRest ? Theme.ink : Theme.onBrass }

    func spoken(_ money: (Decimal) -> String) -> String {
        let amount = money(share.amount)
        let shownPercent = percent
        if share.isRest {
            let count = share.restCount
            return String(localized: "Otras \(count) categorías: \(amount), \(shownPercent) de lo gastado")
        }
        let shownName = name
        return String(localized: "\(shownName): \(amount), \(shownPercent) de lo gastado")
    }
}

// MARK: - Bar

/// The month as one bar, a piece per category as wide as its share, and a line per
/// category under it: its icon in its color, the amount and the share.
private struct ShareBarChart: View {
    let lines: [CategoryLine]
    let money: (Decimal) -> String
    /// Tapping a line shows only its expenses in the list, as a block of the mosaic does.
    let selected: CategoryShare?
    let onSelect: (CategoryShare?) -> Void

    private func isSelected(_ line: CategoryLine) -> Bool {
        selected.map { line.share.isSameLine(as: $0) } ?? false
    }

    /// What a tap on the line does, for VoiceOver, as the mosaic says it (2026-11-18): picked,
    /// a tap shows the whole month again; it said «Muestra solo sus gastos» all the same.
    private func hint(_ line: CategoryLine) -> String {
        if isSelected(line) { return String(localized: "Muestra todo el mes") }
        return String(localized: "Muestra solo sus gastos")
    }

    @ScaledMetric(relativeTo: .footnote) private var barHeight: CGFloat = Theme.Size.shareBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Every category, not only the three biggest (H2, 2026-12-22).
    @Binding var showsAll: Bool
    let month: Date
    @ScaledMetric(relativeTo: .footnote) private var rowHeight: CGFloat = Theme.Size.shareRow
    /// Where each line is, to give a touch to the nearest one.
    @State private var lineFrames: [String: CGRect] = [:]

    private nonisolated static let linesSpace = "lineas-en-que-se-va"

    /// The three biggest, unless the person asked for all or picked one of the others. Four are
    /// shown whole: «1 más» would take the line it hides.
    private var folds: Bool { lines.count > Theme.Size.shareFirstLines + 1 }
    private var shownLines: [CategoryLine] {
        guard folds, !showsAll else { return lines }
        let first = Array(lines.prefix(Theme.Size.shareFirstLines))
        guard selected != nil, !first.contains(where: isSelected) else { return first }
        return lines
    }
    /// How many categories «2 más ⌄» brings: «Otras» counts for those it gathers.
    private var hiddenCount: Int {
        lines.dropFirst(Theme.Size.shareFirstLines).reduce(0) { $0 + ($1.share.isRest ? $1.share.restCount : 1) }
    }

    private var foldButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : showsAll ? Theme.Motion.foldAway : Theme.Motion.fold) { showsAll.toggle() }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                // One text that changes at once: two fading into each other read as a blur.
                let count = hiddenCount
                Text(showsAll ? String(localized: "Ver menos") : String(localized: "\(count) más"))
                    .contentTransition(.identity)
                Image(systemName: "chevron.down") // ds-allow: parte de «2 más ⌄»
                    .imageScale(.small)
                    .rotationEffect(.degrees(showsAll ? 180 : 0))
                    .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: showsAll)
                    .movesAsOne()
                    .accessibilityHidden(true)
            }
            // The words change width at once, and the arrow goes with them: only its turn is slow.
            .transaction(value: showsAll) { $0.animation = nil }
            .font(.ticket(.footnote))
            .foregroundStyle(Theme.brass)
            .frame(minHeight: Theme.Size.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // As tall as a line; the rest of its 44 pt overlaps the air around it.
        .padding(.vertical, -edgeReach)
        .accessibilityLabel(showsAll ? String(localized: "Ver menos categorías") : String(localized: "Ver \(hiddenCount) categorías más"))
        .accessibilityIdentifier("en-que-se-va-mas")
    }

    /// Drawn at 29 pt, touched at 44 (owner, X4-B, 2026-11-20): the lines sit flush, so the
    /// first reaches up and the last down by the rest of 44, and a touch anywhere in between goes
    /// to the line it is on or nearest to. One line never takes another's touch.
    private var edgeReach: CGFloat { max(Theme.Size.tapTarget - rowHeight, Theme.Space.none) / 2 }

    private var lineList: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            ForEach(shownLines) { line in
                ShareBarLine(line: line, amount: money(line.share.amount))
                    .opacity(selected == nil || isSelected(line) ? Theme.Opacity.visible : Theme.Opacity.unselected)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.linesSpace)) } action: {
                        lineFrames[line.key] = $0
                    }
                    .accessibilityLabel(line.spoken(money))
                    .accessibilityAddTraits(isSelected(line) ? [.isButton, .isSelected] : .isButton)
                    .accessibilityHint(hint(line))
                    .accessibilityAction { tap(line) }
                    .movesAsOne()
                    .transition(.unfold)
            }
        }
        .coordinateSpace(.named(Self.linesSpace))
        .contentShape(Rectangle().inset(by: -edgeReach))
        .onTapGesture(coordinateSpace: .named(Self.linesSpace)) { point in
            if let line = nearestLine(to: point.y) { tap(line) }
        }
    }

    private func tap(_ line: CategoryLine) {
        let wasSelected = isSelected(line)
        Theme.Motion.instantly { onSelect(wasSelected ? nil : line.share) }
    }

    /// The line under `y`, or the closest one: above the first and below the last too.
    private func nearestLine(to y: CGFloat) -> CategoryLine? {
        shownLines.min { distance(from: y, to: $0) < distance(from: y, to: $1) }
    }

    private func distance(from y: CGFloat, to line: CategoryLine) -> CGFloat {
        guard let frame = lineFrames[line.key] else { return .infinity }
        if y < frame.minY { return frame.minY - y }
        if y > frame.maxY { return y - frame.maxY }
        return .zero
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            GeometryReader { proxy in
                let gap: CGFloat = Theme.Space.xxxs
                let usable = max(proxy.size.width - gap * CGFloat(max(lines.count - 1, 0)), 0)
                HStack(spacing: gap) {
                    ForEach(lines) { line in
                        // A sliver still shows: 1 % of the month is still somewhere.
                        Rectangle().fill(line.color).frame(width: max(usable * line.share.share, Theme.Size.minimumBarWidth))
                    }
                }
                .frame(width: proxy.size.width, alignment: .leading)
                .clipShape(Capsule())
                // Another month: with the figure and the boleto, on their clock.
                .animation(Theme.Motion.animation(Theme.Motion.month, reduceMotion: reduceMotion), value: lines.map(\.share.share))
            }
            .frame(height: barHeight)
            .accessibilityHidden(true)

            lineList
                // Another month's categories take the place of these at once: fading, the names
                // of the two months were read one over the other (2026-12-23).
                .id(month)
                .transition(.identity)
            if folds, showsAll || shownLines.count < lines.count { foldButton.movesAsOne() }
        }
    }
}

/// A category under the bar: its icon in its color, the name as it is written with its share
/// quiet beside it, and the amount, which leads (H10, 2026-12-22; the share stays, small, at the
/// owner's request).
/// With accessibility text sizes the name goes on its own line and the amount under it,
/// whole: side by side the names disappeared and the amounts were cut («$2,3…»).
private struct ShareBarLine: View {
    let line: CategoryLine
    let amount: String

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var iconWidth: CGFloat = Theme.Size.shareIconColumn
    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = Theme.Size.glyph
    @ScaledMetric(relativeTo: .footnote) private var rowHeight: CGFloat = Theme.Size.shareRow

    private var icon: some View {
        Image(systemName: line.icon)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(line.color)
            // Narrow glyphs (a bolt, a glass) would sit centered in the square.
            .frame(width: iconSize, height: iconSize, alignment: .leading)
            // Flush with the margin, like every other line (centered, they
            // started anywhere from 27 to 30 pt).
            .frame(width: iconWidth, alignment: .leading)
    }

    private var name: some View {
        Text(line.name)
            .foregroundStyle(line.share.category == nil && !line.share.isRest ? Theme.muted : Theme.ink)
    }

    private var amountText: some View {
        Text(amount)
            .foregroundStyle(Theme.ink)
            .monospacedDigit()
            .lineLimit(1)
    }

    private var percent: some View {
        Text(line.percent)
            .font(.ticket(.micro))
            .foregroundStyle(Theme.muted)
            .monospacedDigit()
            .lineLimit(1)
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                    HStack(spacing: Theme.Space.s) {
                        icon
                        name.fixedSize(horizontal: false, vertical: true)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Space.s) {
                            amountText.fixedSize()
                            Spacer(minLength: Theme.Space.s)
                            percent
                        }
                        VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                            amountText.minimumScaleFactor(Theme.MinimumScale.figure)
                            percent
                        }
                    }
                }
                .padding(.vertical, Theme.Space.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: Theme.Space.s) {
                    icon
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        name.lineLimit(2)
                        percent.fixedSize()
                    }
                    Spacer(minLength: Theme.Space.s)
                    amountText.layoutPriority(1)
                }
            }
        }
        .font(.ticket(.body))
        // A line of 16 pt read as a target too small for the accessibility audit. Drawn at 29;
        // the touch is the chart's, 44 (`ShareBarChart.lineList`, X4-B).
        .frame(minHeight: rowHeight)
        // Its whole 29 is the line, not only its text: without it the accessibility audit read a
        // target of 16 (CI, 2026-11-20). The chart still takes the touch (`lineList`).
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("parte-\(line.key)")
    }
}

// MARK: - Mosaic

/// One block per category, as big as what was spent there, with its icon and as much of
/// its name and amount as fits. Tapping a block shows its expenses in the list.
private struct ShareMosaicChart: View {
    let lines: [CategoryLine]
    let money: (Decimal) -> String
    let selected: CategoryShare?
    let onSelect: (CategoryShare?) -> Void

    @ScaledMetric(relativeTo: .footnote) private var scaledHeight: CGFloat = Theme.Size.shareChartHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Grows a little with the text, but stays a part of the screen.
    private var height: CGFloat { min(scaledHeight, Theme.Size.shareChartMaxHeight) }

    private func isSelected(_ line: CategoryLine) -> Bool {
        selected.map { line.share.isSameLine(as: $0) } ?? false
    }

    private func toggle(_ line: CategoryLine) {
        let wasSelected = isSelected(line)
        // The list under the chart changes at once; only the blocks' ring and dimming ease.
        Theme.Motion.instantly { onSelect(wasSelected ? nil : line.share) }
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            // With the largest text no name or amount fits in a block sized by its share (they
            // were cut or left only the icon): one full-width block per category, biggest
            // first, as tall as its text, in the same colors and still a filter.
            VStack(spacing: Theme.Space.xxs) {
                ForEach(lines) { line in
                    Button { toggle(line) } label: {
                        MosaicStackedTile(line: line, amount: money(line.share.amount))
                    }
                    .buttonStyle(.plain)
                    .modifier(MosaicTileDress(line: line, isSelected: isSelected(line),
                                              anySelected: selected != nil, money: money,
                                              onToggle: { toggle(line) }))
                }
            }
        } else {
            tiled
        }
    }

    private var tiled: some View {
        GeometryReader { proxy in
            // Laid out 3 pt wider and taller, then pulled back by the half gap: the outer blocks
            // touch the margins (they sat 1.5 pt inside, measured) and the gaps stay 3 pt.
            let tiles = ShareMosaic.layout(lines.map(\.share.share), width: proxy.size.width + Theme.Size.mosaicGap,
                                           height: proxy.size.height + Theme.Size.mosaicGap)
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(lines, tiles)), id: \.0.id) { line, tile in
                    Button { toggle(line) } label: {
                        MosaicTile(line: line, amount: money(line.share.amount))
                    }
                    .buttonStyle(.plain)
                    .frame(width: tile.width - Theme.Size.mosaicGap, height: tile.height - Theme.Size.mosaicGap)
                    .modifier(MosaicTileDress(line: line, isSelected: isSelected(line),
                                              anySelected: selected != nil, money: money,
                                              onToggle: { toggle(line) }))
                    .offset(x: tile.x, y: tile.y)
                }
            }
        }
        .frame(height: height)
    }
}

/// A mosaic block's color, selection ring, dimming and what VoiceOver says: the same tiled
/// or stacked.
private struct MosaicTileDress: ViewModifier {
    let line: CategoryLine
    let isSelected: Bool
    let anySelected: Bool
    let money: (Decimal) -> String
    let onToggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What a tap on the block does, for VoiceOver.
    private var hint: String {
        if isSelected { return String(localized: "Muestra todo el mes") }
        return String(localized: "Muestra sus gastos")
    }

    func body(content: Content) -> some View {
        content
            .background(line.color, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong)
                }
            }
            // Pressed and held, a block shows all of it: its name in full, its amount and its share,
            // which the block may have had no room for.
            .contextMenu {
                if isSelected {
                    Button("Quitar filtro", systemImage: "xmark", action: onToggle)
                } else {
                    Button("Ver sus gastos", systemImage: "list.bullet", action: onToggle)
                }
            } preview: {
                MosaicDetail(line: line, amount: money(line.share.amount))
            }
            .opacity(!anySelected || isSelected ? Theme.Opacity.visible : Theme.Opacity.unselected)
            .animation(Theme.Motion.animation(Theme.Motion.select, reduceMotion: reduceMotion),
                       value: isSelected || anySelected)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line.spoken(money))
            .accessibilityHint(hint)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("parte-\(line.key)")
    }
}

/// What pressing and holding a mosaic block shows: the whole category, nothing cut.
private struct MosaicDetail: View {
    let line: CategoryLine
    let amount: String

    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = Theme.Size.glyph

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                Image(systemName: line.icon)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .frame(width: iconSize, height: iconSize)
                Text(line.name)
                    .font(.ticket(.label))
                    .textCase(.uppercase)
                    .tracking(Theme.Tracking.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if line.share.isRest {
                Text("\(line.share.restCount) categorías")
                    .font(.ticket(.detail))
                    .opacity(Theme.Opacity.onTileSecondary)
            }
            Text(amount)
                .font(.ticket(.display))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(Theme.MinimumScale.figure)
            Text("\(line.percent) de lo gastado")
                .font(.ticket(.detail))
                .monospacedDigit()
                .opacity(Theme.Opacity.onTileSecondary)
        }
        .foregroundStyle(line.textColor)
        .padding(Theme.Space.l)
        .frame(width: Theme.Size.mosaicPreviewWidth, alignment: .leading)
        .background(line.color)
        .accessibilityHidden(true)
    }
}

/// A mosaic block in accessibility text sizes: icon and name over the amount and its share,
/// all wrapping instead of shrinking.
private struct MosaicStackedTile: View {
    let line: CategoryLine
    let amount: String

    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = Theme.Size.glyph

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                Image(systemName: line.icon)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .frame(width: iconSize, height: iconSize)
                Text(line.name)
                    .font(.ticket(.label))
                    .textCase(.uppercase)
                    .tracking(Theme.Tracking.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(amount)
                .font(.ticket(.bodyStrong))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Text(line.percent)
                .font(.ticket(.micro))
                .monospacedDigit()
                .opacity(Theme.Opacity.onTileSecondary)
        }
        .foregroundStyle(line.textColor)
        .padding(Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A mosaic block: as much of the category as really fits, never cut. It tries, roomiest first,
/// icon + name over amount + share, then one line of icon, name and amount, then the name alone,
/// and last the icon. Each candidate is
/// measured at its own size by `ViewThatFits` (no estimate of the text's width), so a name that
/// does not fit across is not truncated: the next candidate is tried.
private struct MosaicTile: View {
    let line: CategoryLine
    let amount: String

    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = Theme.Size.glyph

    private var icon: some View {
        Image(systemName: line.icon)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .frame(width: iconSize, height: iconSize)
    }

    private var name: some View {
        Text(line.name)
            .font(.ticket(.label))
            .textCase(.uppercase)
            .tracking(Theme.Tracking.detail)
            .lineLimit(1)
            .fixedSize()
    }

    private var nameRow: some View {
        HStack(spacing: Theme.Space.tileItem) { icon; name }
    }

    /// The name one word per line, the first beside its icon: «GOING OUT» did not fit across a block where
    /// «SALIDAS» does, and the block fell to the bare icon and lost its amount (fourth QA round,
    /// 2026-11-19). Only words, never a word cut, so each line is measured whole.
    private var wordLines: some View {
        let words = line.name.split(separator: " ").map(String.init)
        return VStack(alignment: .leading, spacing: Theme.Space.none) {
            HStack(spacing: Theme.Space.tileItem) { icon; word(words.first ?? "") }
            ForEach(Array(words.dropFirst().enumerated()), id: \.offset) { _, rest in word(rest) }
        }
    }

    private func word(_ text: String) -> some View {
        Text(text)
            .font(.ticket(.label))
            .textCase(.uppercase)
            .tracking(Theme.Tracking.detail)
            .lineLimit(1)
            .fixedSize()
    }

    private var hasSeveralWords: Bool { line.name.contains(" ") }

    private var figureAndShare: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
            Text(amount).font(.ticket(.bodyStrong))
            Text(line.percent).font(.ticket(.micro)).opacity(Theme.Opacity.onTileSecondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }

    var body: some View {
        ViewThatFits(in: [.horizontal, .vertical]) {
            // Icon and name on top, amount and share below.
            VStack(alignment: .leading, spacing: Theme.Space.tileLine) {
                nameRow
                Spacer(minLength: Theme.Space.xxs)
                Text(amount)
                    .font(.ticket(.bodyStrong))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                Text(line.percent)
                    .font(.ticket(.micro))
                    .monospacedDigit()
                    .opacity(Theme.Opacity.onTileSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // A block a little too low for three lines: the share next to the amount (2026-12-25).
            VStack(alignment: .leading, spacing: Theme.Space.tileLine) {
                nameRow
                Spacer(minLength: Theme.Space.xxs)
                figureAndShare
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // Too narrow for that too: the amount still says more than an empty
            // block with a name (2026-12-23).
            VStack(alignment: .leading, spacing: Theme.Space.tileLine) {
                nameRow
                Spacer(minLength: Theme.Space.xxs)
                Text(amount)
                    .font(.ticket(.bodyStrong))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // A name of several words that is too wide on one line: a word per line, and the
            // amount still below (the share gives way first).
            if hasSeveralWords {
                VStack(alignment: .leading, spacing: Theme.Space.tileLine) {
                    wordLines
                    Spacer(minLength: Theme.Space.xxs)
                    Text(amount)
                        .font(.ticket(.bodyStrong))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            // Short and wide: all on one line.
            HStack(spacing: Theme.Space.tileItem) {
                nameRow
                Spacer(minLength: Theme.Space.xxs)
                Text(amount)
                    .font(.ticket(.label))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            // No room for the amount: the name is still worth more than a bare icon.
            nameRow
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // Narrow: the icon alone (H5, 2026-12-22). A name running up the block was hard to
            // read; tapping the block says it below, and VoiceOver always does.
            icon.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(line.textColor)
        .padding(Theme.Space.s)
        .contentShape(Rectangle())
    }
}

