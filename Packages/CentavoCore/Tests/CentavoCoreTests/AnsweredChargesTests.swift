import Foundation
import Testing
@testable import CentavoCore

@Suite struct AnsweredChargesTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func theLastThingSaidRules() {
        let gone = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        #expect(AnsweredCharges.gone(gone) == ["a|1"])
        // Deshecho en el mismo segundo, o con el reloj atrasado.
        let back = AnsweredCharges.setting("a|1", gone: false, in: gone, now: now.addingTimeInterval(-60))
        #expect(AnsweredCharges.gone(back).isEmpty)
        #expect(AnsweredCharges.gone(AnsweredCharges.join(gone, back)).isEmpty)
        #expect(AnsweredCharges.gone(AnsweredCharges.join(back, gone)).isEmpty)
    }

    @Test func whatTwoPhonesSaidIsKept() {
        let mine = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        let theirs = AnsweredCharges.setting("b|2", gone: true, in: "", now: now)
        let both = AnsweredCharges.join(mine, theirs)
        #expect(AnsweredCharges.gone(both) == ["a|1", "b|2"])
        #expect(AnsweredCharges.join(both, both) == both)
        #expect(AnsweredCharges.join("", both) == both)
    }

    /// El respaldo trae un cobro que después se borró: vuelve, y el otro iPhone no lo quita.
    @Test func aBackupBringsBackWhatItHas() {
        let before = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        let after = AnsweredCharges.restoring(["a|1"], over: before, with: "", now: now)
        #expect(AnsweredCharges.gone(AnsweredCharges.join(before, after)).isEmpty)
        // Lo que ya estaba quitado en el respaldo sigue quitado.
        #expect(AnsweredCharges.gone(AnsweredCharges.restoring([], over: "", with: before, now: now)) == ["a|1"])
    }
}
