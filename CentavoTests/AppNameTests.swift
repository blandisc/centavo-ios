import XCTest

/// «Al día» en la app ya armada: el nombre corto sale del proyecto si nadie lo dice, y ese es el interno.
final class AppNameTests: XCTestCase {
    func testTheBuiltAppAndItsWidgetsAreCalledAlDia() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widgets = try FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("CentavoWidgets") }.compactMap(Bundle.init(url:))
        XCTAssertEqual(widgets.count, 1)
        for bundle in [Bundle.main] + widgets {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                XCTAssertEqual(bundle.object(forInfoDictionaryKey: key) as? String, "Al día", "\(bundle.bundleURL.lastPathComponent) \(key)")
            }
        }
    }
}
