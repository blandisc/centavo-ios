import CentavoCore
import SwiftUI

/// What the capture promises, in one place for «Hoy» and its empty screen (2026-11-18). iOS 26's
/// automation («Wallet») fires only for payments made by holding the iPhone up, so there it says
/// that, as the welcome does: «cada pago con Apple Pay» sent people who bought online to blame
/// the shortcut. iOS 27 catches every Apple Pay payment.
enum CaptureCopy {
    private static var catchesAll: Bool { ShortcutsVersion.isIOS27 }

    /// `.waiting`: the guide was opened and no payment came yet. Opening the guide is all it
    /// knows (iOS doesn't say whether the automation was made), so its button is the way back for
    /// whoever stopped halfway. «Abrir la guía», not «seguir»: the guide opens on its first
    /// step, it doesn't remember where the person was (QA, 2026-11-18).
    static var waiting: String {
        if catchesAll {
            return String(localized: "Paga algo con Apple Pay y aparecerá aquí solo.")
        }
        return String(localized: "Paga acercando el iPhone y aparecerá aquí solo.")
    }

    /// `.quiet`: days without a Wallet payment. In iOS 26 days of online purchases look the
    /// same, so it says those don't come in by themselves (QA, 2026-11-18).
    static var quiet: String {
        if catchesAll { return String(localized: "Si sí pagaste, revisa el atajo.") }
        return String(localized: "Si pagaste acercando el iPhone, revisa el atajo. Las compras en línea no se anotan solas.")
    }

    /// The guide's check, when a payment from before the guide was opened is all there is.
    static var proveIt: String {
        if catchesAll { return String(localized: "Paga algo con Apple Pay para comprobar.") }
        return String(localized: "Paga algo acercando el iPhone para comprobar.")
    }

    /// «Se anota solo», in «Cómo funciona».
    static var tutorial: String {
        if catchesAll {
            return String(localized: "Cada pago con Apple Pay llega por Atajos y se anota. El efectivo, con «+».")
        }
        return String(localized: "Cada pago que haces acercando el iPhone llega por Atajos y se anota. Lo demás, con «+».")
    }

    /// `.silent`: days after the guide, still nothing.
    static var silent: String {
        if catchesAll { return String(localized: "Si ya pagaste con Apple Pay, revísalo.") }
        return String(localized: "Si ya pagaste acercando el iPhone, revísalo.")
    }

    /// «Wallet sin conectar», on «Hoy».
    static var connectOnce: String {
        if catchesAll { return String(localized: "Cada pago con Apple Pay se anota solo.") }
        return String(localized: "Cada pago que haces acercando el iPhone se anota solo.")
    }

    /// The empty screen's first line.
    static var emptyLead: String {
        if catchesAll {
            return String(localized: "Cada pago con Apple Pay se puede anotar solo.")
        }
        return String(localized: "Cada pago que haces acercando el iPhone se puede anotar solo.")
    }
}

/// The notice under the carousel when the capture needs a look, or once, when the first payment
/// came by itself; nothing while all is well (H8, 2026-12-22). The payments the capture couldn't
/// write down have their own notice above it (`PendingPaymentsPanel`).
struct CaptureHealthRow: View {
    let health: CaptureHealth
    let openGuide: () -> Void
    /// «No uso Wallet»: turns «Avisar si no llegan pagos» off (`WalletWatch.key`), as Ajustes does.
    var ignoreWallet: (() -> Void)?

    @State private var askingOptOut = false

    /// Whether it has anything to say.
    static func shows(_ health: CaptureHealth) -> Bool {
        if case .first = health { return true }
        return !health.isRecent
    }

    /// When it needs attention it is a short sentence and what to do, not a shouted caption.
    private var warning: (title: String, detail: String, icon: String) {
        switch health {
        case .quiet(let days):
            let title = String(localized: "Sin pagos de Wallet desde hace \(days) días")
            return (title, CaptureCopy.quiet, "exclamationmark.circle")
        case .waiting:
            return (String(localized: "Esperando tu primer pago"), CaptureCopy.waiting, "hourglass")
        case .silent:
            return (String(localized: "El atajo no ha anotado nada"), CaptureCopy.silent, "exclamationmark.circle")
        case .first:
            return (firstTitle, String(localized: "Así se anotará cada uno."), "checkmark.circle")
        default:
            return (String(localized: "Wallet sin conectar"), CaptureCopy.connectOnce, "exclamationmark.circle")
        }
    }

    /// «Llegó tu primer pago solo: $47.50 en Oxxo», from what the automation saved with the
    /// first one, not the latest (a refund later that day read as the first payment). A first
    /// payment from before that was kept apart has no text: the title goes alone.
    private var firstTitle: String {
        // Put together in the iPhone's language now (`firstText`), not as it was kept.
        let text = CaptureArrival.firstText()
        if text.isEmpty { return String(localized: "Llegó tu primer pago solo") }
        return String(localized: "Llegó tu primer pago solo: \(text)")
    }

    /// «No uso Wallet» under the warnings that ask to connect or check it (2026-11-19): whoever
    /// pays only in cash or by card found the way to quiet them only in Ajustes. Not while
    /// waiting for the first payment, nor once one came.
    private var offersOptOut: Bool {
        guard ignoreWallet != nil else { return false }
        switch health {
        case .never, .silent, .quiet: return true
        case .waiting, .first, .recent: return false
        }
    }

    /// The words of the way to the guide (E5, 2026-12-22): it was only a chevron.
    private var actionTitle: String {
        switch health {
        case .never: String(localized: "Conectar")
        case .waiting: String(localized: "Abrir la guía")
        case .first: String(localized: "Ver la guía")
        default: String(localized: "Revisar")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                Image(systemName: warning.icon)
                    .foregroundStyle(Theme.brass)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(warning.title)
                        .font(.ticket(.bodyStrong))
                        .foregroundStyle(Theme.ink)
                    Text(warning.detail)
                        .font(.ticket(.footnote))
                        .foregroundStyle(Theme.muted)
                    actions
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.m)
        .padding(.top, Theme.Space.m)
        // The actions' 44 pt already bring their own air.
        .padding(.bottom, Theme.Space.xxs)
        .ticketPanel()
        .padding(.top, Theme.Space.xxl)
        .walletOptOut(isAsking: $askingOptOut) { ignoreWallet?() }
    }

    /// Side by side; one under the other with the largest text.
    private var actions: some View {
        AdaptiveStack(spacing: Theme.Space.xxl, stackedSpacing: Theme.Space.none) {
            Button(action: openGuide) {
                Text(actionTitle)
                    .font(.ticket(.footnoteStrong))
                    .foregroundStyle(Theme.brass)
                    .frame(minHeight: Theme.Size.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(warning.title + ". " + actionTitle)
            .accessibilityHint("Abre la guía del atajo")
            .accessibilityIdentifier("salud-captura")
            if offersOptOut {
                Button { askingOptOut = true } label: {
                    Text("No uso Wallet")
                        .font(.ticket(.footnote))
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: Theme.Size.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Deja de pedirte que conectes Wallet")
                .accessibilityIdentifier("salud-no-uso-wallet")
            }
        }
    }
}

/// «No uso Wallet», asked once before it is done, saying where to turn it back on: the same
/// switch as Ajustes' «Avisar si no llegan pagos» (2026-11-19). On «Hoy»'s warning and on the
/// empty screen's Wallet card.
private struct WalletOptOut: ViewModifier {
    @Binding var isAsking: Bool
    let confirm: () -> Void

    func body(content: Content) -> some View {
        content.alert("¿No usas Wallet?", isPresented: $isAsking) {
            Button("No uso Wallet", action: confirm)
            Button("Seguir con el aviso", role: .cancel) {}
        } message: {
            // «Más › Ajustes» with VoiceOver (`MenuPath`): an alert can't show one and say another.
            Text(MenuPath.forAlert(String(localized: "«Hoy» dejará de pedirte que lo conectes. Para volver a verlo, enciende «Avisar si no llegan pagos» en «··· › Ajustes».")))
        }
    }
}

extension View {
    /// Asks «¿No usas Wallet?» while `isAsking`, and calls `confirm` on «No uso Wallet».
    func walletOptOut(isAsking: Binding<Bool>, confirm: @escaping () -> Void) -> some View {
        modifier(WalletOptOut(isAsking: isAsking, confirm: confirm))
    }
}

/// The payments the capture received and couldn't write down (`UnreadNotice`): how many, and
/// each one with «Anotar» and «Descartar». It stays until the person deals with them; a payment
/// that comes in right after does not take it away (2026-11-11). On «Hoy», with or without
/// expenses. One is shown as it is; several fold under their count and open with a tap.
struct PendingPaymentsPanel: View {
    let pending: [PendingPayment]
    /// «Anotar»: opens the sheet of a new expense for this payment.
    let log: (PendingPayment) -> Void
    let discard: (PendingPayment) -> Void
    let discardAll: () -> Void
    let openGuide: () -> Void

    @State private var expanded = false
    @State private var asking: Discard?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// In several lines, one action ran into the next.
    private var actionAir: CGFloat { typeSize.isAccessibilitySize ? Theme.Space.m : Theme.Space.none }
    @ScaledMetric(relativeTo: .body) private var glyphWidth: CGFloat = Theme.Size.glyph
    /// One column for the icons of its actions: the envelope is wider and pushed its words out of line.
    @ScaledMetric(relativeTo: .footnote) private var actionIcon: CGFloat = Theme.Size.iconColumnNarrow

    /// What «Descartar» is asked about: one payment, or all of them.
    private enum Discard: Identifiable {
        case one(PendingPayment)
        case all(count: Int)

        var id: String {
            switch self {
            case .one(let payment): payment.id.uuidString
            case .all: "todos"
            }
        }
    }

    private var folds: Bool { pending.count > 1 }
    private var showsList: Bool { !folds || expanded }
    /// A notice that didn't read usually means the automation is wired wrong.
    private var hasUnread: Bool { pending.contains { $0.kind == .unread } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            if folds {
                Button {
                    withAnimation(Theme.Motion.animation(expanded ? Theme.Motion.foldAway : Theme.Motion.fold, reduceMotion: reduceMotion)) {
                        expanded.toggle()
                    }
                } label: {
                    header
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pagos-pendientes")
                .accessibilityValue(listState)
                .accessibilityHint(listHint)
            } else {
                header
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("pagos-pendientes")
            }
            if showsList {
                ForEach(pending) { row($0).movesAsOne().transition(.unfold) }
                if hasUnread || folds { footer.movesAsOne().transition(.unfold) }
                report.movesAsOne().transition(.unfold)
            }
        }
        .labelReservedIconWidth(actionIcon)
        .padding(.horizontal, Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ticketPanel()
        .padding(.vertical, Theme.Space.s)
        .confirmsRemoval(of: $asking, question: question) { asked in
            switch asked {
            case .one(let payment): discard(payment)
            case .all: discardAll()
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Theme.brass)
                .frame(width: glyphWidth, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                Text(PendingPayments.title(for: pending))
                    .font(.ticket(.footnoteStrong))
                    .foregroundStyle(Theme.ink)
                Text(lead)
                    .font(.ticket(.detail))
                    .foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            if folds {
                RowChevron(.folds(expanded))
            }
        }
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Under the count: what to do about them.
    private var lead: String {
        if !folds { return String(localized: "No está en tus gastos. Anótalo o descártalo.") }
        if expanded { return String(localized: "No están en tus gastos. Anótalos o descártalos.") }
        return String(localized: "No están en tus gastos. Toca para verlos.")
    }

    /// Whether the folded list is open, for VoiceOver.
    private var listState: String {
        if expanded { return String(localized: "Lista abierta") }
        return String(localized: "Lista cerrada")
    }

    /// What a tap on the folded header does, for VoiceOver.
    private var listHint: String {
        if expanded { return String(localized: "Oculta los pagos") }
        return String(localized: "Muestra los pagos para anotarlos o descartarlos")
    }

    private func row(_ payment: PendingPayment) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                Text(Self.name(payment))
                    .font(.ticket(.bodyMedium))
                    .foregroundStyle(Theme.ink)
                Text(Self.detail(payment))
                    .font(.ticket(.detail))
                    .foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Theme.Space.m)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.spoken(payment))
            AdaptiveStack(spacing: Theme.Space.xl) {
                Button { log(payment) } label: {
                    LinkActionLabel("Anotar", systemImage: "plus", alignment: .leading, fillsWidth: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pendiente-anotar")
                .accessibilityLabel("Anotar \(Self.name(payment))")
                .accessibilityHint("Abre la hoja de gasto nuevo")
                SecondaryButton("Descartar", identifier: "pendiente-descartar") { asking = .one(payment) }
                    .accessibilityLabel("Descartar \(Self.name(payment))")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Perforation() }
    }

    /// What goes for all of them: the way to the guide when a notice didn't read, and
    /// «Descartar todos» when there are several.
    private var footer: some View {
        AdaptiveStack(spacing: Theme.Space.xl) {
            if hasUnread {
                Button(action: openGuide) {
                    LinkActionLabel("Revisar el atajo", systemImage: "wallet.pass", alignment: .leading, fillsWidth: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pendientes-revisar-atajo")
                .accessibilityHint("Abre la guía del atajo")
            }
            if folds {
                SecondaryButton("Descartar todos", identifier: "pendientes-descartar-todos") {
                    asking = .all(count: pending.count)
                }
            }
        }
        .padding(.vertical, actionAir)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Perforation() }
    }

    private var report: some View {
        ReportButton(identifier: "pendientes-reportar") {
            LinkActionLabel("Algo no se anotó bien", systemImage: "envelope", alignment: .leading, fillsWidth: false)
        }
        .buttonStyle(.plain)
        .padding(.vertical, actionAir)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Perforation() }
    }

    private func question(_ asked: Discard) -> TicketQuestion {
        switch asked {
        case .one(let payment):
            TicketQuestion(title: String(localized: "¿Descartar este pago?"), name: payment.display,
                           detail: Self.detail(payment),
                           note: String(localized: "No se anotará en tus gastos. No se puede deshacer."),
                           verb: String(localized: "Descartar"))
        case .all(let count):
            TicketQuestion(title: String(localized: "¿Descartar los \(count) pagos?"),
                           note: String(localized: "Ninguno se anotará en tus gastos. No se puede deshacer."),
                           verb: String(localized: "Descartar todos"))
        }
    }

    /// A notice that didn't read is quoted, as it arrived; a payment that did is said plainly.
    static func name(_ payment: PendingPayment) -> String {
        let text = payment.display
        if payment.kind == .unread { return String(localized: "«\(text)»", comment: "A Wallet notice quoted as it arrived") }
        return text
    }

    /// «Llegó sin monto · hace 2 h», «No se pudo guardar · hace 10 min».
    static func detail(_ payment: PendingPayment) -> String {
        let when = AppClock.relative(payment.date, abbreviated: true)
        if payment.kind == .unread { return String(localized: "Llegó sin monto · \(when)") }
        return String(localized: "No se pudo guardar · \(when)")
    }

    /// The whole row in one sentence, for VoiceOver.
    static func spoken(_ payment: PendingPayment) -> String {
        let when = AppClock.relative(payment.date)
        let text = payment.display
        if payment.kind == .unread { return String(localized: "Aviso de Wallet sin monto: \(text), \(when).") }
        return String(localized: "Pago que no se pudo guardar: \(text), \(when).")
    }
}

#Preview("Pagos pendientes") {
    let now = AppClock.now
    return VStack(spacing: Theme.Space.xl) {
        PendingPaymentsPanel(
            pending: [PendingPayment(kind: .unsaved, text: "$319 en Google", date: now.addingTimeInterval(-600))],
            log: { _ in }, discard: { _ in }, discardAll: {}, openGuide: {})
        PendingPaymentsPanel(
            pending: [PendingPayment(kind: .unread, text: "Google", date: now.addingTimeInterval(-7200)),
                      PendingPayment(kind: .unread, text: "Tienda", date: now.addingTimeInterval(-86_400))],
            log: { _ in }, discard: { _ in }, discardAll: {}, openGuide: {})
    }
    .padding(Theme.Space.screen)
    .ticketPreview()
}
