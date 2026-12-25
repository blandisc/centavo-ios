import SwiftUI

/// «Algo no se anotó bien»: opens the mail already written (`Report`). The same words, icon and
/// way out where a payment is waiting and in Settings.
struct ReportButton<Label: View>: View {
    let identifier: String
    @ViewBuilder let label: () -> Label

    @Environment(\.openURL) private var openURL
    @State private var problem: SaveProblem?

    var body: some View {
        Button(action: write, label: label)
            .accessibilityHint("Abre un correo ya escrito. Lo lees antes de mandarlo.")
            .accessibilityIdentifier(identifier)
            .problemAlert(problem: $problem)
    }

    private func write() {
        guard let url = Report.url(pending: UnreadNotice.pending()) else { return }
        openURL(url) { opened in
            guard !opened else { return }
            // The address on its own line: in the middle of the sentence, the alert cut what came after it.
            problem = SaveProblem(title: "No se pudo abrir el correo",
                                  detail: String(localized: "Escríbenos a este correo:\n\(Report.address)"), retry: nil)
        }
    }
}
