import CentavoCore
import SwiftUI
import UserNotifications

/// «Avisarme antes», the row (AV-A, 2026-12-24).
struct NoticeToggle: View {
    @Binding var isOn: Bool
    /// Among the facts of a charge it is said as they are, not as a form's field.
    var isFact = false

    var body: some View {
        Toggle(isOn: $isOn) {
            if isFact {
                Text("Avisarme antes").font(.ticket(.body)).foregroundStyle(Theme.ink)
            } else {
                SectionLabel("Avisarme antes")
            }
        }
            .tint(Theme.brass)
            .accessibilityIdentifier("avisarme-antes")
    }
}

/// What it does, said under it: the day it sounds, or what it lacks to sound.
struct NoticeHint: View {
    let isOn: Bool
    let rule: RepeatRule
    let next: ChargeNotices.Next?
    /// In a sheet still to be saved, the permission comes with «Guardar».
    var asksOnSave = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var access: ChargeNotices.Access?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.none) {
            if isOn, access == .denied {
                WarningText("Los avisos están apagados para Al día en Ajustes del iPhone.")
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: { LinkActionLabel("Abrir Ajustes", alignment: .leading) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("avisos-ajustes")
            } else if isOn, access == .unasked, !asksOnSave {
                // Turned on in the other iPhone: this one was never asked.
                WarningText("Falta tu permiso para que este iPhone te avise.")
                Button { Task { await ChargeNotices.ask() } } label: { LinkActionLabel("Permitir avisos", alignment: .leading) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("avisos-permitir")
            } else {
                HintText(hint)
            }
        }
        .task(id: scenePhase) { access = await ChargeNotices.access() }
        .onReceive(NotificationCenter.default.publisher(for: ChargeNotices.accessChanged)) { _ in
            Task { access = await ChargeNotices.access() }
        }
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
        let when = isFar ? day.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale.current)).replacingOccurrences(of: ".", with: "")
            : SubscriptionWords.dayInSentence(day)
        var told = switch next.lead {
        case 0: String(localized: "El próximo aviso llega el mismo día: \(when), 9 a. m.")
        case 1: String(localized: "El próximo aviso llega un día antes: \(when), 9 a. m.")
        default: String(localized: "El próximo aviso llega una semana antes: \(when), 9 a. m.")
        }
        if isYearly, next.lead < ChargeReminders.lead(for: rule) { told += " " + String(localized: "Los siguientes, una semana antes.") }
        return told + " " + String(localized: "Si usas Al día en dos iPhone, puede sonar en los dos.")
    }
}

/// Both, in a sheet that saves.
struct NoticeSection: View {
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
