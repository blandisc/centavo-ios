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
    /// Goes up with each tap on a row: its example starts over, and they stop taking turns.
    @State private var taps = 0
    @State private var isPrinted = false
    @State private var showsAll = false
    @State private var height = Theme.Size.newsLeast

    private var isStill: Bool { MotionPolicy.isStill(reduceMotion: reduceMotion) }
    /// One after the other only for who watches it: the large types and VoiceOver keep the first.
    private var takesTurns: Bool { taps == 0 && !isStill && !voiceOver && !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            ticket
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // The grabber's own strip: with the largest types the words passed under it.
        .safeAreaInset(edge: .top, spacing: Theme.Space.none) {
            Theme.background.frame(height: Theme.Space.xl)
        }
        .bottomBar { actions }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(height + Theme.Space.xl + Theme.Size.newsActions)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
        .presentationCornerRadius(Theme.Radius.sheet)
        .sheet(isPresented: $showsAll) {
            NavigationStack {
                NewsView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") { showsAll = false }
                            .font(.ticket(.footnoteStrong))
                            .accessibilityIdentifier("hoja-listo")
                    } }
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
                NewsStage(demo: demo, take: taps, isStill: isStill || typeSize.isAccessibilitySize) { next() }
            }
            VStack(spacing: Theme.Space.none) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    row(item, number: index)
                }
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.bottom, Theme.Space.s)
    }

    /// The one whose example is playing says what the person gains; the others wait their turn.
    private func row(_ item: NewsItem, number: Int) -> some View {
        let isOpen = number == playing || typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: Theme.Space.none) {
            AdaptiveStack(alignment: .center) {
                Button { play(number) } label: { name(item, isPlaying: number == playing) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(item.title))
                    .accessibilityValue(Text(item.gain))
                    // What it plays can't be heard: with VoiceOver it is read, not pressed.
                    .accessibilityRemoveTraits(voiceOver ? .isButton : [])
                    .accessibilityIdentifier("novedad-\(item.id)")
                NewsLink(item: item, open: open) {
                    NewsVerb(item: item)
                        .frame(minHeight: Theme.Size.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(Text(item.verb)): \(Text(item.title))"))
                .accessibilityIdentifier("probar-\(item.id)")
            }
            if isOpen { gain(of: item).onTapGesture { play(number) }.transition(isStill ? .identity : .unfold) }
        }
        // The name, its symbol and «Pruébalo» travel together as a row opens over it.
        .geometryGroup()
        .overlay(alignment: .top) { Perforation() }
        .modifier(PrintedLine(isShown: isPrinted))
        .animation(isStill ? nil : Theme.Motion.News.line(number), value: isPrinted)
    }

    private func name(_ item: NewsItem, isPlaying: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: item.icon)
                    .foregroundStyle(isPlaying ? Theme.brass : Theme.muted)
                    .frame(width: Theme.Size.newsIcon)
            }
            Text(item.title)
                .font(.ticket(.bodyStrong))
                .foregroundStyle(isPlaying || typeSize.isAccessibilitySize ? Theme.ink : Theme.muted)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: Theme.Size.tapTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// In the room of the longest: as they take turns, nothing under them moves.
    private func gain(of item: NewsItem) -> some View {
        ZStack(alignment: .topLeading) {
            if !typeSize.isAccessibilitySize { ForEach(items) { NewsGain(item: $0).hidden() } }
            NewsGain(item: item)
        }
        .padding(.leading, typeSize.isAccessibilitySize ? Theme.Space.none : Theme.Size.newsIcon + Theme.Space.m)
        .padding(.bottom, Theme.Space.m)
        // Said with the row's name.
        .accessibilityHidden(true)
    }

    private func play(_ number: Int) {
        withAnimation(isStill ? nil : Theme.Motion.News.turn) {
            taps += 1
            playing = number
        }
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
