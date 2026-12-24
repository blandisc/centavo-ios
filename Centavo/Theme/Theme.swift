import SwiftUI

extension Color {
    /// `Color(hex: 0xD0A44E)`. sRGB, opaque.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// The "Noche ticket" look: warm near-black paper, one brass accent, receipt type.
/// Every value comes from the approved sketches (see docs/DECISIONS.md).
enum Theme {
    static var background: Color { Color(hex: 0x131211) }
    /// The one card plane: cards, tiles and fields. A step lighter since 2026-12-22 (S4, it was
    /// 0x1F1E1C): on some screens a card was hard to tell from the paper.
    static var surface: Color { Color(hex: 0x232220) }
    /// One step above `surface`: the days still to come in the month's bar.
    static var raised: Color { Color(hex: 0x2C2A27) }
    static var ink: Color { Color(hex: 0xEDEAE4) }
    /// Secondary text. 6.5:1 on `background`.
    static var muted: Color { Color(hex: 0x9C978D) }
    /// Quietest text: future calendar days, placeholders, hints. 5.2:1 on `background`,
    /// 4.6:1 on `surface`: still readable, because Apple's audit failed the dimmer grey.
    static var faint: Color { Color(hex: 0x8F8B82) }
    static var brass: Color { Color(hex: 0xD0A44E) }
    static var brassMid: Color { Color(hex: 0x9A7A3E) }
    static var brassLow: Color { Color(hex: 0x5E4D2B) }
    /// Dashed rules between rows, the perforation of the ticket.
    static var hairline: Color { Color(hex: 0x2E2C29) }
    /// Dashed outline of a blank ticket (the budget, the empty state). A line, not text, so
    /// the 3:1 that graphics need is enough.
    static var outline: Color { Color(hex: 0x6E6A62) }
    /// Something present but not current, like the carousel's other page dot.
    static var dimmed: Color { Color(hex: 0x4A4742) }
    /// Text on a brass fill.
    static var onBrass: Color { Color(hex: 0x131211) }
    /// The one destructive action: deleting an expense. 6:1 on `background`.
    static var danger: Color { Color(hex: 0xD9695A) }
    /// «Vas bien»: under what an even month would have spent. 7:1 on `background`.
    static var good: Color { Color(hex: 0x8DBF86) }

    /// One fixed color per category and per way of paying (`ColorTags`, 2026-10-29), the same
    /// in the list, «En qué se va», «Pagos y categorías» and the widget. Eight, all readable
    /// on `background`; with more names than colors some repeat, which is why the name is
    /// always written beside it. The order is the order the color row shows them.
    /// The first is a darker amber since 2026-12-22 (S2, it was 0xC2861F): next to brass, which
    /// means «touch this» or «the figure», it read as the same color. 4.5:1 on `background`.
    static let categories: [Color] = [Color(hex: 0xB26F20), Color(hex: 0x1E9C73),
                                      Color(hex: 0x4C86D9), Color(hex: 0xE07A9A),
                                      Color(hex: 0x9B7FE0), Color(hex: 0x2BB3C0),
                                      Color(hex: 0xE0743F), Color(hex: 0xA6B04A)]
    /// What VoiceOver and the color menu call each of `categories`, in the same order.
    static let categoryColorNames: [String] = [
        String(localized: "Ocre"), String(localized: "Verde"), String(localized: "Azul"),
        String(localized: "Rosa"), String(localized: "Violeta"), String(localized: "Turquesa"),
        String(localized: "Coral"), String(localized: "Oliva"),
    ]
    /// «Otras», everything past the four: grey, so it never reads as a category of its own.
    static var categoryRest: Color { Color(hex: 0x6E6A62) }


    /// The setup guide draws Apple's Shortcuts app (dark mode) so each step looks like the
    /// screen the person will see there. Only for those drawings, never for Centavo itself.
    enum Shortcuts {
        static var screen: Color { Color(hex: 0x1C1C1E) }
        static var card: Color { Color(hex: 0x2C2C2E) }
        static var text: Color { Color(hex: 0xFFFFFF) }
        static var secondary: Color { Color(hex: 0x98989F) }
        /// iOS's dark-mode blue: placeholders and variables in an action.
        static var blue: Color { Color(hex: 0x0A84FF) }
    }
}

/// A dashed perforation line, drawn at the top of whatever it is attached to. `tear` is the
/// boleto's tear line: round dots, a little stronger, where «la cuenta» opens (P1, 2026-11-08).
struct Perforation: View {
    var tear = false

    var body: some View {
        let width = tear ? Theme.Stroke.strong : Theme.Stroke.hairline
        let pattern = tear ? Theme.Dash.tear : Theme.Dash.perforation
        Rectangle()
            .fill(.clear)
            .frame(height: width)
            .overlay(
                Line(dash: pattern).stroke(tear ? Theme.dimmed : Theme.hairline,
                                           style: StrokeStyle(lineWidth: width, lineCap: tear ? .round : .butt,
                                                              dash: pattern))
            )
            .accessibilityHidden(true)
    }

    /// Starts and ends on a dash, centered, so the line is as far from both edges.
    private struct Line: Shape {
        let dash: [CGFloat]

        func path(in rect: CGRect) -> Path {
            let period = dash.reduce(0, +)
            let first = dash.first ?? 0
            let drawn = period > 0 ? max(((rect.width + period - first) / period).rounded(.down) * period - (period - first), 0)
                : rect.width
            let start = rect.minX + (rect.width - drawn) / 2
            var path = Path()
            path.move(to: CGPoint(x: start, y: rect.midY))
            path.addLine(to: CGPoint(x: start + drawn, y: rect.midY))
            return path
        }
    }
}

extension View {
    /// A native `Form`/`List` dressed as the ticket: dark paper, no system grey.
    func ticketForm() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .presentationBackground(Theme.background)
    }

    /// A sheet whose top bar, with its title and the way out, stays put and opaque over what scrolls.
    func staysUnderItsBar() -> some View {
        self
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .keepsNavigationBar(true)
    }

    /// The closed iPhone Duo hides the bar as a page goes down, and it doesn't always come back:
    /// what is in it was gone, or what goes under it showed cut (2026-12-23).
    /// Xcode 26, which the CI uses, doesn't know the call: there the bar stays as the system has it.
    @ViewBuilder func keepsNavigationBar(_ keeps: Bool) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            toolbarMinimizationBehavior(keeps ? .never : .automatic, for: .navigationBar)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// The small spaced title in a sheet's navigation bar: "NUEVO GASTO". A literal is looked
    /// up in the catalog.
    func ticketBarTitle(_ title: LocalizedStringResource) -> some View {
        ticketBarTitle(String(localized: title))
    }

    /// The same, with a title made at run time, shown as it is.
    @_disfavoredOverload
    func ticketBarTitle<S: StringProtocol>(_ title: S) -> some View {
        let shown = String(title)
        return self.toolbar {
            ToolbarItem(placement: .principal) {
                Text(shown)
                    .font(.ticket(.footnoteStrong))
                    .tracking(Theme.Tracking.title)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}
