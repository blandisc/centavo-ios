import SwiftUI

/// A figure that heads a card and what it is, in one sentence: «$2,000 de tus $8,000», the
/// figure big. With an accessibility text size the figure takes a line of its own and shrinks
/// before it wraps: a number in two halves reads as two numbers (2026-12-24).
struct FigureTitle: View {
    let figure: String
    /// The whole sentence, with the figure in it as it is written.
    let sentence: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize, let rest {
            VStack(alignment: .leading, spacing: Theme.Space.xxxs) {
                Text(figure)
                    .font(.ticket(.heading))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(Theme.MinimumScale.figure)
                Text(rest)
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(styled).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What follows the figure, when the sentence begins with it.
    private var rest: String? {
        guard sentence.hasPrefix(figure) else { return nil }
        return sentence.dropFirst(figure.count).trimmingCharacters(in: .whitespaces)
    }

    private var styled: AttributedString {
        var title = AttributedString(sentence)
        title.font = .ticket(.footnote)
        title.foregroundColor = Theme.muted
        if let range = title.range(of: figure) {
            title[range].font = .ticket(.heading)
            title[range].foregroundColor = Theme.ink
        }
        return title
    }
}
