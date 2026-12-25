import Foundation

/// The privacy policy, on the public repository's page. The app never asks for it: the row in
/// Settings hands the address to Safari.
enum PrivacyPage {
    /// In the language the app is shown in, which the person can set apart from the iPhone's.
    static func url(language: String? = Bundle.main.preferredLocalizations.first) -> URL {
        language?.hasPrefix("en") == true ? english : spanish
    }

    private static let spanish = URL(string: "https://blandisc.github.io/centavo-ios/privacidad/")!
    private static let english = URL(string: "https://blandisc.github.io/centavo-ios/privacy/")!
}
