import CentavoCore
import SwiftUI

/// How often a fixed expense comes back: every N weeks, every quincena (15th and last day) or
/// every N months. The day is the first charge's own.
struct RepeatRulePicker: View {
    @Binding var rule: RepeatRule
    /// «Año» as one more choice, for what is charged once a year: a subscription (2026-12-24). It is
    /// saved as 12 months, the same as counting them one by one.
    var offersYear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Choice: Hashable {
        case kind(RepeatRule.Kind), year
    }

    private var isYearly: Bool { offersYear && rule == .months(12) }

    private var choice: Binding<Choice> {
        Binding(get: { isYearly ? .year : .kind(rule.kind) }, set: { new in
            switch new {
            case .year: rule = .months(12)
            case .kind(let kind): rule = RepeatRule(kind: kind, count: 1)
            }
        })
    }

    private var count: Binding<Int> {
        Binding(get: { rule.count }, set: { rule = RepeatRule(kind: rule.kind, count: $0) })
    }

    private var countText: String {
        switch (rule.kind, rule.count) {
        case (.weeks, 1): String(localized: "Cada semana")
        case (.weeks, let n): String(localized: "Cada \(n) semanas")
        case (.months, 1): String(localized: "Cada mes")
        case (.months, let n): String(localized: "Cada \(n) meses")
        case (.semimonthly, _): String(localized: "Cada quincena")
        }
    }

    var body: some View {
        Picker("Frecuencia", selection: choice.animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion))) {
            Text("Semana").tag(Choice.kind(.weeks))
            Text("Quincena").tag(Choice.kind(.semimonthly))
            Text("Mes").tag(Choice.kind(.months))
            if offersYear { Text("Año").tag(Choice.year) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("frecuencia")
        if rule.kind != .semimonthly, !isYearly {
            Stepper(value: count, in: 1...(offersYear && rule.kind == .months ? 11 : 12)) {
                SectionLabel(countText)
            }
            .accessibilityIdentifier("cada-cuanto")
        }
    }
}

/// The sentences that say how a fixed expense works, the same in every sheet.
enum FixedWording {
    /// «Solo, cada día 12», the answer that needs no payment to arrive.
    static func alone(_ rule: RepeatRule, from date: Date, day: Int? = nil) -> String {
        let onDay = day ?? Calendar.current.component(.day, from: date)
        if rule == .monthly, onDay < RepeatRule.lastDayOfMonth { return String(localized: "Solo, cada día \(onDay)") }
        return String(localized: "Solo, \(rule.describe(anchor: date, day: day))")
    }

    /// «Al día lo anota cada lunes, sin que hagas nada.», and with a budget what that does to it.
    /// `day`: the day of the month asked for, when the date had to fall earlier («31» in a
    /// 30-day month): said as «el último día», as it repeats.
    static func writesItself(_ rule: RepeatRule, from date: Date, day: Int? = nil, hasBudget: Bool) -> String {
        withSetApart(String(localized: "Al día lo anota \(rule.describe(anchor: date, day: day)), sin que hagas nada."), hasBudget)
    }

    /// The other answer.
    static func waits(hasBudget: Bool) -> String {
        withSetApart(String(localized: "Al día lo reconoce cuando llega. Si no llega, te pregunta."), hasBudget)
    }

    /// Without a budget there is no «Hoy puedes gastar» to set anything apart from.
    private static func withSetApart(_ text: String, _ hasBudget: Bool) -> String {
        guard hasBudget else { return text }
        return text + " " + String(localized: "Lo que falta del mes se aparta de «Hoy puedes gastar».")
    }

    /// «Cada lunes», on its own.
    static func when(_ rule: RepeatRule, from date: Date, day: Int? = nil) -> String {
        let when = rule.describe(anchor: date, day: day)
        return when.prefix(1).uppercased() + when.dropFirst()
    }
}
