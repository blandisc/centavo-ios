import CentavoCore
import SwiftUI

/// «Se repite» in the expense sheet, in view and not behind «Más detalles» (RE1, 2026-12-24): how
/// often, the charges to come, and the one question that matters, «¿Cómo se anota?».
struct RepeatSection: View {
    @Binding var repeats: Bool
    @Binding var how: HowNoted
    @Binding var rule: RepeatRule
    @Binding var takesEarlier: Bool
    @Binding var notice: NoticeChoice
    let facts: Facts

    /// What the sheet knows of the expense, as it is being typed.
    struct Facts: Equatable {
        /// The day it counts from.
        var date: Date
        /// The day of the month asked for, when the date had to fall earlier.
        var day: Int?
        /// The day of the charge it paid, when it was paid on another.
        var due: Date?
        var anchor: Date { due ?? date }
        var icon = "tag"
        var color: Color?
        /// Money back repeats only by itself: there is no payment to wait for.
        var isRefund = false
        /// Older payments of the same place, offered to join.
        var earlier: [Date] = []
        /// Something that repeats already has this name.
        var takenName: String?
        /// The day of the first charge of one already repeating: its amount is that charge's.
        var firstCharge: Date?
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shownHow: HowNoted { facts.isRefund ? .alone : how }

    private var next: [Date] {
        RecurringSchedule.upcoming(RepeatTimeline.count(for: rule), rule: rule, anchor: facts.anchor, day: facts.day, now: AppClock.now)
    }

    var body: some View {
        Section {
            Toggle(isOn: $repeats.animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion))) {
                SectionLabel("Se repite")
            }
            .tint(Theme.brass)
            .accessibilityIdentifier("se-repite")
            if repeats {
                RepeatRulePicker(rule: $rule, offersYear: true)
                RepeatTimeline(start: facts.date, next: next, how: shownHow, icon: facts.icon, color: facts.color)
                    .animation(Theme.Motion.animation(Theme.Motion.fold, reduceMotion: reduceMotion), value: rule)
                    .animation(Theme.Motion.animation(Theme.Motion.quick, reduceMotion: reduceMotion), value: shownHow)
            }
        } footer: {
            if repeats, let name = facts.takenName {
                WarningText("Ya tienes un cobro que se llama «\(name)». Si es el mismo, apaga «Se repite» aquí para no tenerlo dos veces.")
                    .accessibilityIdentifier("cobro-ya-existe")
            }
        }
        .listRowBackground(Theme.surface)
        if repeats {
            HowNotedSection(how: $how, takesEarlier: $takesEarlier, rule: rule, facts: facts)
            // Money back is not charged.
            if !facts.isRefund {
                NoticeSection(notice: $notice, rule: rule, anchor: facts.anchor, day: facts.day)
                    .id(NoticeSection.row)
            }
        }
    }
}

/// «¿Cómo se anota?»: two rows, one chosen. The same question in the expense and in a new charge.
struct HowNotedSection: View {
    @Binding var how: HowNoted
    @Binding var takesEarlier: Bool
    let rule: RepeatRule
    let facts: RepeatSection.Facts
    @AppStorage(BudgetStore.key) private var storedBudget = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Section {
            if !facts.isRefund {
                option(.payment, icon: "wallet.pass", title: Self.waitsTitle,
                       detail: Self.waitsDetail)
                option(.alone, icon: "calendar.badge.clock", title: FixedWording.alone(rule, from: facts.anchor, day: facts.day),
                       detail: Self.aloneDetail)
                if how == .payment, let first = facts.earlier.first {
                    Toggle(isOn: $takesEarlier) {
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text(earlierTitle).font(.ticket(.body)).foregroundStyle(Theme.ink)
                            Text("Desde el \(first.formatted(.dateTime.day().month(.wide).year()))")
                                .font(.ticket(.detail)).foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.brass)
                    .accessibilityIdentifier("juntar-anteriores")
                }
            }
        } header: {
            if !facts.isRefund { Text("¿Cómo se anota?").ticketCaption() }
        } footer: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HintText(hint)
                if let first = facts.firstCharge, facts.isRefund || how == .alone {
                    // The original is the first charge too: its amount is that charge's.
                    let day = first.formatted(.dateTime.day().month(.wide).locale(Locale.current).sayingYear(of: first))
                    HintText("Cambiar el monto cambia también el primer cobro, del \(day). Para un aumento, deja de repetir este y agrega uno nuevo.")
                }
            }
        }
        .listRowBackground(Theme.surface)
    }

    static var waitsTitle: String { String(localized: "Cuando llegue mi pago") }
    static var waitsDetail: String { String(localized: "Lo pago con tarjeta en Wallet") }
    static var aloneDetail: String { String(localized: "Renta, efectivo, transferencia") }

    private var hint: String {
        let hasBudget = BudgetStore.amount(from: storedBudget) != nil
        if how == .payment, !facts.isRefund { return FixedWording.waits(hasBudget: hasBudget) }
        return FixedWording.writesItself(rule, from: facts.anchor, day: facts.day, hasBudget: hasBudget)
    }

    private var earlierTitle: String {
        let count = facts.earlier.count
        if count == 1 { return String(localized: "Juntar también el pago anterior") }
        return String(localized: "Juntar también los \(count) pagos anteriores")
    }

    private func optionTitle(_ title: String) -> some View {
        Text(title).font(.ticket(.body)).foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func optionDetail(_ detail: String) -> some View {
        Text(detail).font(.ticket(.detail)).foregroundStyle(Theme.muted)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chosenMark(_ value: HowNoted) -> some View {
        Image(systemName: "checkmark")
            .font(Theme.Symbol.regular)
            .foregroundStyle(Theme.brass)
            .opacity(how == value ? Theme.Opacity.visible : Theme.Opacity.hidden)
            .accessibilityHidden(true)
    }

    /// It changes at once, with a light tap, like the category tiles.
    private func option(_ value: HowNoted, icon: String, title: String, detail: String) -> some View {
        Button { how = value } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    // No icon, and the mark only beside the title: with their columns the words broke in
                    // two (`LargeTypeWordsTests`).
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                            optionTitle(title)
                            chosenMark(value)
                        }
                        optionDetail(detail)
                    }
                } else {
                    HStack(spacing: Theme.Space.m) {
                        HowNotedIcon(icon: icon, chosen: how == value)
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            optionTitle(title)
                            optionDetail(detail)
                        }
                        chosenMark(value)
                    }
                }
            }
            .frame(minHeight: Theme.Size.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(how == value ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("como-se-anota-\(value.rawValue)")
        .sensoryFeedback(.selection, trigger: how == value) { _, new in new }
    }
}

private struct HowNotedIcon: View {
    let icon: String
    let chosen: Bool
    @ScaledMetric(relativeTo: .body) private var column = Theme.Size.iconColumn

    var body: some View {
        Image(systemName: icon)
            .foregroundStyle(chosen ? Theme.brass : Theme.muted)
            .frame(width: column)
            .accessibilityHidden(true)
    }
}
