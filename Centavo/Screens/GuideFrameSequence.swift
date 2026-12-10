import SwiftUI

/// A step's pictures, one under the other, each with its instruction right above it: a
/// still picture per action reads better than a loop that moves on before you are done.
///
/// Out of `GuideFrames.swift` (2026-12-09): that file draws Atajos and the lint leaves its
/// numbers alone, but the numbers and captions here are Al día's own, so they use its tokens
/// (the caption was a fixed 15 pt, the same as `.bodyStrong` and `.body`).
struct GuideFrameSequence: View {
    let frames: [GuideFrame]

    @ScaledMetric(relativeTo: .body) private var badge = Theme.Size.stepBadge

    var body: some View {
        let numbered = frames.filter { !$0.isResult }.count > 1
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            ForEach(Array(frames.enumerated()), id: \.element.id) { index, frame in
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    caption(frame, number: numbered ? index + 1 : nil)
                    // A picture of another app: it grows a little with the text, then stops.
                    GuideFramePhoto(frame: frame)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// The action in words, led by its number (or a check for what it should look like).
    private func caption(_ frame: GuideFrame, number: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            if frame.isResult {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.brass)
                    .accessibilityHidden(true)
            } else if let number {
                Text("\(number)")
                    .font(.ticket(.bodyStrong))
                    .foregroundStyle(Theme.onBrass)
                    .frame(minWidth: badge, minHeight: badge)
                    .background(Theme.brass, in: Circle())
                    .accessibilityHidden(true)
            }
            // Ink for results too: gray read poorly in the research (2026-10-29).
            Text(frame.caption)
                .font(.ticket(frame.isResult ? .body : .bodyStrong))
                .foregroundStyle(Theme.ink)
                .lineSpacing(Theme.Space.guideLine)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
