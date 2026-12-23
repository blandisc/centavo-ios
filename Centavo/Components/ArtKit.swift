import SwiftUI

// What the app's drawings share (the tutorial's, the welcome's): each is a Canvas driven by a clock,
// drawn in a small design space and scaled to fit. They play once and rest, and never bounce; with
// «Reducir movimiento» each one stands still at its end.

/// Smooth in and out, no overshoot.
func artEase(_ x: Double) -> Double {
    let t = min(max(x, 0), 1)
    return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
}

/// How far along `t` is between `from` and `to`, eased.
func artSpan(_ t: Double, _ from: Double, _ to: Double) -> Double { artEase((t - from) / (to - from)) }

/// The design space of a drawing, scaled into the space it was given and centered.
func artFit(_ context: inout GraphicsContext, _ size: CGSize, design: CGSize) {
    let scale = min(size.width / design.width, size.height / design.height)
    context.translateBy(x: (size.width - design.width * scale) / 2, y: (size.height - design.height * scale) / 2)
    context.scaleBy(x: scale, y: scale)
}

enum ArtGeo {
    static let hair: CGFloat = 1.3
    static let line: CGFloat = 1.6
    static let bold: CGFloat = 3
    static let cellCorner: CGFloat = 1.5
    static let dash: [CGFloat] = [3, 3]
    static let ring: [CGFloat] = [5, 6]
    static let soft: Double = 0.18
    static let glow: Double = 0.14
}

func artStroke(_ color: Color, _ lw: CGFloat = ArtGeo.hair, dash: [CGFloat] = []) -> StrokeStyle {
    StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round, dash: dash)
}

func artCell(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
    Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: ArtGeo.cellCorner)
}

/// A clock that plays once from when the view appears: `seconds` since, then still at `until`.
/// Still from the start (at `until`) with reduced motion, Low Power Mode or in the UI tests.
struct PlayOnceClock<Content: View>: View {
    let until: Double
    @ViewBuilder let content: (Double) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = AppClock.now
    @State private var played = false

    private var still: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) || played }

    var body: some View {
        TimelineView(.animation(minimumInterval: Theme.Motion.Art.frameInterval, paused: still)) { context in
            content(still ? until : min(context.date.timeIntervalSince(start), until))
        }
        .onAppear { start = AppClock.now }
        // Gone still halfway (low power on), it stays at its end: turning it off again never
        // jumps back into the middle (second audit, 2026-11-02).
        .onChange(of: MotionPolicy.isStill(reduceMotion: reduceMotion)) { _, now in if now { played = true } }
        .task {
            try? await Task.sleep(for: .seconds(until))
            played = true
        }
    }
}
