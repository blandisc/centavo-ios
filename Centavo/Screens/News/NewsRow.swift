import SwiftUI

/// One thing the app does, in the lists of Settings: its symbol, its name and what the person gains.
struct NewsRow: View {
    let item: NewsItem
    /// «Pruébalo» written, in «Novedades». In the long list, the arrow says it opens.
    var saysTry = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            if !typeSize.isAccessibilitySize { CategoryIconTile(icon: item.icon, color: Theme.brass, background: Theme.raised) }
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                AdaptiveStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.ticket(.bodyStrong))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if saysTry, item.place != nil {
                        if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Space.none) }
                        NewsVerb(item: item)
                    }
                }
                NewsGain(item: item)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !saysTry, item.place != nil {
                RowChevron()
                    .padding(.top, Theme.Space.s)
            }
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(Text(item.gain))
        .accessibilityHint(item.hint)
    }
}

/// «Pruébalo», or what this one does instead.
struct NewsVerb: View {
    let item: NewsItem

    var body: some View {
        Text(item.verb)
            .font(.ticket(.footnoteStrong))
            .foregroundStyle(Theme.brass)
    }
}

struct NewsGain: View {
    let item: NewsItem

    var body: some View {
        Text(item.gain)
            .font(.ticket(.footnote))
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension NewsItem {
    var hint: Text {
        switch place {
        case nil: Text(verbatim: "")
        case .privacy: Text("Abre la página para leerla.")
        case .charges, .notice, .budget, .calendar, .categories, .expense, .wallet, .backup, .report: Text("La abre para que la pruebes.")
        }
    }
}
