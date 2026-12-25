import SwiftUI

/// Brings up what is new over «Hoy», once, and only when nothing else is going on.
struct NewsWatch: ViewModifier {
    @Binding var isShown: Bool
    /// The person is at something: a sheet, the welcome, the search.
    let isTaken: Bool
    /// Not yet: the welcome may come, or a payment waits to be written down.
    let waits: Bool
    /// A link came in (a widget's «+», a charge's notification, Siri, Atajos): it goes up each time.
    let links: Int
    let open: (NewsPlace) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var items: [NewsItem] = []
    /// Whoever came for something is left alone until they open the app again.
    @State private var isLetGo = false
    /// What was tapped in the sheet, done once it is gone.
    @State private var after: NewsPlace?

    private struct Moment: Equatable {
        let isActive: Bool
        let waits: Bool
        let isLetGo: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: Moment(isActive: scenePhase == .active, waits: waits, isLetGo: isLetGo)) { await tell() }
            // From the first moment too: the app can open straight on «Anotar gasto».
            .onChange(of: isTaken, initial: true) { _, taken in if taken { isLetGo = true } }
            .onChange(of: links) { isLetGo = true }
            .onChange(of: scenePhase) { _, phase in if phase == .background { isLetGo = false } }
            .sheet(isPresented: $isShown, onDismiss: goOn) {
                NewsSheet(items: items) { after = $0; isShown = false }
                    // Seen once it is up, not once it is closed: closing the app over it is an answer too.
                    .onAppear { NewsShelf.markTold() }
            }
    }

    private func tell() async {
        guard scenePhase == .active, !waits, !isTaken, !isLetGo, !isShown else { return }
        let news = NewsShelf.presented()
        guard !news.isEmpty else { return }
        try? await Task.sleep(for: Theme.Motion.News.quiet)
        guard !Task.isCancelled else { return }
        // A question or a menu «Hoy» doesn't know of: over it the sheet would be lost.
        guard !Self.isUnderSomething else { isLetGo = true; return }
        items = news
        isShown = true
    }

    private static var isUnderSomething: Bool {
        UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController != nil }
    }

    private func goOn() {
        guard let place = after else { return }
        after = nil
        open(place)
    }
}
