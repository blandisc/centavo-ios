import Foundation
import Testing
@testable import CentavoCore

@Suite struct AnsweredChargesTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Lo que decía el original antes de cada corrección: se junta lo de los dos iPhone, igual en ambos.
    @Test func whatTheOriginalSaidBeforeIsKeptFromBoth() {
        let id = AnsweredCharges.original("a")
        let mine = AnsweredCharges.setting(id, row: "1", gone: false, was: "219", in: "", now: now)
        let theirs = AnsweredCharges.setting(id, row: "1", gone: false, was: "199", in: "", now: now.addingTimeInterval(5))
        for both in [AnsweredCharges.join(mine, theirs), AnsweredCharges.join(theirs, mine)] {
            #expect(AnsweredCharges.earlierWords(both) == ["a": ["199", "219"]])
            #expect(AnsweredCharges.join(theirs, both) == both)
            let later = AnsweredCharges.setting(id, row: "1", gone: true, in: both, now: now.addingTimeInterval(9))
            #expect(AnsweredCharges.earlierWords(later) == ["a": ["199", "219"]])
            #expect(AnsweredCharges.earlierWords(AnsweredCharges.restoring([id], over: later, with: "", now: now)) == ["a": ["199", "219"]])
        }
    }

    /// Un cobro corregido a mano se recuerda aparte: no es uno quitado, ni el original de una serie.
    @Test func aCorrectedOneIsRememberedAndNothingElse() {
        let note = AnsweredCharges.setting(AnsweredCharges.correction("fila"), gone: false, in: "", now: now)
        #expect(AnsweredCharges.corrected(AnsweredCharges.join(note, "")) == ["fila"])
        #expect(AnsweredCharges.gone(note).isEmpty)
        #expect(AnsweredCharges.originals(note).isEmpty)
        #expect(AnsweredCharges.corrected(AnsweredCharges.restoring([], over: note, with: "", now: now)) == ["fila"])
    }

    @Test func theLastThingSaidRules() {
        let gone = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        #expect(Set(AnsweredCharges.gone(gone).keys) == ["a|1"])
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
        #expect(Set(AnsweredCharges.gone(both).keys) == ["a|1", "b|2"])
        #expect(AnsweredCharges.join(both, both) == both)
        #expect(AnsweredCharges.join("", both) == both)
    }

    /// El respaldo trae un cobro que después se borró: vuelve, y el otro iPhone no lo quita.
    @Test func aBackupBringsBackWhatItHas() {
        let before = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        let after = AnsweredCharges.restoring(["a|1"], over: before, with: "", now: now)
        #expect(AnsweredCharges.gone(AnsweredCharges.join(before, after)).isEmpty)
        // Lo que ya estaba quitado en el respaldo sigue quitado.
        #expect(Set(AnsweredCharges.gone(AnsweredCharges.restoring([], over: "", with: before, now: now)).keys) == ["a|1"])
        // Y uno posterior al respaldo, borrado desde entonces, no vuelve a anotarse.
        #expect(Set(AnsweredCharges.gone(AnsweredCharges.restoring([], over: before, with: "", now: now)).keys) == ["a|1"])
    }

    /// Cambiado de día después del respaldo: su gasto ya no está, y el cobro vuelve a su día.
    @Test func aBackupFromBeforeAMoveBringsTheChargeBack() {
        let before = AnsweredCharges.setting("a|1", row: "r", gone: true, moved: true, in: "", now: now)
        #expect(AnsweredCharges.moved(before) == ["a|1"])
        #expect(AnsweredCharges.gone(AnsweredCharges.restoring([], over: before, with: "", now: now)).isEmpty)
        // Si el respaldo ya lo traía cambiado de día, sigue cambiado.
        #expect(AnsweredCharges.moved(AnsweredCharges.restoring([], over: "", with: before, now: now)) == ["a|1"])
    }

    /// Cambiado de día y luego borrado: tampoco vuelve al primero. Con «Deshacer», otra vez cambiado.
    @Test func deletedAfterBeingMovedItIsDeleted() {
        let moved = AnsweredCharges.setting("a|1", row: "r", gone: true, moved: true, in: "", now: now)
        let deleted = AnsweredCharges.setting("a|5", row: "r", gone: true, in: moved, now: now)
        #expect(AnsweredCharges.moved(deleted).isEmpty)
        #expect(Set(AnsweredCharges.gone(deleted).keys) == ["a|1", "a|5"])
        let undone = AnsweredCharges.setting("a|5", row: "r", gone: false, in: deleted, now: now)
        #expect(AnsweredCharges.moved(undone) == ["a|1"])
        #expect(Set(AnsweredCharges.gone(undone).keys) == ["a|1"])
    }

    @Test func whatIsNotAListIsNeverWrittenOver() {
        let mine = AnsweredCharges.setting("a|1", gone: true, in: "", now: now)
        #expect(AnsweredCharges.join(mine, "{\"otra\":1}") == mine)
        #expect(AnsweredCharges.join("roto", mine) == mine)
    }

    @Test func itIsRecognisedFromAnotherTimeZone() {
        let id = AnsweredCharges.id(of: "a", date: now)
        #expect(AnsweredCharges.isGone(of: "a", date: now.addingTimeInterval(3600), in: [id]))
        #expect(!AnsweredCharges.isGone(of: "a", date: now.addingTimeInterval(86_400), in: [id]))
        #expect(!AnsweredCharges.isGone(of: "b", date: now, in: [id]))
    }

    /// Dicho en el mismo momento en los dos, los dos se quedan con lo mismo.
    @Test func atTheSameMomentBothKeepTheSame() {
        let mine = AnsweredCharges.setting("a|original", row: "1", gone: false, in: "", now: now)
        let theirs = AnsweredCharges.setting("a|original", row: "2", gone: false, in: "", now: now)
        for both in [AnsweredCharges.join(mine, theirs), AnsweredCharges.join(theirs, mine)] {
            #expect(AnsweredCharges.originals(both)["a"]?.date == Date(timeIntervalSinceReferenceDate: 2))
        }
    }

    /// Lo escrito a mano después del respaldo se va con él; lo de antes, se queda.
    @Test func aBackupTakesBackWhatWasWrittenLater() {
        let written = AnsweredCharges.setting(AnsweredCharges.correction("r"), row: "712", gone: false, in: "", now: now)
        #expect(AnsweredCharges.correctedWords(written) == ["r": "712"])
        #expect(AnsweredCharges.correctedWords(AnsweredCharges.restoring([], over: written, with: "", now: now)).isEmpty)
        #expect(AnsweredCharges.correctedWords(AnsweredCharges.restoring([], over: "", with: written, now: now)) == ["r": "712"])
    }

    /// Recordar otro precio de antes no cambia quién dijo lo último.
    @Test func rememberingAnEarlierPriceChangesNothingElse() {
        let before = AnsweredCharges.setting("a|original", row: "1", gone: false, was: "100", in: "", now: now)
        let after = AnsweredCharges.remembering(["200"], of: "a", in: before)
        #expect(AnsweredCharges.earlierWords(after) == ["a": ["100", "200"]])
        let later = AnsweredCharges.setting("a|original", row: "2", gone: false, in: before, now: now.addingTimeInterval(5))
        #expect(AnsweredCharges.originals(AnsweredCharges.join(after, later))["a"]?.date == Date(timeIntervalSinceReferenceDate: 2))
        #expect(AnsweredCharges.remembering(["200"], of: "b", in: before) == before)
    }

    /// Cuenta lo que dos iPhone se mandan hasta quedar iguales, y falla si no se callan: se contestaban sin parar
    /// por una nota que decían los dos en el mismo momento, distinta en un solo dato (25 dic).
    @Test func twoPhonesStopAnsweringEachOther() {
        let ids = ["a|1", "a|2", "a|original", "a|parado", "r|corregido"], rows: [String?] = [nil, "r", "s", "3.5"]
        var options: [String] = []
        for id in ids {
            for row in rows {
                for (gone, moved) in [(false, false), (true, false), (true, true)] {
                    for was in [nil, "100"] as [String?] {
                        options.append(AnsweredCharges.setting(id, row: row, gone: gone, moved: moved, was: was, in: "", now: now))
                    }
                }
            }
        }
        for first in options {
            for second in options {
                var phones = [first, second], cloud = first, sent = 1, quiet = 0
                // Cada uno junta lo que hay con lo suyo, y solo si cambió lo manda.
                while quiet < 2, sent < 10 {
                    for index in phones.indices {
                        let both = AnsweredCharges.join(phones[index], cloud)
                        phones[index] = both
                        if both == cloud { quiet += 1 } else { (cloud, sent, quiet) = (both, sent + 1, 0) }
                    }
                }
                #expect(sent <= 3, "No se callan: \(first) y \(second)")
                #expect(phones[0] == phones[1])
            }
        }
    }

    /// Lo que se dice de una serie entera no se toca al mover uno de sus días.
    @Test func movingADayLeavesTheStopAlone() {
        let stopped = AnsweredCharges.setting(AnsweredCharges.stopped("a"), row: "3.5", gone: true, in: "", now: now)
        let after = AnsweredCharges.setting(AnsweredCharges.original("a"), row: "3.5", gone: false, in: stopped, now: now)
        #expect(AnsweredCharges.moved(after).isEmpty)
        #expect(AnsweredCharges.stops(after).count == 1)
    }
}
