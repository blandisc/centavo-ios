import SwiftUI

/// «No cuenta · Transporte · Banco morado»: several facts on one quiet line, each after a dot.
/// When they don't fit, the line breaks between two facts and the dot between them goes: it hung
/// alone at the end of the first line (2026-12-23). Only a fact too long for the width wraps
/// inside.
struct DottedLine: View {
    let parts: [Text]

    init(_ parts: [Text]) { self.parts = parts }
    /// «a · b · c», already joined, in a single color.
    init(_ line: String) { parts = line.components(separatedBy: Self.dot).map { Text($0) } }

    static let dot = " · "

    var body: some View {
        if parts.count < 2 {
            line()
        } else {
            ViewThatFits(in: .horizontal) {
                line().lineLimit(1)
                // As much as fits on the first line.
                ForEach(Array((1..<parts.count).reversed()), id: \.self) { line(brokenAt: [$0]) }
                // Large type: a fact per line.
                line(brokenAt: Set(parts.indices))
                line()
            }
        }
    }

    private func line(brokenAt breaks: Set<Int> = []) -> Text {
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.indices.dropFirst().reduce(first) { line, index in
            let between = Text(verbatim: breaks.contains(index) ? "\n" : Self.dot).foregroundStyle(Theme.muted)
            return Text("\(line)\(between)\(parts[index])")
        }
    }
}

#Preview("Renglón con puntos") {
    VStack(alignment: .leading, spacing: Theme.Space.l) {
        DottedLine("Despensa · Banco azul")
        DottedLine("No cuenta · Transporte · Banco morado")
            .frame(width: Theme.Size.stageArt, alignment: .leading)
    }
    .font(.ticket(.hint))
    .foregroundStyle(Theme.muted)
    .ticketPreview()
}
