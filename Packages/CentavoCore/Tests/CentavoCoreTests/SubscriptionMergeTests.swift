import Foundation
import Testing
@testable import CentavoCore

/// Two phones that changed their subscriptions with no network. Everything is checked in both
/// orders: whichever phone hears of the other first, both end with the same list.
@Suite struct SubscriptionMergeTests {
    private func at(_ day: Int, hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func sub(_ name: String, _ amount: Decimal = 100) -> Subscription {
        Subscription(name: name, icon: "cloud", color: 1, terms: .init(from: at(1), amount: amount, currency: "MXN", first: at(1)))
    }

    /// `one` changed on a phone at `moment`.
    private func edited(_ one: Subscription, _ moment: Date, _ edit: (inout Subscription) -> Void) -> Subscription {
        var new = one
        edit(&new)
        new.stamp(since: one, now: moment)
        return new
    }

    private func both(_ mine: [Subscription], _ theirs: [Subscription]) -> [Subscription] {
        let one = Subscription.encode(mine), other = Subscription.encode(theirs)
        let merged = SubscriptionMerge.merge(one, other)
        #expect(merged == SubscriptionMerge.merge(other, one), "Los dos aparatos quedan igual")
        for text in [one, other, merged] { #expect(SubscriptionMerge.merge(merged, text) == merged, "Volver a unir no cambia nada") }
        return Subscription.decode(merged).sorted { $0.name < $1.name }
    }

    /// Both changed how it is noted in the same second, each with its own mark: they answered each other forever.
    @Test func theSameSecondWithAnotherMarkIsSettled() {
        let text = { (date: String) in
            #"[{"changed":7,"id":"6E153D4E-C363-F0C0-0000-000000000000","marks":{"2026-03-10":{"payment":{"amount":"100","date":\#(date)}}},"name":"Cine"}]"#
        }
        let one = SubscriptionMerge.merge(text("1.5"), text("1.7")), other = SubscriptionMerge.merge(text("1.7"), text("1.5"))
        #expect(one == other)
    }

    @Test func oneAddedOnEachPhoneBothStay() {
        #expect(both([sub("Cine")], [sub("Nube")]).map(\.name) == ["Cine", "Nube"])
    }

    @Test func theNewestChangeOfEachOneStays() {
        let cinema = sub("Cine"), cloud = sub("Nube")
        let here = [edited(cinema, at(10)) { $0.rename(to: "Cine viejo") }, edited(cloud, at(12)) { $0.rename(to: "Nube nueva") }]
        let there = [edited(cinema, at(11)) { $0.rename(to: "Cine nuevo") }, edited(cloud, at(9)) { $0.rename(to: "Nube vieja") }]
        #expect(both(here, there).map(\.name) == ["Cine nuevo", "Nube nueva"])
    }

    @Test func aLaterChangeNeverBringsBackWhatWasCancelled() {
        let one = sub("Cine")
        let stopped = edited(one, at(10)) { $0.cancel(now: at(10)) }
        let renamed = edited(one, at(15)) { $0.rename(to: "Cine Norte") }
        let result = both([stopped], [renamed])
        #expect(result.map(\.name) == ["Cine Norte"])
        #expect(result[0].isCancelled(now: at(16)))
        // Only resuming it does, when it came after.
        let resumed = edited(stopped, at(18)) { $0.resume(now: at(18)) }
        #expect(both([stopped], [resumed])[0].untilDay == nil)
    }

    @Test func deletedOnOnePhoneItNeverComesBack() {
        let one = sub("Cine")
        let gone = edited(one, at(10)) { $0.delete() }
        #expect(both([gone], [edited(one, at(15)) { $0.rename(to: "Cine Norte") }]).isEmpty)
        // «Dejar de repetir», said after it on the other phone, is the last word: it is shown as stopped (2026-12-26).
        #expect(both([gone], [edited(one, at(15)) { $0.cancel(now: at(15)) }]).allSatisfy { $0.isCancelled(now: at(16)) })
        // Saving the rest keeps it deleted.
        let saved = Subscription.encode([sub("Nube")], keepingUnreadFrom: Subscription.encode([gone]))
        #expect(Subscription.decode(saved).map(\.name) == ["Nube"])
        #expect(Subscription.decode(SubscriptionMerge.merge(saved, Subscription.encode([one]))).map(\.name) == ["Nube"])
    }

    /// «Solo» on one phone and, after it, «Dejar de repetir» on the other: it went on being written down.
    @Test func stoppedAfterAnotherWayWasChosenItStops() {
        let one = edited(sub("Cine"), at(5)) { $0.choose(.payment, now: at(5)) }
        let alone = edited(one, at(10)) { $0.choose(.alone, now: at(10)) }
        let stopped = both([alone], [edited(one, at(11)) { $0.cancel(now: at(11)) }])
        #expect(stopped.map { $0.isCancelled(now: at(12)) } == [true])
        #expect(both([alone], [edited(one, at(9)) { $0.cancel(now: at(9)) }]).isEmpty, "Elegido después, se anota solo")
    }

    /// Its expense was on its way when the backup was made; and one older than all this takes away what it doesn't bring.
    @Test func aBackupSaysWhatGoesOnByItself() {
        let alone = edited(sub("Renta"), at(5)) { $0.choose(.alone, now: at(5)) }, waiting = sub("Cine")
        func ways(_ text: String) -> [Subscription.Way?] { Subscription.everyone(text).sorted { $0.name < $1.name }.map(\.way) }
        #expect(ways(SubscriptionMerge.restoring(Subscription.encode([alone]), over: "[]", now: at(20))) == [.alone])
        #expect(ways(SubscriptionMerge.restoring("", over: Subscription.encode([alone, waiting]), staying: true, now: at(20))) == [nil, Subscription.Way.none])
    }

    /// Con un iPhone en una versión posterior, esta no borra lo que no entiende: ni un dato nuevo de un cobro que
    /// aquí se cambia, ni una manera nueva de anotarlo, ni un cobro que no sabe leer.
    @Test func whatALaterVersionWroteStays() throws {
        let one = edited(sub("Renta"), at(5)) { $0.choose(.payment, now: at(5)) }
        let known = Subscription.encode([one]).dropFirst().dropLast()
        let later = known.replacingOccurrences(of: "\"name\"", with: "\"nota\":\"casa\",\"name\"")
        let other = known.replacingOccurrences(of: one.id.uuidString, with: UUID().uuidString)
            .replacingOccurrences(of: "\"way\":\"payment\"", with: "\"way\":\"calendario\"")
        let stored = "[\(later),\(other),{\"id\":\"X\",\"clase\":7}]"
        var mine = try #require(Subscription.everyone(stored).first { $0.id == one.id })
        let old = mine
        mine.choose(.alone, now: at(8))
        mine.stamp(since: old, now: at(8))
        let saved = Subscription.encode(Subscription.everyone(stored).filter { $0.id != one.id } + [mine], keepingUnreadFrom: stored)
        for text in [saved, SubscriptionMerge.merge(saved, stored), SubscriptionMerge.merge(stored, saved)] {
            #expect(text.contains("\"nota\":\"casa\""), "Un dato nuevo")
            #expect(text.contains("calendario"), "Una manera nueva")
            #expect(text.contains("\"clase\":7"), "Uno que no se sabe leer")
            #expect(text.contains("\"way\":\"alone\""))
        }
    }

    /// Cambiarlo a «Solo» en un iPhone no le quita el símbolo que eligió en el otro.
    @Test func theSymbolStaysWhenTheOtherSaysNone() {
        var one = sub("Cine")
        (one.icon, one.color) = ("film", 3)
        let result = both([one], [edited(one, at(11)) { ($0.icon, $0.color) = ("", 0) }])
        #expect(result.map(\.icon) == ["film"])
        #expect(result.map(\.color) == [3])
    }

    /// Dos pagos iguales en todo: cada cobro reconoce el suyo, y nunca toma el del otro, ni cuando el suyo ya no está.
    @Test func ofTwoAlikeEachKeepsItsOwnPayment() {
        let one = UUID(), other = UUID()
        func paid(_ index: Int, _ id: UUID) -> SubscriptionPayment {
            .init(index: index, date: at(2), amount: 100, currency: "MXN", merchant: "Cine", isFixed: true, series: id.uuidString, isKept: true)
        }
        var mine = sub("Cine"), its = sub("Cine")
        (mine.id, its.id) = (one, other)
        let due = mine.dues(in: DateInterval(start: at(1), end: at(3)))[0].date
        mine.join(paid(1, one), to: due)
        its.join(paid(0, other), to: due)
        func found(_ all: [Subscription], _ payments: [SubscriptionPayment]) -> [UUID: Int] {
            let window = DateInterval(start: at(1), end: at(3))
            return SubscriptionCharges.resolve(all, payments: payments, covering: window, in: window, now: at(3))
                .reduce(into: [:]) { $0[$1.subscription] = $1.payment?.index }
        }
        #expect(found([mine, its], [paid(0, other), paid(1, one)]) == [one: 1, other: 0])
        #expect(found([mine], [paid(0, other)]).isEmpty)
        // Con los ajustes del otro cobro todavía en camino, lo suyo tampoco se toma.
        let stray = SubscriptionPayment(index: 0, date: at(2), amount: 100, currency: "MXN", merchant: "Cine", isFixed: true, series: other.uuidString)
        let own = SubscriptionPayment(index: 1, date: at(1), amount: 100, currency: "MXN", merchant: "Cine", isFixed: true, series: one.uuidString)
        #expect(found([mine], [stray, own]).isEmpty)
        // Uno de la 454 guardado con otro identificador que sus gastos sigue pagado.
        #expect(found([mine], [stray]) == [one: 0])
    }

    @Test func whatWasSaidOfEachChargeStaysFromBoth() {
        let one = sub("Cine")
        let payment = SubscriptionPayment(index: 0, date: at(2), amount: 100, currency: "MXN", merchant: "CINE")
        let result = both([edited(one, at(10)) { $0.join(payment, to: at(1)) }], [edited(one, at(11)) { $0.skip(at(8)) }])
        #expect(result[0].marks["2026-12-01"]?.payment != nil)
        #expect(result[0].marks["2026-12-08"]?.skipped == true)
    }

    @Test func aListFromBeforeTheDatesLosesToADatedOneAndNeverRevives() {
        let old = sub("Cine")
        #expect(!Subscription.encode([old]).contains("changed"))
        #expect(both([old], [edited(old, at(10)) { $0.rename(to: "Cine Norte") }]).map(\.name) == ["Cine Norte"])
        #expect(both([old], [edited(old, at(10)) { $0.cancel(now: at(10)) }])[0].isCancelled(now: at(11)))
        // Neither has a date: the cancelled one, and the same on both phones.
        var stopped = old
        stopped.cancel(now: at(10))
        #expect(both([old], [stopped])[0].isCancelled(now: at(11)))
        // No list at all, as in a version without subscriptions.
        #expect(Subscription.decode(SubscriptionMerge.merge("", Subscription.encode([old]))) == [old])
    }

    @Test func whatThisVersionDoesNotReadTravelsWhole() {
        let newer = #"[{"id":"X","cosa":{"b":[1,2],"a":true}}]"#
        let merged = SubscriptionMerge.merge(Subscription.encode([sub("Cine")]), newer)
        #expect(merged.contains(#"{"cosa":{"a":true,"b":[1,2]},"id":"X"}"#))
        #expect(SubscriptionMerge.merge(#"["b","a"]"#, #"["a","c"]"#) == #"["a","b","c"]"#)
    }

    @Test func aRestoredBackupStaysAndWhatThereWasDoesNotComeBack() {
        let now = sub("Nube"), backup = sub("Cine")
        let restored = SubscriptionMerge.restoring(Subscription.encode([backup, now]), over: Subscription.encode([now]))
        #expect(Subscription.decode(restored).map(\.name).sorted() == ["Cine", "Nube"])
        // The other phone still has the old one: it doesn't come twice.
        #expect(Subscription.decode(SubscriptionMerge.merge(restored, Subscription.encode([now]))).count == 2)
        #expect(Subscription.decode(SubscriptionMerge.restoring("", over: Subscription.encode([now]))).isEmpty)
    }

    /// Conserva su id, y con él lo dicho en «Avisarme antes». Borrado antes en los dos iPhone, vuelve en los dos.
    @Test func aRestoredOneKeepsItsIDAndWinsOverWhatWasSaidBefore() {
        let one = sub("Nube")
        let gone = edited(one, at(10)) { $0.choose(.none, now: at(10)) }
        for there in ["", Subscription.encode([one]), Subscription.encode([gone])] {
            let restored = SubscriptionMerge.restoring(Subscription.encode([one]), over: there, now: at(20))
            #expect(Subscription.decode(SubscriptionMerge.merge(restored, there)).map(\.id) == [one.id])
            #expect(Subscription.decode(SubscriptionMerge.merge(there, restored)).map(\.id) == [one.id])
        }
    }

    /// Una sola elección, la última, aunque el reloj de un iPhone esté mal y aunque el otro corrija el precio después.
    @Test func theLastWayChosenRulesOnBothPhones() {
        let one = sub("Nube")
        var alone = one
        alone.choose(.alone, now: at(10))
        var waiting = alone
        waiting.choose(.payment, now: at(5))
        #expect(waiting.isWaiting)
        #expect(!alone.isWaiting)
        let price = edited(alone, at(30)) { $0.rename(to: "Nube Plus") }
        #expect(both([waiting], [price]).map(\.name) == ["Nube Plus"])
        // From before there was a way: whoever chose rules.
        #expect(both([one], [waiting]).map(\.id) == [one.id])
        #expect(both([one], [alone]).isEmpty)
    }

    /// Turned to «Solo», a charge is deleted from here and its symbol and color are read from what is left.
    @Test func aRestoredBackupKeepsTheLooksOfWhatIsNotedByItself() {
        var alone = sub("Ondas")
        alone.delete()
        let backup = Subscription.encode([alone])
        let id = alone.id.uuidString
        for there in ["", "[]", backup] {
            let restored = SubscriptionMerge.restoring(backup, over: there)
            #expect(Subscription.decode(restored).isEmpty)
            #expect(Subscription.looks(restored).keys.sorted() == [id])
            #expect(Subscription.looks(restored)[id]?.icon == alone.icon)
        }
    }
}
