import SwiftUI

/// A small uppercase label inside a form row or above a group: «ES UNA DEVOLUCIÓN»,
/// «CADA MES». For the header of a `Section`, use `Text(…).ticketCaption()` instead.
struct SectionLabel: View {
    let text: String
    var color: Color = Theme.ink

    /// A literal: looked up in the catalog («Es una devolución» → "Is a refund").
    init(_ text: LocalizedStringResource, color: Color = Theme.ink) {
        self.init(String(localized: text), color: color)
    }

    /// Text made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ text: S, color: Color = Theme.ink) {
        self.text = String(text)
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.ticket(.detail))
            .tracking(Theme.Tracking.label)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

/// The quietest line: a hint under a field, and every section's footer. Wraps; never shrinks.
/// (`NoteText` is for a note inside the content, or a warning.)
struct HintText: View {
    let text: Text

    /// A literal: looked up in the catalog.
    init(_ text: LocalizedStringResource) {
        self.text = Text(String(localized: text))
    }

    /// Text made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ text: S) {
        self.text = Text(String(text))
    }

    /// For a footer with symbols in it: «★ ya viene elegida…».
    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .font(.ticket(.hint))
            .tracking(Theme.Tracking.detail)
            .foregroundStyle(Theme.faint)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A note under a field that explains (`detail`, `muted`), or warns (`danger`).
struct NoteText: View {
    let text: String
    var color: Color = Theme.muted

    /// A literal: looked up in the catalog.
    init(_ text: LocalizedStringResource, color: Color = Theme.muted) {
        self.init(String(localized: text), color: color)
    }

    /// Text made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ text: S, color: Color = Theme.muted) {
        self.text = String(text)
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.ticket(.detail))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A line that warns («Falta el tipo de cambio de EUR.», «1 por revisar»): the warning triangle
/// in brass in front, the words in ink. Brass is for what is touched, what is chosen and the
/// main figure; what only informs goes in `ink` or `muted`, and what warns is told apart by
/// this mark, not by painting its words (owner, 2026-11-11).
struct WarningText: View {
    let text: String
    var style: TicketStyle = .detail

    /// A literal: looked up in the catalog.
    init(_ text: LocalizedStringResource, style: TicketStyle = .detail) {
        self.init(String(localized: text), style: style)
    }

    /// Text made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ text: S, style: TicketStyle = .detail) {
        self.text = String(text)
        self.style = style
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
            Image(systemName: Self.symbol)
                .imageScale(.small)
                .foregroundStyle(Theme.brass)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.ticket(style))
    }

    static let symbol = "exclamationmark.triangle"

    /// The same, for a warning that is one part of a longer line (the row's «¿Repetida?»).
    static func inline(_ text: LocalizedStringResource) -> Text {
        inline(String(localized: text))
    }

    /// The same, for text made at run time.
    @_disfavoredOverload
    static func inline<S: StringProtocol>(_ text: S) -> Text {
        let mark = Text(Image(systemName: symbol)).foregroundStyle(Theme.brass)
        let words = String(text)
        return Text("\(mark) \(words)").foregroundStyle(Theme.ink)
    }
}

/// A form row led by a symbol: «💳 BBVA». The symbol's column grows with the text, so names
/// stay lined up at every text size; in accessibility sizes the row still fits because the
/// name wraps.
struct IconRow<Trailing: View>: View {
    let systemImage: String
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    @ScaledMetric(relativeTo: .body) private var iconColumn = Theme.Size.iconColumn

    /// A literal: looked up in the catalog.
    init(_ title: LocalizedStringResource, systemImage: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(String(localized: title), systemImage: systemImage, trailing: trailing)
    }

    /// A name made at run time (a card, a category), shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = String(title)
        self.systemImage = systemImage
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.brass)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            Text(title)
                .font(.ticket(.body))
                .foregroundStyle(Theme.ink)
                // Inside a `Menu` label the system centers wrapped lines («Moneda principal» on
                // an iPhone SE, fourth QA round, 2026-11-19).
                .multilineTextAlignment(.leading)
            Spacer(minLength: Theme.Space.none)
            trailing()
        }
        .frame(minHeight: Theme.Size.tapTarget)
    }
}

extension IconRow where Trailing == EmptyView {
    init(_ title: LocalizedStringResource, systemImage: String) {
        self.init(String(localized: title), systemImage: systemImage) { EmptyView() }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage: String) {
        self.init(String(title), systemImage: systemImage) { EmptyView() }
    }
}

/// Lays its content out in a row, or in a column when the person uses an accessibility text
/// size and a row would cut words. The default answer to «this row breaks with large type».
struct AdaptiveStack<Content: View>: View {
    var spacing: CGFloat = Theme.Space.s
    var stackedSpacing: CGFloat = Theme.Space.xxs
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: () -> Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: stackedSpacing, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: alignment, spacing: spacing, content: content)
        }
    }
}

#Preview("Etiquetas y filas") {
    Form {
        Section {
            IconRow("Banco azul", systemImage: "creditcard")
            IconRow("Despensa", systemImage: "cart") {
                Image(systemName: "star.fill").foregroundStyle(Theme.brass)
            }
            SectionLabel("Es una devolución")
            AdaptiveStack {
                Text("Hoy · 23 oct").font(.ticket(.microStrong)).foregroundStyle(Theme.brass)
                Text("$1,234.50").font(.ticket(.micro)).foregroundStyle(Theme.muted)
            }
        } header: {
            Text("Tarjetas").ticketCaption()
        } footer: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HintText("Toca una para cambiarla o borrarla.")
                WarningText("Falta el tipo de cambio de EUR.")
                NoteText("Ya tienes uno con ese nombre.", color: Theme.danger)
            }
        }
        .listRowBackground(Theme.surface)
    }
    .ticketForm()
    .ticketPreview()
}

extension View {
    /// A row of a form with no card behind it: its text starts where the section titles do. At the
    /// very edge, the section's round corner cut the first letter (2026-12-23).
    func plainRowInsets() -> some View {
        listRowInsets(.vertical, Theme.Space.s)
    }

    /// A one-line row of a form (a switch, a menu, «Cuándo»): `Theme.Size.tallRow` whatever is in it.
    /// The form's own air around a key of 44 made them 52, 74 and 80 (2026-12-24).
    /// `TicketMenuPicker` and `DestructiveRowButton` bring it; the system's switch already measures it.
    func evenRow() -> some View { modifier(EvenRow()) }

    /// A row of a card that fades before its room closes. The list swaps its own background and
    /// separators at once or late (2026-12-25), so both are drawn here and leave with the text.
    func fadingRow(isGone: Bool, isLast: Bool = false) -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(FadingRowBackground(isGone: isGone, isLast: isLast))
    }
}

private struct FadingRowBackground: View {
    let isGone: Bool
    let isLast: Bool

    var body: some View {
        Theme.surface
            .overlay(alignment: .bottom) {
                if !isLast {
                    Rectangle()
                        .fill(Color(.separator))
                        .frame(height: Theme.Stroke.hairline)
                        .padding(.horizontal, Theme.Size.rowInset)
                }
            }
            .opacity(isGone ? Theme.Opacity.hidden : Theme.Opacity.visible)
            // The list hosts it apart: the animation of the tap doesn't reach it.
            .animation(Theme.Motion.revealOut, value: isGone)
    }
}

private struct EvenRow: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // The largest letters fill the 44 by themselves: they need air of their own from the lines.
        content
            .frame(minHeight: Theme.Size.tapTarget)
            .listRowInsets(.vertical, typeSize.isAccessibilitySize ? Theme.Space.s : Theme.Space.xxs)
    }
}

/// A form section's title with what can be done to all of it at its right: «CATEGORÍAS … + Nueva»
/// (C1, 2026-12-22). What doesn't fit beside the title goes whole under it: squeezed on an iPhone SE,
/// «Nueva» broke into one letter per line (2026-12-23).
struct CaptionHeader<Actions: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder var actions: () -> Actions

    init(_ title: LocalizedStringResource, @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.actions = actions
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s) {
                caption
                Spacer(minLength: Theme.Space.s)
                row
            }
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                caption
                row
            }
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                caption
                actions().textCase(nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var caption: some View {
        Text(title).ticketCaption()
            .accessibilityAddTraits(.isHeader)
    }

    private var row: some View {
        HStack(spacing: Theme.Space.l) { actions() }
            .textCase(nil)
    }
}
