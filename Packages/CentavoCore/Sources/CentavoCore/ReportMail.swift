import Foundation

/// The mail of «Algo no se anotó bien» as an address the mail app opens, already written.
public enum ReportMail {
    /// `nil` only with an address that can't be written.
    public static func url(to address: String, subject: String, body: String) -> URL? {
        func escaped(_ text: String) -> String? {
            // Everything but letters and figures: a «+» or a «&» left as it is changes the message.
            text.replacingOccurrences(of: "\n", with: "\r\n")
                .addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))
        }
        guard !address.isEmpty, let subject = escaped(subject), let body = escaped(body) else { return nil }
        return URL(string: "mailto:\(address)?subject=\(subject)&body=\(body)")
    }

    /// How many of each kind are waiting: figures only, so nothing of a payment can travel in it.
    public static func counts(_ pending: [PendingPayment]) -> (unread: Int, unsaved: Int) {
        (pending.filter { $0.kind == .unread }.count, pending.filter { $0.kind == .unsaved }.count)
    }
}
