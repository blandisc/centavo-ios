import SwiftUI

/// What is new, once, after the app was updated: a ticket that rises over «Hoy» with an example of
/// each thing playing over its row (ND-A, 2026-12-25). Swiping it down closes it, as «Ver mi día».
struct NewsSheet: View {
    let items: [NewsItem]
    /// Closes the sheet and opens it: nothing is written down by itself.
    let open: (NewsPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var playing = 0
    @State private var isPrinted = false
    @State private var showsAll = false
    @State private var height = Theme.Size.newsLeast

    private var isStill: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) }
    /// One after the other only for who watches it: the large types and VoiceOver keep the first.
    private var takesTurns: Bool { !isStill && !voiceOver && !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            ticket
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomBar { actions }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(height + Theme.Size.newsActions)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
        .presentationCornerRadius(Theme.Radius.sheet)
        .sheet(isPresented: $showsAll) {
            NavigationStack {
                NewsView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { showsAll = false } } }
            }
            // Both sheets go, and then it opens.
            .environment(\.openNews, OpenNews { open($0) })
        }
        .onAppear { if isStill { isPrinted = true } else { withAnimation { isPrinted = true } } }
    }

    private var ticket: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            AdaptiveStack(alignment: .center) {
                Text("Lo nuevo en Al día")
                    .font(.ticket(.subheading))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("novedades-titulo")
                if !typeSize.isAccessibilitySize { Spacer(minLength: Theme.Space.s) }
                Button { showsAll = true } label: { LinkActionLabel("Ver todo", fillsWidth: false) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("novedades-ver-todo")
            }
            if let demo = items[playing].demo {
                NewsStage(demo: demo, isStill: isStill || !takesTurns) { next() }
            }
            VStack(spacing: Theme.Space.none) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    row(item, number: index)
                }
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.s)
    }

    private func row(_ item: NewsItem, number: Int) -> some View {
        NewsLink(item: item) { open($0) } label: {
            NewsRow(item: item, isPlaying: number == playing, saysTry: true)
                .padding(.vertical, Theme.Space.s)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Perforation() }
        .opacity(isPrinted ? Theme.Opacity.visible : Theme.Opacity.hidden)
        .offset(y: isPrinted ? Theme.Space.none : Theme.Size.newsRise)
        .animation(isStill ? nil : Theme.Motion.News.line(number), value: isPrinted)
        .accessibilityIdentifier("novedad-\(item.id)")
    }

    private var actions: some View {
        Button { dismiss() } label: { PrimaryButtonLabel("Ver mi día") }
            .ticketProminent()
            .accessibilityIdentifier("novedades-cerrar")
            .padding(.horizontal, Theme.Space.screen)
    }

    /// The next one's example takes the place of this one's; after the last, it rests there.
    private func next() {
        guard takesTurns, playing + 1 < items.count else { return }
        withAnimation(Theme.Motion.News.turn) { playing += 1 }
    }
}

#Preview {
    Theme.background.sheet(isPresented: .constant(true)) {
        NewsSheet(items: [NewsBook.charges, NewsBook.notice, NewsBook.report]) { _ in }
    }
    .ticketPreview()
}
