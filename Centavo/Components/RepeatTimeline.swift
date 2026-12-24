import CentavoCore
import SwiftUI

/// The charges to come of an expense that repeats, on one line: this one with its category's icon,
/// then the next ones with their day (RE1, 2026-12-24). A solid line writes itself down; a dashed
/// one, with hollow dots, waits for the payment. The more often it comes, the more of them show.
///
///     RepeatTimeline(start: date, next: dates, how: .payment, icon: "dumbbell", color: tint)
struct RepeatTimeline: View {
    /// This expense's own day.
    let start: Date
    let next: [Date]
    let how: HowNoted
    let icon: String
    var color: Color?

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var tile = Theme.Size.rowTile
    @ScaledMetric(relativeTo: .body) private var dot = Theme.Size.timelineDot

    /// How many to come are drawn: enough to see the rhythm, few enough to read each day on the
    /// smallest iPhone.
    static func count(for rule: RepeatRule) -> Int {
        switch rule {
        case .weeks(1): 4
        case .weeks, .semimonthly, .months(1): 3
        case .months(let n): n >= 12 ? 2 : 3
        }
    }

    /// From the middle of the first stop to its tile's edge: the line starts there.
    private var firstInset: CGFloat { tile / 2 }
    private var tint: Color { color ?? Theme.brassMid }
    private var waits: Bool { how == .payment }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(Array(next.enumerated()), id: \.offset) { _, date in
                        HStack(spacing: Theme.Space.s) {
                            mark
                            Text(date.formatted(.dateTime.day().month(.wide).year()))
                                .font(.ticket(.detail))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: Theme.Space.none) {
                    stop(start, isFirst: true)
                    ForEach(Array(next.enumerated()), id: \.offset) { _, date in
                        stop(date, isFirst: false)
                            .transition(.opacity)
                    }
                }
                .background(alignment: .top) { line }
            }
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("proximos-cobros-\(how.rawValue)")
    }

    private func stop(_ date: Date, isFirst: Bool) -> some View {
        VStack(spacing: Theme.Space.xs) {
            Group {
                if isFirst {
                    CategoryIconTile(icon: icon, color: tint, background: Theme.raised)
                } else {
                    mark
                }
            }
            .frame(height: tile)
            VStack(spacing: Theme.Space.none) {
                Text(date.formatted(.dateTime.day()))
                    .font(.ticket(.bodyStrong))
                    .foregroundStyle(isFirst ? Theme.muted : Theme.ink)
                Text(month(of: date))
                    .font(.ticket(.detail))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(Theme.MinimumScale.text)
            .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    /// One line under every stop: drawn by pieces, its dashes didn't meet between two of them.
    private var line: some View {
        let path = StopsLine(stops: next.count + 1, inset: firstInset)
        return ZStack {
            path.stroke(tint, style: StrokeStyle(lineWidth: Theme.Stroke.strong))
                .opacity(waits ? Theme.Opacity.hidden : Theme.Opacity.visible)
            path.stroke(tint, style: StrokeStyle(lineWidth: Theme.Stroke.emphasis, dash: Theme.Dash.perforation))
                .opacity(waits ? Theme.Opacity.visible : Theme.Opacity.hidden)
        }
        .frame(height: tile)
    }

    /// Filled, the app writes it down; hollow, it is a place kept for the payment.
    private var mark: some View {
        ZStack {
            Circle().fill(waits ? Theme.surface : tint)
            Circle().strokeBorder(tint, lineWidth: Theme.Stroke.strong)
        }
        .frame(width: dot, height: dot)
    }

    /// «ene», and its year once it is another one than the charge before could be told by: «dic 27».
    private func month(of date: Date) -> String {
        let far = (next.last?.timeIntervalSince(start) ?? 0) > Self.yearAndAHalf
        return far ? date.formatted(.dateTime.month(.abbreviated).year(.twoDigits)) : date.formatted(.dateTime.month(.abbreviated))
    }

    private static let yearAndAHalf: TimeInterval = 548 * 24 * 60 * 60

    private var spoken: String {
        let days = next.map { $0.formatted(.dateTime.day().month(.wide).year()) }.formatted(.list(type: .and))
        return String(localized: "Próximos cobros: \(days)")
    }
}

/// A line across the middle of its frame.
/// From the first stop's tile to the middle of the last, all of the same width.
private struct StopsLine: Shape {
    let stops: Int
    /// From the middle of the first stop to where the line starts: it doesn't show under its wash.
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let half = rect.width / CGFloat(max(stops, 1)) / 2
        return Path { path in
            guard stops > 1 else { return }
            path.move(to: CGPoint(x: rect.minX + half + inset, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - half, y: rect.midY))
        }
    }
}

#Preview("Próximos cobros") {
    let start = Date(timeIntervalSince1970: 1_797_076_800)
    return VStack(spacing: Theme.Space.l) {
        ForEach([RepeatRule.weeks(1), .semimonthly, .monthly, .months(12)], id: \.stored) { rule in
            let next = RecurringSchedule.upcoming(RepeatTimeline.count(for: rule), rule: rule, anchor: start, now: start)
            RepeatTimeline(start: start, next: next, how: rule == .monthly ? .alone : .payment,
                           icon: "dumbbell", color: Theme.brass)
        }
    }
    .padding(Theme.Space.l)
    .ticketPreview()
}
