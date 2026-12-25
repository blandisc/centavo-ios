import SwiftUI

/// One thing the app does: its symbol, its name and what the person gains. The same in the sheet at
/// opening and in Settings.
struct NewsRow: View {
    let item: NewsItem
    /// In the sheet, the one whose example is playing.
    var isPlaying = false
    /// «Pruébalo», written: in the sheet. In a list of many, the arrow says it opens.
    var saysTry = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            if !typeSize.isAccessibilitySize {
                CategoryIconTile(icon: item.icon, color: isPlaying || !saysTry ? Theme.brass : nil)
            }
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                AdaptiveStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.ticket(.bodyStrong))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if saysTry, item.place != nil {
                        if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Space.none) }
                        Text("Pruébalo")
                            .font(.ticket(.footnoteStrong))
                            .foregroundStyle(Theme.brass)
                    }
                }
                Text(item.gain)
                    .font(.ticket(.footnote))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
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
        .accessibilityHint(item.place == nil ? Text(verbatim: "") : Text("La abre para que la pruebes."))
    }
}
