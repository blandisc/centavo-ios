import Foundation

/// A list kept as JSON text (fixed expenses to come, categories, cards) read one item at a
/// time (2026-11-02): one item that doesn't read (written by a newer version, or damaged)
/// used to empty the whole list, and the next save wrote the empty list over everything.
/// Now the rest reads, and the item that didn't is written back as it was.
public enum LenientList {
    /// The items that read, in order, and the raw JSON of the ones that didn't.
    public static func decode<T: Decodable>(_ type: T.Type, from stored: String) -> (items: [T], unread: [Data]) {
        guard let data = stored.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [Any]
        else { return ([], []) }
        var items: [T] = []
        var unread: [Data] = []
        for element in raw {
            guard let one = try? JSONSerialization.data(withJSONObject: element, options: [.fragmentsAllowed]) else { continue }
            if let item = try? JSONDecoder().decode(T.self, from: one) {
                items.append(item)
            } else {
                unread.append(one)
            }
        }
        return (items, unread)
    }

    /// Whether `stored` is a list at all. One that isn't reads as empty, and saving over it would
    /// lose it whole: whoever saves keeps a copy first.
    public static func isList(_ stored: String) -> Bool {
        stored.isEmpty || (try? JSONSerialization.jsonObject(with: Data(stored.utf8), options: [.fragmentsAllowed])) is [Any]
    }

    /// The items as JSON text, with the ones `stored` had and couldn't read kept at the end, and in each one what a
    /// newer version said of it: changing its price here deleted what only the other iPhone knows (2026-12-26).
    public static func encode<T: Codable>(_ items: [T], keepingUnreadFrom stored: String = "") -> String {
        guard let data = try? JSONEncoder().encode(items) else { return stored }
        let unread = decode(T.self, from: stored).unread, unknown = unknown(T.self, in: stored)
        guard !unread.isEmpty || !unknown.isEmpty, var list = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return String(decoding: data, as: UTF8.self)
        }
        if !unknown.isEmpty {
            list = list.map { element in
                guard let item = element as? [String: Any], let id = item["id"] as? String, let more = unknown[id] else { return element }
                return item.merging(more) { mine, _ in mine }
            }
        }
        for one in unread {
            if let element = try? JSONSerialization.jsonObject(with: one, options: [.fragmentsAllowed]) { list.append(element) }
        }
        guard let merged = try? JSONSerialization.data(withJSONObject: list) else { return stored }
        return String(decoding: merged, as: UTF8.self)
    }

    /// By its id, what each item that reads says that this version doesn't know.
    private static func unknown<T: Codable>(_ type: T.Type, in stored: String) -> [String: [String: Any]] {
        guard let raw = try? JSONSerialization.jsonObject(with: Data(stored.utf8), options: [.fragmentsAllowed]) as? [Any] else { return [:] }
        return raw.reduce(into: [:]) { all, element in
            guard let item = element as? [String: Any], let id = item["id"] as? String,
                  let data = try? JSONSerialization.data(withJSONObject: item), let read = try? JSONDecoder().decode(T.self, from: data),
                  let again = try? JSONEncoder().encode(read), let known = try? JSONSerialization.jsonObject(with: again) as? [String: Any]
            else { return }
            let more = item.filter { known[$0.key] == nil && !($0.value is NSNull) }
            if !more.isEmpty { all[id] = more }
        }
    }
}
