import Foundation

public extension String {
    /// One period where a sentence ends in an hour: «9 a. m.. Los siguientes» had two
    /// (2026-12-25). Three in a row, «...», stay.
    var withSingleStops: String {
        replacingOccurrences(of: #"(?<!\.)\.\.(?!\.)"#, with: ".", options: .regularExpression)
    }
}
