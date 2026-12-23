import SwiftUI

// The two drawings beside the app's own pieces: a payment with the iPhone (the welcome) and the
// nightly backup («Cómo funciona»). Lines, brass and little else (`ArtKit`); each plays once and
// rests at its end. No real shop or bank in them (owner, 2026-12-22).

private func artText(_ text: String, _ size: CGFloat, _ color: Color, strong: Bool = false) -> Text {
    Text(text)
        .font(.custom(strong ? "IBMPlexMono-SemiBold" : "IBMPlexMono-Regular", fixedSize: size))
        .foregroundStyle(color)
}

/// The iPhone turns and comes up to the terminal, light crosses its card, the waves go out, the
/// check draws itself and the terminal says «Aprobado» (O10, 2026-12-23).
struct PayArt: View {
    let amount: String
    /// Seconds since it started; at `Theme.Motion.Onboarding.pay` it rests.
    let seconds: Double

    private static let design = CGSize(width: 342, height: 262)
    private static let middle: CGFloat = 171

    var body: some View {
        Canvas { context, size in
            var c = context
            artFit(&c, size, design: Self.design)
            terminal(&c)
            waves(&c)
            phone(&c)
        }
        .accessibilityHidden(true)
    }

    private func terminal(_ c: inout GraphicsContext) {
        var body = Path()
        body.move(to: CGPoint(x: 103, y: 262))
        body.addLine(to: CGPoint(x: 103, y: 156))
        body.addArc(center: CGPoint(x: 119, y: 156), radius: 16, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        body.addLine(to: CGPoint(x: 223, y: 140))
        body.addArc(center: CGPoint(x: 223, y: 156), radius: 16, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        body.addLine(to: CGPoint(x: 239, y: 262))
        c.fill(body, with: .color(Theme.surface))
        c.stroke(body, with: .color(Theme.outline), style: artStroke(Theme.outline, ArtGeo.line))
        let screen = Path(roundedRect: CGRect(x: 117, y: 176, width: 108, height: 42), cornerRadius: 7)
        c.fill(screen, with: .color(Theme.background))
        c.stroke(screen, with: .color(Theme.dimmed), style: artStroke(Theme.dimmed))
        for row in 0..<3 {
            for column in 0..<4 {
                let key = CGRect(x: 120 + CGFloat(column) * 27, y: 228 + CGFloat(row) * 12, width: 21, height: 7)
                c.fill(Path(roundedRect: key, cornerRadius: 3), with: .color(Theme.raised))
            }
        }
        let approved = artSpan(seconds, 2.5, 2.75)
        var asking = c
        asking.opacity = 1 - approved
        asking.draw(artText(String(localized: "Acerca tu iPhone"), 9.5, Theme.muted), at: CGPoint(x: Self.middle, y: 189))
        asking.draw(artText(amount, 14, Theme.brass, strong: true), at: CGPoint(x: Self.middle, y: 205))
        var done = c
        done.opacity = approved
        done.draw(artText(String(localized: "Aprobado"), 13, Theme.good, strong: true), at: CGPoint(x: Self.middle, y: 197))
    }

    private func waves(_ c: inout GraphicsContext) {
        for index in 0..<3 {
            let since = (seconds - 1.3 - Double(index) * 0.15) / 0.95
            guard since > 0, since < 1 else { continue }
            let half = 19 + CGFloat(index) * 9
            let top = 153 + CGFloat(index) * 7
            var arc = Path()
            arc.move(to: CGPoint(x: Self.middle - half, y: top))
            arc.addQuadCurve(to: CGPoint(x: Self.middle + half, y: top),
                             control: CGPoint(x: Self.middle, y: top + 12 + CGFloat(index) * 6))
            let light = since < 0.3 ? since / 0.3 : (1 - since) / 0.7
            c.stroke(arc, with: .color(Theme.brass.opacity(light)), style: artStroke(Theme.brass, ArtGeo.line))
        }
    }

    private func phone(_ c: inout GraphicsContext) {
        let near = artSpan(seconds, 0.6, 1.55)
        let away = CGFloat(1 - near)
        var p = c
        p.translateBy(x: Self.middle + 92 * away, y: 70 + 6 * away)
        p.rotate(by: .degrees(16 * Double(away)))
        let frame = Path(roundedRect: CGRect(x: -45, y: -70, width: 90, height: 148), cornerRadius: 19)
        p.fill(frame, with: .color(Theme.background))
        p.stroke(frame, with: .color(Theme.ink), style: artStroke(Theme.ink, ArtGeo.line))
        p.fill(Path(roundedRect: CGRect(x: -13, y: -63, width: 26, height: 8), cornerRadius: 4), with: .color(Theme.raised))
        card(&p)
        check(&p)
    }

    private func card(_ p: inout GraphicsContext) {
        let place = CGRect(x: -33, y: -20, width: 66, height: 42)
        let shape = Path(roundedRect: place, cornerRadius: 6)
        let blue = Theme.categories[2]
        p.fill(shape, with: .linearGradient(Gradient(colors: [blue, blue.opacity(0.55)]),
                                            startPoint: place.origin, endPoint: CGPoint(x: place.maxX, y: place.maxY)))
        p.fill(Path(roundedRect: CGRect(x: -27, y: 1, width: 10, height: 7), cornerRadius: 1.5), with: .color(Theme.brass))
        p.fill(Path(ellipseIn: CGRect(x: 15, y: 9, width: 8, height: 8)), with: .color(Theme.ink.opacity(0.5)))
        p.fill(Path(ellipseIn: CGRect(x: 21, y: 9, width: 8, height: 8)), with: .color(Theme.ink.opacity(0.3)))
        let crossing = (seconds - 1.0) / 1.0
        guard crossing > 0, crossing < 1 else { return }
        var shine = p
        shine.clip(to: shape)
        let x = -75 + 140 * CGFloat(artEase(crossing))
        var band = Path()
        band.move(to: CGPoint(x: x, y: -30))
        band.addLine(to: CGPoint(x: x + 26, y: -30))
        band.addLine(to: CGPoint(x: x + 12, y: 32))
        band.addLine(to: CGPoint(x: x - 14, y: 32))
        band.closeSubpath()
        shine.fill(band, with: .linearGradient(Gradient(colors: [.clear, Theme.ink.opacity(0.5), .clear]),
                                               startPoint: CGPoint(x: x - 8, y: 0), endPoint: CGPoint(x: x + 24, y: 0)))
    }

    private func check(_ p: inout GraphicsContext) {
        let middle = CGPoint(x: 0, y: 46)
        p.stroke(Path(ellipseIn: CGRect(x: -12, y: 34, width: 24, height: 24)), with: .color(Theme.dimmed), style: artStroke(Theme.dimmed, ArtGeo.line))
        let turn = artSpan(seconds, 2.0, 2.55)
        if turn > 0 {
            var ring = Path()
            ring.addArc(center: middle, radius: 12, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * turn), clockwise: false)
            p.stroke(ring, with: .color(Theme.brass), style: artStroke(Theme.brass, 2.2))
        }
        var tick = Path()
        tick.move(to: CGPoint(x: -5.5, y: 46.5)); tick.addLine(to: CGPoint(x: -1.5, y: 50.5)); tick.addLine(to: CGPoint(x: 6, y: 42))
        p.stroke(tick.trimmedPath(from: 0, to: artSpan(seconds, 2.45, 2.75)), with: .color(Theme.brass), style: artStroke(Theme.brass, 2.4))
    }
}

/// The nightly backup (O14, owner, 2026-12-22): a copy comes out of the boleto, a line of light goes
/// down it and what was written turns into dots nobody can read, and a padlock closes on it. The
/// boleto stays beside it, whole.
struct BackupArt: View {
    let seconds: Double

    private static let design = CGSize(width: 342, height: 206)
    private static let paper = CGSize(width: 120, height: 152)
    private static let days: [CGFloat] = [0.5, 0.8, 0.3, 1, 0.6, 0.4, 0.9, 0.7, 0.2, 0.6, 0.85, 0.25]

    var body: some View {
        Canvas { context, size in
            var c = context
            artFit(&c, size, design: Self.design)
            let apart = CGFloat(artSpan(seconds, 0.5, 1.4))
            var copy = c
            copy.translateBy(x: 111 + 83 * apart, y: 4)
            locked(&copy)
            var original = c
            original.translateBy(x: 111 - 83 * apart, y: 4)
            ticket(&original, edge: Theme.ink)
            writing(&original)
            c.opacity = artSpan(seconds, 1.1, 1.5)
            c.draw(artText(String(localized: "Tu boleto"), 12.5, Theme.muted), at: CGPoint(x: 88, y: 184))
            c.draw(artText(String(localized: "Tu copia"), 12.5, Theme.brass), at: CGPoint(x: 254, y: 184))
        }
        .accessibilityHidden(true)
    }

    private func ticket(_ c: inout GraphicsContext, edge: Color) {
        var shape = Path()
        let width = Self.paper.width, height = Self.paper.height
        shape.move(to: CGPoint(x: 0, y: height))
        shape.addLine(to: CGPoint(x: 0, y: 4))
        shape.addQuadCurve(to: CGPoint(x: 4, y: 0), control: .zero)
        shape.addLine(to: CGPoint(x: width - 4, y: 0))
        shape.addQuadCurve(to: CGPoint(x: width, y: 4), control: CGPoint(x: width, y: 0))
        shape.addLine(to: CGPoint(x: width, y: height))
        for tooth in 1...20 {
            shape.addLine(to: CGPoint(x: width - CGFloat(tooth) * 6, y: height - (tooth.isMultiple(of: 2) ? 0 : 5)))
        }
        shape.closeSubpath()
        c.fill(shape, with: .color(Theme.surface))
        c.stroke(shape, with: .color(edge), style: artStroke(edge, ArtGeo.line))
    }

    /// What a boleto says: the caption, the figure, the days and three payments.
    private func writing(_ c: inout GraphicsContext) {
        c.fill(artCell(14, 16, 40, 4), with: .color(Theme.muted))
        c.fill(artCell(14, 27, 58, 13), with: .color(Theme.brass))
        for (index, day) in Self.days.enumerated() {
            c.fill(artCell(14 + CGFloat(index) * 7.8, 74 - day * 22, 5.4, day * 22), with: .color(Theme.brass))
        }
        let colors = [Theme.categories[6], Theme.categories[2], Theme.categories[0]]
        let names: [CGFloat] = [34, 26, 30]
        let amounts: [CGFloat] = [20, 16, 22]
        for index in 0..<3 {
            let y = 90 + CGFloat(index) * 18
            c.fill(artCell(14, y, 9, 9), with: .color(colors[index]))
            c.fill(artCell(29, y + 2.5, names[index], 4), with: .color(Theme.ink))
            c.fill(artCell(106 - amounts[index], y + 2.5, amounts[index], 4), with: .color(Theme.muted))
        }
    }

    private func dots(_ c: inout GraphicsContext) {
        for row in 0..<8 {
            let strong = row % 3 == 1
            let radius: CGFloat = strong ? 2.3 : 1.7
            for column in 0..<9 {
                let x = 17 + CGFloat(column) * 10.8, y = 18 + CGFloat(row) * 16
                c.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(strong ? Theme.brass : Theme.outline))
            }
        }
    }

    private func locked(_ c: inout GraphicsContext) {
        ticket(&c, edge: Theme.brass)
        let line = Self.paper.height * CGFloat(artSpan(seconds, 1.5, 2.65))
        var above = c
        above.clip(to: Path(CGRect(x: 0, y: 0, width: Self.paper.width, height: line)))
        dots(&above)
        var below = c
        below.clip(to: Path(CGRect(x: 0, y: line, width: Self.paper.width, height: Self.paper.height - line)))
        writing(&below)
        if line > 1, line < Self.paper.height - 1 {
            let glow = CGRect(x: 1, y: max(line - 26, 0), width: Self.paper.width - 2, height: min(line, 26))
            c.fill(Path(glow), with: .linearGradient(Gradient(colors: [.clear, Theme.brass.opacity(0.45)]),
                                                     startPoint: glow.origin, endPoint: CGPoint(x: glow.minX, y: glow.maxY)))
            c.fill(Path(CGRect(x: 1, y: line - 1, width: Self.paper.width - 2, height: 2)), with: .color(Theme.brass))
        }
        padlock(&c)
    }

    private func padlock(_ c: inout GraphicsContext) {
        let lands = artSpan(seconds, 2.7, 3.05)
        guard lands > 0 else { return }
        let middle = CGPoint(x: 60, y: 78)
        let ringing = (seconds - 3.2) / 0.7
        if ringing > 0, ringing < 1 {
            let radius = 24 + 18 * CGFloat(ringing)
            let ring = Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2))
            c.stroke(ring, with: .color(Theme.brass.opacity(0.8 * (1 - ringing))), style: artStroke(Theme.brass))
        }
        var p = c
        p.opacity = lands
        p.translateBy(x: middle.x, y: middle.y)
        let scale = 1.35 - 0.35 * CGFloat(lands)
        p.scaleBy(x: scale, y: scale)
        p.fill(Path(ellipseIn: CGRect(x: -25, y: -25, width: 50, height: 50)), with: .color(Theme.background))
        p.fill(Path(ellipseIn: CGRect(x: -22, y: -22, width: 44, height: 44)), with: .color(Theme.brass))
        let up = 5 * CGFloat(1 - artSpan(seconds, 3.05, 3.2))
        var shackle = Path()
        shackle.move(to: CGPoint(x: -6.5, y: -2 - up))
        shackle.addLine(to: CGPoint(x: -6.5, y: -7 - up))
        shackle.addArc(center: CGPoint(x: 0, y: -7 - up), radius: 6.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        shackle.addLine(to: CGPoint(x: 6.5, y: -2 - up))
        p.stroke(shackle, with: .color(Theme.onBrass), style: artStroke(Theme.onBrass, ArtGeo.bold))
        p.fill(Path(roundedRect: CGRect(x: -10.5, y: -3, width: 21, height: 15), cornerRadius: 3.5), with: .color(Theme.onBrass))
        p.fill(Path(ellipseIn: CGRect(x: -2, y: 2.5, width: 4, height: 4)), with: .color(Theme.brass))
    }
}

/// A stand-in for Wallet's icon: cards one over the other in their pocket.
struct WalletGlyph: View {
    private static let cards: [Color] = [Theme.categories[2], Theme.brass, Theme.categories[1]]

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            ZStack(alignment: .top) {
                Theme.background
                ForEach(Self.cards.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: Theme.Radius.bar)
                        .fill(Self.cards[index])
                        .padding(.horizontal, side / 8)
                        .padding(.top, side * (0.14 + 0.16 * CGFloat(index)))
                }
                Theme.muted
                    .padding(.top, side * 0.62)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

#Preview("Dibujos") {
    VStack(spacing: Theme.Space.xl) {
        PlayOnceClock(until: Theme.Motion.Onboarding.pay) { PayArt(amount: "$65", seconds: $0) }
        PlayOnceClock(until: Theme.Motion.Onboarding.backup) { BackupArt(seconds: $0) }
    }
    .ticketPreview()
}
