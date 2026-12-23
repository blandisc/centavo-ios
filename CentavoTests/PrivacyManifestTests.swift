import XCTest
@testable import Centavo

/// App Store Connect turns away a build whose app or widget uses one of Apple's «required reason»
/// APIs without saying why (2026-12-22): each bundle carries its own manifest.
final class PrivacyManifestTests: XCTestCase {
    private func reasons(in bundle: URL) throws -> [String: [String]] {
        let data = try Data(contentsOf: bundle.appending(path: "PrivacyInfo.xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        let types = plist?["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
        return types.reduce(into: [:]) { found, type in
            guard let name = type["NSPrivacyAccessedAPIType"] as? String else { return }
            found[name] = type["NSPrivacyAccessedAPITypeReasons"] as? [String]
        }
    }

    func testTheAppSaysWhyItUsesItsSettingsAndTheFreeSpace() throws {
        let said = try reasons(in: Bundle.main.bundleURL)
        XCTAssertEqual(Set(said["NSPrivacyAccessedAPICategoryUserDefaults"] ?? []), ["CA92.1", "1C8F.1"])
        XCTAssertEqual(said["NSPrivacyAccessedAPICategoryDiskSpace"], ["E174.1"])
    }

    func testTheWidgetsSayWhyTheyReadTheSharedSettings() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let said = try reasons(in: plugins.appending(path: "CentavoWidgets.appex"))
        XCTAssertEqual(said["NSPrivacyAccessedAPICategoryUserDefaults"], ["1C8F.1"])
    }
}
