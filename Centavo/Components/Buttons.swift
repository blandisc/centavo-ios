import SwiftUI

/// What a prominent button does: the usual brass, or the one red the app has.
enum TicketButtonKind {
    /// Brass. The main action of a screen or sheet: «Guardar», «Configurar ahora».
    case primary
    /// Red. Only for deleting, after asking (`confirmsDelete`).
    case destructive

    var tint: Color {
        switch self {
        case .primary: Theme.brass
        case .destructive: Theme.danger
        }
    }
}

extension View {
    /// The system's prominent button in the app's color, in Liquid Glass. Apply it to a `Button`
    /// or a `Link`; it is the only prominent style the
    /// app uses (never `.borderedProminent` by hand: it would skip the glass).
    func ticketProminent(_ kind: TicketButtonKind = .primary) -> some View {
        modifier(TicketProminent(kind: kind))
    }
}

extension View {
    /// The system's clear Liquid Glass button, as the tab bar's: for a control that floats beside
    /// the system's own bars (the «+» next to the tabs). Never a grey button inside a screen.
    func ticketGlass() -> some View {
        buttonStyle(.glass)
    }
}

private struct TicketProminent: ViewModifier {
    let kind: TicketButtonKind

    func body(content: Content) -> some View {
        content.buttonStyle(.glassProminent).tint(kind.tint)
    }
}

/// A quiet button (a word or a symbol) whose touch area is 44 pt even when what it shows is
/// smaller. A `.frame` around a `Button` only gives it room: what answers the finger is its
/// label, so the room goes inside (`Tools/lint-design.sh` catches the frame outside).
///
///     Button("Listo", action: done).buttonStyle(.tapTarget)
struct TapTargetButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: Theme.Size.tapTarget, minHeight: Theme.Size.tapTarget)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? Theme.Opacity.unselected : Theme.Opacity.visible)
    }
}

/// A tile or key that answers the finger as it lands (owner, 2026-12-10: picking a category
/// felt stuck): it sinks a touch while pressed, before the choice lands on lifting the finger.
struct TilePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Theme.Size.pressedScale : Theme.Size.barFullScale)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TilePressButtonStyle {
    static var tilePress: TilePressButtonStyle { TilePressButtonStyle() }
}

extension ButtonStyle where Self == TapTargetButtonStyle {
    static var tapTarget: TapTargetButtonStyle { TapTargetButtonStyle() }
}

/// The label of a full-width main action: dark on brass, and dark on red (S3, 2026-12-22), at
/// least 44 pt. As it is written, never in
/// capitals: they are only for small labels (owner, X2-A, 2026-11-20).
///
///     Button(action: start) { PrimaryButtonLabel("Configurar ahora", systemImage: "wallet.pass") }
///         .ticketProminent()
struct PrimaryButtonLabel: View {
    let title: String
    var systemImage: String?
    var kind: TicketButtonKind = .primary

    /// A literal: looked up in the catalog.
    init(_ title: LocalizedStringResource, systemImage: String? = nil, kind: TicketButtonKind = .primary) {
        self.init(String(localized: title), systemImage: systemImage, kind: kind)
    }

    /// A title chosen at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage: String? = nil, kind: TicketButtonKind = .primary) {
        self.title = String(title)
        self.systemImage = systemImage
        self.kind = kind
    }

    var body: some View {
        Group {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        // The next page's title takes the place of this one at once: both faded in the same spot
        // and neither could be read (2026-12-23).
        // A view of its own per title: with or without an icon, and centred from its first frame
        // instead of sliding over from where the shorter one started.
        .id(title)
        .transition(.identity)
        .font(.ticket(.footnoteStrong))
        // Explicit: inside a prominent button the hierarchical styles follow the tint.
        .foregroundStyle(Theme.onBrass)
        // Whole, in as many lines as it takes: with the largest type it read «Es el mismo…» on the
        // button that decides which payment stays (2026-12-24).
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget)
        // The title rides with its button when the keyboard moves it.
        .geometryGroup()
    }
}

/// The quiet partner of a main action («Después», «Conservar»): plain text, full tap target.
struct SecondaryButton: View {
    let title: String
    var identifier: String?
    let action: () -> Void

    /// A literal: looked up in the catalog.
    init(_ title: LocalizedStringResource, identifier: String? = nil, action: @escaping () -> Void) {
        self.init(String(localized: title), identifier: identifier, action: action)
    }

    /// A title chosen at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, identifier: String? = nil, action: @escaping () -> Void) {
        self.title = String(title)
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            // Ink: in grey, «Después» read as not a button (user research, 2026-10-29).
            Text(title)
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(Theme.ink)
        }
        // 44 pt the finger and VoiceOver can reach: a `.frame` inside a `.plain` label grew the
        // look but left only the 17 pt of text tappable (fourth QA round, 2026-11-19).
        .buttonStyle(.tapTarget)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// A quiet action written in brass inside a screen («Ajustar presupuesto», «Agregar gasto
/// fijo», «Deshacer»): as it is written, like every action (X2-A), optionally with a symbol,
/// at least 44 pt tall. Put it in a plain `Button`.
///
///     Button(action: onAdjust) { LinkActionLabel("Ajustar presupuesto", systemImage: "slider.horizontal.3") }
///         .buttonStyle(.plain)
struct LinkActionLabel: View {
    let title: String
    var systemImage: String?
    /// `.center` for a button across a card, `.leading` for one in a list row.
    var alignment: Alignment = .center
    /// `false` for one beside other content (the undo bar), so it only takes its width.
    var fillsWidth = true
    /// The answer that weighs less, beside the main one.
    var isQuiet = false

    /// A literal: looked up in the catalog.
    init(_ title: LocalizedStringResource, systemImage: String? = nil, alignment: Alignment = .center,
         fillsWidth: Bool = true, isQuiet: Bool = false) {
        self.init(String(localized: title), systemImage: systemImage, alignment: alignment, fillsWidth: fillsWidth)
        self.isQuiet = isQuiet
    }

    /// A title chosen at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, systemImage: String? = nil, alignment: Alignment = .center,
                            fillsWidth: Bool = true) {
        self.title = String(title)
        self.systemImage = systemImage
        self.alignment = alignment
        self.fillsWidth = fillsWidth
    }

    var body: some View {
        Group {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .font(.ticket(isQuiet ? .footnote : .footnoteStrong))
        .foregroundStyle(Theme.brass)
        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Theme.Size.tapTarget, alignment: alignment)
        .contentShape(Rectangle())
    }
}

/// A second action as wide as the main one above it, outlined in brass (A3, 2026-12-22): as a
/// plain link it did not read as a button. Put it in a `Button` with `.buttonStyle(.plain)`.
struct SecondaryButtonLabel: View {
    let title: LocalizedStringResource
    let systemImage: String

    init(_ title: LocalizedStringResource, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: systemImage) }
            .font(.ticket(.button))
            .foregroundStyle(Theme.brass)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.sm)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.tallRow)
            .overlay { Capsule().strokeBorder(Theme.brass, lineWidth: Theme.Stroke.emphasis) }
            .contentShape(Capsule())
    }
}

/// The way out of a sheet that saves something, at the top left: «✕», the same width as nothing
/// much, so the title sits in the middle (P3, 2026-12-22; «Cancelar» pushed it to the right).
/// VoiceOver still says «Cancelar».
///
///     .toolbar { CloseItem { if changed { asking = true } else { dismiss() } } }
struct CloseItem: ToolbarContent {
    let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            // sistema-base: ignora solo se ve la «✕»; el nombre es para VoiceOver, como en iOS
            Button("Cancelar", systemImage: "xmark", action: action)
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("hoja-cancelar")
        }
    }
}

/// The one way to delete or take something away inside a sheet («Borrar gasto», «Quitar
/// presupuesto»): red, on the paper and not on a card (`.listRowBackground(Color.clear)` on its
/// section; G5, 2026-12-22), as it is written, centered across its row, at least 44 pt. The
/// confirmation that follows (`DeleteSheet`, a dialog) has the prominent red button.
struct DestructiveRowButton: View {
    let title: String
    var identifier: String?
    let action: () -> Void

    /// A literal: looked up in the catalog.
    init(_ title: LocalizedStringResource, identifier: String? = nil, action: @escaping () -> Void) {
        self.init(String(localized: title), identifier: identifier, action: action)
    }

    /// A title chosen at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, identifier: String? = nil, action: @escaping () -> Void) {
        self.title = String(title)
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(Theme.danger)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier(identifier ?? "")
        .evenRow()
    }
}

#Preview("Botones") {
    VStack(spacing: Theme.Space.m) {
        Button {} label: { PrimaryButtonLabel("Configurar ahora", systemImage: "wallet.pass") }
            .ticketProminent()
        Button {} label: { PrimaryButtonLabel("Borrar", kind: .destructive) }
            .ticketProminent(.destructive)
        Button("Sumar en pesos") {}
            .font(.ticket(.label))
            .foregroundStyle(Theme.onBrass)
            .ticketProminent()
        SecondaryButton("Después") {}
        DestructiveRowButton("Borrar gasto") {}
        Button {} label: { LinkActionLabel("Ajustar presupuesto", systemImage: "slider.horizontal.3") }
            .buttonStyle(.plain)
    }
    .padding(Theme.Space.screen)
    .ticketPreview()
}
