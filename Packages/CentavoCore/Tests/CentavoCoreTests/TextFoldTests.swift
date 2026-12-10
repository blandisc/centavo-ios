import Testing
@testable import CentavoCore

struct TextFoldTests {
    @Test func caseAndAccentsDontCount() {
        #expect(TextFold.fold("Café ÑANDÚ") == "cafe nandu")
        #expect(TextFold.fold("Súper") == "super")
    }

    @Test func trimmedDropsOnlyTheEnds() {
        #expect(TextFold.trimmed("  Óxxo Centro ") == "oxxo centro")
        #expect(TextFold.trimmed("\nComida\n", newlines: true) == "comida")
        #expect(TextFold.trimmed("\nComida\n") == "\ncomida\n")
    }

    @Test func everyMatcherAgrees() {
        #expect(MerchantKey.normalized("  Café   Ñu ") == "cafe nu")
        #expect(ExpenseSearch.fold("ÁRBOL") == CategoryPick.fold("arbol"))
    }
}
