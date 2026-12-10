import Testing
@testable import CentavoCore

@Suite struct CategoryShortlistTests {
    private let offered = ["Despensa", "Comida", "Café", "Transporte", "Servicios", "Ropa", "Salud", "Mascotas"]

    @Test func theSuggestionGoesFirstThenTheMostUsed() {
        let split = CategoryShortlist.split(offered: offered, mostUsed: ["Ropa", "Café", "Despensa"],
                                            pinned: ["Salud"], count: 3)
        #expect(split.shown == ["Salud", "Ropa", "Café", "Despensa"])
        #expect(split.rest == ["Comida", "Transporte", "Servicios", "Mascotas"])
    }

    @Test func withLittleHistoryTheUsualOnesFillIn() {
        let split = CategoryShortlist.split(offered: offered, mostUsed: [], pinned: [], count: 5)
        #expect(split.shown == ["Despensa", "Comida", "Café", "Transporte", "Servicios"])
        #expect(split.rest == ["Ropa", "Salud", "Mascotas"])
    }

    @Test func aPinnedOneIsNotRepeatedAmongTheMostUsed() {
        let split = CategoryShortlist.split(offered: offered, mostUsed: ["ropa", "Café"],
                                            pinned: ["Ropa", ""], count: 2)
        #expect(split.shown == ["Ropa", "Café", "Despensa"])
    }

    @Test func aHiddenCategoryIsNeverShown() {
        let split = CategoryShortlist.split(offered: ["Despensa", "Comida"], mostUsed: ["Café"],
                                            pinned: ["Café"], count: 5)
        #expect(split.shown == ["Despensa", "Comida"])
        #expect(split.rest.isEmpty)
    }
}

@Suite struct CategoryStableOrderTests {
    private let offered = ["Despensa", "Comida", "Café", "Transporte", "Servicios", "Ropa", "Salud", "Mascotas"]

    @Test func theChosenOneDoesNotJumpToTheFront() {
        let before = CategoryShortlist.stable(offered: offered, mostUsed: ["Ropa", "Café"], extra: [], count: 3)
        let after = CategoryShortlist.stable(offered: offered, mostUsed: ["Ropa", "Café"], extra: ["Café"], count: 3)
        #expect(before.shown == ["Ropa", "Café", "Despensa"])
        #expect(after.shown == before.shown)
    }

    @Test func anExtraOutsideGoesAtTheEnd() {
        let split = CategoryShortlist.stable(offered: offered, mostUsed: ["Ropa"], extra: ["Mascotas", ""], count: 2)
        #expect(split.shown == ["Ropa", "Despensa", "Mascotas"])
        #expect(!split.rest.contains("Mascotas"))
    }

    @Test func theOrderIsKeptForTheDay() {
        var memo = CategoryOrderMemo()
        #expect(memo.kept(for: "2026-12-09") == nil)
        #expect(memo.order(for: "2026-12-09", fresh: ["Ropa", "Café"]) == ["Ropa", "Café"])
        // A save in between made «Café» the most used: same day, same order.
        #expect(memo.order(for: "2026-12-09", fresh: ["Café", "Ropa"]) == ["Ropa", "Café"])
        #expect(memo.order(for: "2026-12-10", fresh: ["Café", "Ropa"]) == ["Café", "Ropa"])
    }
}
