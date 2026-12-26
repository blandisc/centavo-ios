import SwiftUI

/// «Guardar» at the bottom right, under the thumb, riding above the keyboard, with a short
/// line on its left saying what will be saved, or what is still missing. The same in every
/// sheet that saves something; the «✕» that leaves stays at the top left (`CloseItem`).
private struct SaveBar: View {
    let summary: String
    let enabled: Bool
    let identifier: String
    /// While one more field is missing and the cursor can go to it, the line on the left is that
    /// step, in words (G4, 2026-12-22): the number pad has no key for it.
    let next: NextField?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// On iOS 27, and on any wide sheet, the words inside a card start a little further in; the button
    /// doesn't. It was taken for something of the iPhone Duo (2026-12-25).
    @State private var startsFurtherIn = false

    /// On the line of the sections' text (card 16 + row 16).
    private var textInset: CGFloat { startsFurtherIn ? Theme.Space.l + Theme.Space.xxs : Theme.Space.l }

    var body: some View {
        // With accessibility type, side by side left the summary three letters wide: «Falt…»,
        // the one line saying why «Guardar» is off (2026-11-18). Stacked, it reads whole.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.sm))
            : AnyLayout(HStackLayout(spacing: Theme.Space.m))
        layout {
            summaryLine(stacked: stacked)
            saveButton(stacked: stacked)
        }
        .cardMargins()
        .onGeometryChange(for: Bool.self) { proxy in
            #if compiler(>=6.4)
            if #available(iOS 27, *) { return true }
            #endif
            return proxy.safeAreaInsets.trailing > 0 || proxy.size.width >= Theme.Size.wideSheet
        } action: { startsFurtherIn = $0 }
    }

    @ViewBuilder private func summaryLine(stacked: Bool) -> some View {
        if let next {
            Button(action: next.go) {
                HStack(spacing: Theme.Space.xs) {
                    Text(next.title)
                    Image(systemName: "arrow.right")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                .font(.ticket(.footnoteStrong))
                .foregroundStyle(Theme.brass)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
                .padding(.leading, textInset)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("siguiente-teclado")
        } else {
            said(stacked: stacked)
        }
    }

    private func said(stacked: Bool) -> some View {
        DottedLine(summary)
            .font(.ticket(.detail))
            .foregroundStyle(enabled ? Theme.ink : Theme.muted)
            // Stacked, a few lines more, not the whole form: the bar rides above the keyboard.
            .lineLimit(stacked ? 4 : 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, textInset)
            .accessibilityLabel(summary)
            .accessibilityIdentifier("resumen-guardar")
    }

    private func saveButton(stacked: Bool) -> some View {
        // Stacked, as wide as the bar, like every main action under its text.
        let width: CGFloat? = stacked ? .infinity : nil
        return Button(action: action) {
            // Dark on brass, like every main action (S3, 2026-12-22): the system wrote it light.
            Text("Guardar")
                .font(.ticket(.button))
                .foregroundStyle(enabled ? Theme.onBrass : Theme.muted)
                .padding(.horizontal, Theme.Space.s)
                .frame(maxWidth: width, minHeight: Theme.Size.capsuleLabel)
        }
        .ticketProminent()
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// **The** bar at the bottom with the app's own buttons: its air and the solid paper under it (owner,
/// 2026-12-24, BN1: it took 114 pt for a button of 48).
private struct BottomBar<Bar: View>: ViewModifier {
    let fades: Bool
    let isShown: Bool
    let bar: Bar
    /// What the system keeps under the page: the home indicator's strip, or the whole keyboard. Read
    /// from the page and never from the bar: sinking changed the bar's own reading, that moved it
    /// again, and with the largest type the app hung (2026-12-24).
    @State private var below: CGFloat = Theme.Space.none

    /// Down into the home indicator's strip, leaving the line itself free, and never into the
    /// keyboard.
    private var sink: CGFloat {
        below < Theme.Size.tapTarget ? max(below - Theme.Space.xl, Theme.Space.none) : Theme.Space.none
    }

    func body(content: Content) -> some View {
        content
            // The system's own effect is off: besides redundant, it went ahead of the bar while the
            // keyboard rose, a gray slab over the form (2026-12-23).
            .scrollEdgeEffectHidden(for: .bottom)
            .safeAreaInset(edge: .bottom) { if isShown { shown } }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { below = $0 }
    }

    private var shown: some View {
        bar
            .padding(.top, Theme.Space.s)
            // With no strip, or a thin one (on its side), a little air of its own.
            .padding(.bottom, sink > Theme.Space.none ? -sink : Theme.Space.s)
            // The system's fade alone let the form show through the words, first with accessibility
            // type and then with any («MÁS DETALLES» behind the summary, 2026-12-23): solid under
            // them, and the fade only above.
            .background { BottomBarBacking(fades: fades) }
    }
}

extension View {
    /// Puts a bar at the bottom of a sheet or a page. `saveBar` for «Guardar»; this one for other
    /// buttons.
    func bottomBar(fades: Bool = true, isShown: Bool = true, @ViewBuilder _ bar: () -> some View) -> some View {
        modifier(BottomBar(fades: fades, isShown: isShown, bar: bar()))
    }
}

/// Under a bar at the bottom: solid behind its words, and what scrolls beneath fades out above it.
private struct BottomBarBacking: View {
    let fades: Bool

    var body: some View {
        VStack(spacing: Theme.Space.none) {
            LinearGradient(colors: [Theme.background.opacity(Theme.Opacity.hidden), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: fades ? Theme.Space.l : Theme.Space.none)
            Theme.background
        }
        .padding(.top, fades ? -Theme.Space.l : Theme.Space.none)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// The field the cursor goes to next, offered in the save bar: «Ir al comercio».
struct NextField {
    let title: LocalizedStringResource
    let go: () -> Void

    init(_ title: LocalizedStringResource, go: @escaping () -> Void) {
        self.title = title
        self.go = go
    }
}

extension View {
    /// Puts the sheet's «Guardar» at the bottom (see `SaveBar`). A literal summary is looked
    /// up in the catalog.
    func saveBar(_ summary: LocalizedStringResource, enabled: Bool, identifier: String = "hoja-guardar",
                 next: NextField? = nil, action: @escaping () -> Void) -> some View {
        saveBar(String(localized: summary), enabled: enabled, identifier: identifier, next: next,
                action: action)
    }

    /// The same, with a summary made at run time («$89.00 en Tienda»), shown as it is.
    @_disfavoredOverload
    func saveBar<S: StringProtocol>(_ summary: S, enabled: Bool, identifier: String = "hoja-guardar",
                                    next: NextField? = nil, action: @escaping () -> Void) -> some View {
        modifier(SaveBarPlacement(bar: SaveBar(summary: String(summary), enabled: enabled,
                                               identifier: identifier, next: next, action: action)))
    }
}

extension View {
    /// The edges of a form's cards, for what sits under them in a bar.
    func cardMargins() -> some View { modifier(CardMargins()) }

    /// For a form that starts with the name of what it is about, and no caption over it: the system
    /// leaves the room of one, and it read as if something were missing.
    /// With `staysUnderItsBar()`, which on the closed iPhone Duo brings that room too (2026-12-24).
    func startsWithItsHead() -> some View { contentMargins(.top, Theme.Space.none, for: .scrollContent) }
}

private struct CardMargins: ViewModifier {
    /// The closed iPhone Duo keeps a column at the side for its camera: there the cards reach it
    /// with no margin of their own.
    @State private var hasSideColumn = false

    func body(content: Content) -> some View {
        content
            .padding(.leading, Theme.Space.l)
            .padding(.trailing, hasSideColumn ? Theme.Space.none : Theme.Space.l)
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.trailing > 0 } action: { hasSideColumn = $0 }
    }
}

private struct SaveBarPlacement: ViewModifier {
    let bar: SaveBar

    func body(content: Content) -> some View {
        // What scrolls under it fades with the bar's own backing. The system's effect, besides being
        // redundant, went ahead of the bar while the keyboard rose: a gray slab over the form
        // (2026-12-23).
        //
        // The bar at the top is the sheet's own paper, and it stays: blurred, what goes under it read as
        // printed over it, and the closed iPhone Duo hid it, with the first field cut in half.
        content
            .staysUnderItsBar()
            .bottomBar { bar }
    }
}

#Preview("Barra de guardar") {
    NavigationStack {
        Form {
            Section { Text("Contenido de la hoja").font(.ticket(.body)) }
                .listRowBackground(Theme.surface)
        }
        .ticketForm()
        .navigationBarTitleDisplayMode(.inline)
        .ticketBarTitle("Nuevo gasto")
        .saveBar("$89.00 en Tienda", enabled: true) {}
    }
    .ticketPreview()
}
