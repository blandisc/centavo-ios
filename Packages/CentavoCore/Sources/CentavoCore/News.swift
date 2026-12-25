import Foundation

/// Which news a person is told, and what they were told already. Kept by news and not by version:
/// whoever skipped two versions gets both at once, and one added later to the same version still
/// reaches those who had opened it.
public enum NewsLedger {
    /// What is written down the first time an app that knows of news opens. `known`: every id there
    /// is. Someone new is told nothing (the welcome is theirs); someone who had the app, everything.
    public static func opening(stored: String?, isNewPerson: Bool, known: [String]) -> String {
        stored ?? (isNewPerson ? encode(known) : "")
    }

    /// The ones not told yet, in the order they came, newest version first.
    public static func untold(_ ids: [String], stored: String) -> [String] {
        let told = Set(decode(stored))
        return ids.filter { !told.contains($0) }
    }

    /// Once shown, all of them are told: what didn't fit is in «Novedades».
    public static func telling(_ ids: [String], stored: String) -> String {
        let told = decode(stored)
        return encode(told + ids.filter { !told.contains($0) })
    }

    static func decode(_ stored: String) -> [String] {
        stored.split(separator: ",").map(String.init)
    }

    static func encode(_ ids: [String]) -> String { ids.joined(separator: ",") }
}
