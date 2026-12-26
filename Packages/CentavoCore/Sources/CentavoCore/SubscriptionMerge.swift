import Foundation

/// Two phones' lists of subscriptions made one (2026-12-24): changed with no network, the last list
/// to arrive replaced the other whole, and what was said on that phone was gone without a word.
///
/// Subscription by subscription, over the saved text and not what this version reads of it, so what
/// a newer one wrote travels too. The result is the same whichever phone does it.
public enum SubscriptionMerge {
    private typealias Item = [String: Any]
    /// Whether it is still charged has its own date (`settled`): a new price on one phone never
    /// brings back what the other cancelled.
    private static let state = ["untilDay", "settled", "deleted", "way", "chosen"]

    /// Both must be lists (`LenientList.isList`). Plain items (the payments that are not a
    /// subscription) are all kept, once.
    public static func merge(_ one: String, _ other: String) -> String {
        var items: [String: Any] = [:]
        for element in elements(one) + elements(other) {
            guard let item = element as? Item, let id = item["id"] as? String else {
                items["~" + text(element)] = element
                continue
            }
            items[id] = (items[id] as? Item).map { merge($0, item) } ?? item
        }
        return text(items.keys.sorted().compactMap { items[$0] })
    }

    /// The same list written one single way, to tell whether two say the same.
    public static func canonical(_ stored: String) -> String { merge(stored, "") }

    /// What a restored backup leaves: its subscriptions, and the ones there were as no longer repeating, or the
    /// other phone would bring them back. Restoring chooses the way of each one again, last of all: every one keeps
    /// its id, which is what its expenses are known by, and nothing said before wins over it (2026-12-25).
    /// Those the backup had as deleted stay so: one that is now noted by itself keeps there its symbol and color
    /// (`Subscription.looks`), and a new phone has them nowhere else. `alone`: the ones the backup brings back
    /// written down by the app, by id. `staying`: they aren't the backup's, from before there were any.
    public static func restoring(_ backup: String, over previous: String, alone: Set<String> = [], staying: Bool = false, now: Date = .now) -> String {
        let before = Dictionary(elements(previous).compactMap { one in (one as? Item).flatMap { item in (item["id"] as? String).map { ($0, item) } } },
                                uniquingKeysWith: { $1 })
        func isWaiting(_ item: Item) -> Bool { (item["way"] as? String).map { $0 == "payment" } ?? (item["deleted"] as? Bool != true) }
        func chosen(_ item: Item, id: String, in backup: Bool) -> Item {
            var item = item
            let known = [item, before[id] ?? [:]]
            func later(_ key: String) -> Double {
                max(now.timeIntervalSinceReferenceDate, known.compactMap { ($0[key] as? NSNumber)?.doubleValue }.max().map { $0 + 1 } ?? 0)
            }
            // On its way when the backup was made, its expense isn't in it: it goes on being on its way.
            let wasAlone = backup && item["way"] as? String == "alone"
            let way = alone.contains(id) || wasAlone ? "alone" : backup && isWaiting(item) ? "payment" : "none"
            (item["way"], item["chosen"]) = (way, later("chosen"))
            if way != "payment" || known.contains(where: { $0["deleted"] as? Bool == true }) { item["deleted"] = true }
            if backup { (item["changed"], item["settled"]) = (later("changed"), later("settled")) }
            return item
        }
        let back = elements(backup).compactMap { element -> Any? in
            guard let item = element as? Item, let id = item["id"] as? String else { return element }
            return chosen(item, id: id, in: true)
        }
        let kept = Set(back.compactMap { ($0 as? Item)?["id"] as? String })
        let gone = elements(previous).compactMap { element -> Any? in
            guard let item = element as? Item, let id = item["id"] as? String, !kept.contains(id) else { return nil }
            // Written down by the app and not in the backup, it went with its expense.
            let stays = staying && !alone.contains(id) && item["way"] as? String != "alone"
            return stays ? item : chosen(item, id: id, in: staying && alone.contains(id))
        }
        return text(back + gone)
    }

    private static func merge(_ one: Item, _ other: Item) -> Item {
        // Alike in everything else, by its marks too: each phone took its own for the newer, and they answered
        // each other forever (2026-12-25).
        func said(_ item: Item) -> String {
            text(item.filter { !state.contains($0.key) && $0.key != "marks" }) + text(item["marks"] as? Item ?? [:])
        }
        let isOnesContent = rank(one, "changed", then: said(one)) >= rank(other, "changed", then: said(other))
        let (newer, older) = isOnesContent ? (one, other) : (other, one)
        var merged = newer.filter { !state.contains($0.key) }
        // Noted by itself, it says no symbol: the one it has waiting for its payment stays.
        if merged["icon"] as? String == "", let icon = older["icon"] as? String, !icon.isEmpty {
            (merged["icon"], merged["color"]) = (icon, older["color"])
        }
        // What was said of each charge, from both; of the same one, the newer.
        let marks = (older["marks"] as? Item ?? [:]).merging(newer["marks"] as? Item ?? [:]) { _, new in new }
        merged["marks"] = marks
        // With the same date (or none, a list from before this), the one that stopped.
        let isOnesState = rank(one, "settled", then: one["untilDay"] as? String ?? "")
            >= rank(other, "settled", then: other["untilDay"] as? String ?? "")
        for (key, value) in isOnesState ? one : other where state.contains(key) { merged[key] = value }
        if [one, other].contains(where: { $0["deleted"] as? Bool == true }) { merged["deleted"] = true }
        // The last way chosen, whatever else was changed where. A phone from before this drops it: never the winner.
        let isOnesWay = wayRank(one) >= wayRank(other)
        for key in ["way", "chosen"] { merged[key] = (isOnesWay ? one : other)[key] }
        // The other one is as new or newer, and may have lost the way in a version that knows of none: newer than it,
        // that version keeps both, instead of the two writing over each other forever (2026-12-25).
        let without = isOnesWay ? other : one, with = isOnesWay ? one : other
        let theirs = rank(without, "changed", then: "").0
        if merged["way"] != nil, wayRank(without) != wayRank(with), theirs >= rank(with, "changed", then: "").0 {
            merged["changed"] = theirs + Subscription.hair
        }
        return merged
    }

    private static func wayRank(_ item: Item) -> (Double, Int) {
        guard let way = item["way"] as? String else { return (-.greatestFiniteMagnitude, 0) }
        return ((item["chosen"] as? NSNumber)?.doubleValue ?? 0, way == "payment" ? 3 : way == "alone" ? 2 : 1)
    }

    private static func rank(_ item: Item, _ date: String, then tie: String) -> (Double, String) {
        ((item[date] as? NSNumber)?.doubleValue ?? 0, tie)
    }

    private static func elements(_ stored: String) -> [Any] {
        (try? JSONSerialization.jsonObject(with: Data(stored.utf8), options: [.fragmentsAllowed])) as? [Any] ?? []
    }

    private static func text(_ value: Any) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
}
