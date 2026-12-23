import SwiftUI

/// The app's one screen, «Hoy». «Mi dinero» was a second tab until it was taken out for now (owner,
/// 2026-12-22, see docs/DECISIONS.md): its data and its place in the backup stay.
struct RootView: View {
    var body: some View { ExpenseListView() }
}
