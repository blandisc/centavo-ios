import Foundation

/// The one way the core compares words a person typed: case and accents don't count
/// («Café» = «cafe»). Every matcher (search, categories, merchants, Wallet, imports) folds
/// through here so two parts of the app never disagree on whether two words are the same.
enum TextFold {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Same, ignoring spaces at the ends (and new lines when `newlines` is true).
    static func trimmed(_ text: String, newlines: Bool = false) -> String {
        fold(text.trimmingCharacters(in: newlines ? .whitespacesAndNewlines : .whitespaces))
    }
}
