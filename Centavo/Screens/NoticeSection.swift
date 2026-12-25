import CentavoCore
import SwiftUI
import UserNotifications

/// «Avisarme antes», the row (AV-A, 2026-12-24).
struct NoticeToggle: View {
    @Binding var isOn: Bool
    /// Among the facts of a charge it is said as they are, not as a form's field.
    var isFact = false
    @State private var access: ChargeNotices.Access?

    var body: some View {
        // Denied, a tap turns what was chosen: on, it says what it lacks; again, it is forgotten.
        Toggle(isOn: Binding(get: { ChargeNotices.works(isOn: isOn, access: access) },
                             set: { isOn = access == .denied ? !isOn : $0 })) {
            if isFact {
                Text("Avisarme antes").font(.ticket(.body)).foregroundStyle(Theme.ink)
            } else {
                SectionLabel("Avisarme antes")
            }
        }
            .tint(Theme.brass)
            .accessibilityIdentifier("avisarme-antes")
            .tracksNoticeAccess($access)
    }
}

/// The permission is off: said, with the way to turn it on.
struct NoticesOffNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            NoticesOffText()
            NoticesOffLink()
        }
    }
}

/// Its two halves, each a row of its own in a card.
struct NoticesOffText: View {
    var body: some View { WarningText("Los avisos están apagados para Al día en Ajustes del iPhone.") }
}

struct NoticesOffLink: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        } label: { LinkActionLabel("Abrir Ajustes", alignment: .leading) }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("avisos-ajustes")
    }
}

extension View {
    /// Whether this iPhone lets the app tell, read again on coming back from Ajustes.
    func tracksNoticeAccess(_ access: Binding<ChargeNotices.Access?>) -> some View { modifier(NoticeAccess(access: access)) }
}

private struct NoticeAccess: ViewModifier {
    @Binding var access: ChargeNotices.Access?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) { access = await ChargeNotices.access() }
            .onReceive(NotificationCenter.default.publisher(for: ChargeNotices.accessChanged)) { _ in
                Task { access = await ChargeNotices.access() }
            }
    }
}

/// What it does, said under it: the day it sounds, or what it lacks to sound.
struct NoticeHint: View {
    let isOn: Bool
    let rule: RepeatRule
    let next: ChargeNotices.Next?
    /// In a sheet still to be saved, the permission comes with «Guardar».
    var asksOnSave = false

    @State private var access: ChargeNotices.Access?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            if isOn, access == .denied {
                NoticesOffNote()
            } else if isOn, access == .unasked, !asksOnSave {
                // Turned on in the other iPhone: this one was never asked.
                WarningText("Falta tu permiso para que este iPhone te avise.")
                Button { Task { await ChargeNotices.ask() } } label: { LinkActionLabel("Permitir avisos", alignment: .leading) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("avisos-permitir")
            } else {
                HintText(hint).movesAsOne()
            }
        }
        .tracksNoticeAccess($access)
    }

    /// Ten months.
    private static let farAway: TimeInterval = 300 * 86_400

    private var hint: String {
        let isYearly = ChargeReminders.isYearly(rule)
        guard isOn, let next else {
            return isYearly ? String(localized: "Te avisa una semana antes, a las 9 de la mañana.")
                : String(localized: "Te avisa un día antes, a las 9 de la mañana.")
        }
        // Nearly a year away, «19 dic» read as the one that just went by.
        let day = next.day
        let isFar = day.timeIntervalSince(AppClock.now) > Self.farAway
        let date = isFar ? SubscriptionWords.yearDay(day) : SubscriptionWords.dayInSentence(day)
        // The day and the hour each in one piece: they broke across two lines.
        let when = SubscriptionWords.unbroken(date) + ", " + SubscriptionWords.unbroken(String(localized: "9 a. m."))
        let told = switch next.lead {
        case 0: String(localized: "Próximo aviso: \(when).").withSingleStops
        case 1: String(localized: "Próximo aviso: \(when), un día antes.")
        default: String(localized: "Próximo aviso: \(when), una semana antes.")
        }
        guard isYearly, next.lead < ChargeReminders.lead(for: rule) else { return told }
        return told + " " + String(localized: "Los siguientes, una semana antes.")
    }
}

/// Both, in a sheet that saves.
struct NoticeSection: View {
    /// Where a form scrolls to so it is in view (`opensAtNotice`).
    static let row = "aviso"

    @Binding var notice: NoticeChoice
    let rule: RepeatRule
    /// The day it counts from, and the day of the month asked for.
    let anchor: Date
    let day: Int?

    var body: some View {
        let isOn = notice.isOn(rule)
        Section {
            NoticeToggle(isOn: Binding(get: { isOn }, set: { new in
                notice.chosen = new
                if new { Task { await ChargeNotices.ask() } }
            }))
        } footer: {
            let next = ChargeNotices.next(rule: rule, from: anchor, day: day, since: notice.since(rule, anchor: anchor))
            NoticeHint(isOn: isOn, rule: rule, next: next, asksOnSave: true)
        }
        .listRowBackground(Theme.surface)
    }
}

/// Asked for from «Novedades», «Avisarme antes» comes into view: in an expense it is under what the
/// expense is and how it repeats, and it opened at its top without a word (2026-12-25).
struct ShowsNotice: ViewModifier {
    @Environment(\.opensAtNotice) private var opensAtNotice

    func body(content: Content) -> some View {
        ScrollViewReader { form in
            content.task {
                guard opensAtNotice else { return }
                // Once the expense is read and its rows are there.
                try? await Task.sleep(for: .seconds(Theme.Motion.Onboarding.pageSettle))
                form.scrollTo(NoticeSection.row, anchor: .center)
            }
        }
    }
}
