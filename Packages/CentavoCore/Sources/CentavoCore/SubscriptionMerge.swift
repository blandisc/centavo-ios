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
    private static let state = ["untilDay", "settled", "deleted"]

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

    /// What a restored backup leaves: its subscriptions, and the ones there were as deleted, or the
    /// other phone would bring them back. The backup's come in as new ones, since deleted is for good.
    /// Those it had as deleted stay so, under their own id: one that is now noted by itself keeps
    /// there its symbol and color (`Subscription.looks`), and a new phone has them nowhere else.
    /// `renamed`: the id it had in the backup and the one it has now.
    public static func restoring(_ backup: String, over previous: String,
                                 renamed: (_ old: String, _ new: String) -> Void = { _, _ in }) -> String {
        let here = Set(elements(previous).compactMap { ($0 as? Item)?["id"] as? String })
        let back = elements(backup).compactMap { element -> Any? in
            guard var item = element as? Item, let id = item["id"] as? String else { return element }
            if item["deleted"] as? Bool == true { return here.contains(id) ? nil : item }
            let new = UUID().uuidString
            item["id"] = new
            renamed(id, new)
            return item
        }
        let gone = elements(previous).compactMap { element -> Any? in
            guard var item = element as? Item, item["id"] is String else { return nil }
            item["deleted"] = true
            item["marks"] = Item()
            return item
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
        // What was said of each charge, from both; of the same one, the newer.
        let marks = (older["marks"] as? Item ?? [:]).merging(newer["marks"] as? Item ?? [:]) { _, new in new }
        merged["marks"] = marks
        // With the same date (or none, a list from before this), the one that stopped.
        let isOnesState = rank(one, "settled", then: one["untilDay"] as? String ?? "")
            >= rank(other, "settled", then: other["untilDay"] as? String ?? "")
        for (key, value) in isOnesState ? one : other where state.contains(key) { merged[key] = value }
        if [one, other].contains(where: { $0["deleted"] as? Bool == true }) { merged["deleted"] = true }
        return merged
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
