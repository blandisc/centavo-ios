import Foundation

/// The privacy policy, on the public repository's page. The app never asks for it: the row in
/// Settings hands the address to Safari.
enum PrivacyPage {
    /// Where the pages live. Renaming the repository moves them.
    private static let site = "https://blandisc.github.io/al-dia/"

    /// In the language the app is shown in, which the person can set apart from the iPhone's.
    static func url(language: String? = Bundle.main.preferredLocalizations.first) -> URL {
        URL(string: site + (language?.hasPrefix("en") == true ? "privacy/" : "privacidad/"))!
    }
}
