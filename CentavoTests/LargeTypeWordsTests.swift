import CentavoCore
import SwiftUI
import XCTest
@testable import Centavo

/// Con la letra más grande, ninguna palabra de una opción se parte en dos («efectiv-o»): cada una
/// cabe entera en el renglón que le toca en el iPhone más angosto.
@MainActor
final class LargeTypeWordsTests: XCTestCase {
    /// El iPhone SE, sin los márgenes de la hoja ni los de la tarjeta.
    private let row: CGFloat = 375 - 2 * 16 - 2 * 20

    private func width(_ view: some View) -> CGFloat {
        let host = UIHostingController(rootView: view.fixedSize().environment(\.dynamicTypeSize, .accessibility5))
        return host.sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).width
    }

    private func words(_ texts: [String]) -> Set<String> { Set(texts.flatMap { $0.split(separator: " ").map(String.init) }) }

    func testNoWordOfHowItIsNotedBreaks() {
        let days = (0..<7).map { Date(timeIntervalSince1970: 1_797_076_800 + Double($0) * 86_400) }
        let titles = [HowNotedSection.waitsTitle] + days.flatMap { day in
            [RepeatRule.weeks(1), .weeks(2), .semimonthly, .monthly, .months(12)].map { FixedWording.alone($0, from: day, day: nil) }
        }
        let mark = width(Image(systemName: "checkmark").font(Theme.Symbol.regular))
        XCTAssertGreaterThan(width(Text("transferencia").font(.ticket(.detail))), 200, "La medida no usa la letra más grande")
        for word in words(titles) {
            XCTAssertLessThanOrEqual(width(Text(word).font(.ticket(.body))), row - mark - Theme.Space.m, "«\(word)» se parte")
        }
        for word in words([HowNotedSection.waitsDetail, HowNotedSection.aloneDetail]) {
            XCTAssertLessThanOrEqual(width(Text(word).font(.ticket(.detail))), row, "«\(word)» se parte")
        }
    }

    /// Una cifra tampoco: «$130,657.9» y abajo «0» se leen como dos números (2026-12-24).
    func testAFigureNeverBreaksInTwoLines() {
        func height(_ figure: String) -> CGFloat {
            let title = FigureTitle(figure: figure, sentence: "\(figure) en cobros")
            let host = UIHostingController(rootView: title.environment(\.dynamicTypeSize, .accessibility5))
            return host.sizeThatFits(in: CGSize(width: row, height: 10_000)).height
        }
        let figure = "$1,130,657.90"
        let whole = width(Text(figure).font(.ticket(.heading)))
        XCTAssertGreaterThan(whole, row, "Esta cifra no pone a prueba el renglón")
        XCTAssertLessThanOrEqual(whole * Theme.MinimumScale.figure, row, "Ni encogida cabe entera")
        XCTAssertLessThanOrEqual(height(figure), height("$9") + 1, "La cifra se parte en dos renglones")
    }
}
