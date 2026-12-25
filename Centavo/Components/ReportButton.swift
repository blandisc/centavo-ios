import SwiftUI

/// «Algo no se anotó bien»: opens the mail already written (`Report`). The same words, icon and
/// way out where a payment is waiting and in Settings.
struct ReportButton<Label: View>: View {
    let identifier: String
    @ViewBuilder let label: () -> Label

    @Environment(\.openURL) private var openURL
    @State private var hasNoMail = false

    var body: some View {
        Button(action: write, label: label)
            .accessibilityHint("Abre un correo ya escrito. Lo lees antes de mandarlo.")
            .accessibilityIdentifier(identifier)
            .alert("No se pudo abrir el correo", isPresented: $hasNoMail) {
                // The address can't be picked from an alert, and what was written would be lost.
                Button("Copiar todo") { UIPasteboard.general.string = Report.copied(pending: UnreadNotice.pending()) }
                Button("Entendido, cerrar", role: .cancel) {}
            } message: {
                // The address on its own line: in the middle of the sentence, the alert cut what came after it.
                Text("Copia la dirección y el mensaje, y mándalo desde donde quieras:\n\(Report.address)")
            }
    }

    private func write() {
        guard let url = Report.url(pending: UnreadNotice.pending()) else { return }
        openURL(url) { hasNoMail = !$0 }
    }
}
