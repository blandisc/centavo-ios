import SwiftUI

/// The color and the symbol of something with a name of its own (a category, a card, a
/// subscription), as two sections of its form.
struct IconAndColorSections: View {
    let icons: [String]
    @Binding var icon: String
    @Binding var color: Int

    var body: some View {
        Section {
            ColorRow(selection: $color)
                .padding(.vertical, Theme.Space.xxs)
        } header: {
            Text("Color").ticketCaption()
        }
        .listRowBackground(Theme.surface)

        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.Size.choiceTile), spacing: Theme.Space.s)],
                      spacing: Theme.Space.s) {
                ForEach(icons, id: \.self) { symbol in
                    let selected = symbol == icon
                    Button {
                        icon = symbol
                    } label: {
                        Image(systemName: symbol)
                            .font(Theme.Symbol.large)
                            .foregroundStyle(selected ? Theme.onBrass : Theme.categories[color])
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.choiceTile)
                            .choiceTile(selected: selected)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // VoiceOver reads a name, not «cart.fill»; tests find it by symbol.
                    .accessibilityLabel(IconLabel.name(for: symbol))
                    .accessibilityIdentifier(symbol)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Ícono").ticketCaption()
        }
        .listRowBackground(Color.clear)
    }
}
