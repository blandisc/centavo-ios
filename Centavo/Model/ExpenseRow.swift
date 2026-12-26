import CentavoCore
import Foundation

extension Expense {
    var backedUp: BackupExpense {
        var row = BackupExpense(amount: amount, date: date, merchant: merchant)
        row.currencyMarker = currencyMarker
        row.card = card
        row.category = category
        row.rawAmount = rawAmount
        row.rawNotice = rawNotice
        row.latitude = latitude
        row.longitude = longitude
        row.placeName = placeName
        row.repeatsMonthly = repeatsMonthly
        row.repeatsThrough = repeatsThrough
        row.repeatDay = repeatDay
        row.repeatRule = repeatRule
        row.isRepeat = isRepeat
        row.fixedID = fixedID
        row.fixedOf = fixedOf
        row.maybeRepeated = maybeRepeated
        row.displayName = displayName
        row.categorySource = categorySource
        row.countedAmount = countedAmount.map(BackupNumber.text)
        row.uncountedReason = uncountedReason
        return row
    }

    /// A damaged amount stops the whole restore instead of becoming $0.
    convenience init(backup row: BackupExpense) throws {
        guard let amount = row.amountValue, let counted = row.countedValue else {
            throw DailyBackup.Failure.unreadable(.damaged)
        }
        self.init(amount: amount, currencyMarker: row.currencyMarker, merchant: row.merchant, card: row.card,
                  date: row.date, category: row.category, rawAmount: row.rawAmount)
        rawNotice = row.rawNotice
        latitude = row.latitude
        longitude = row.longitude
        placeName = row.placeName
        repeatsMonthly = row.repeatsMonthly
        repeatsThrough = row.repeatsThrough
        repeatDay = row.repeatDay
        repeatRule = row.repeatRule
        isRepeat = row.isRepeat
        fixedID = row.fixedID
        fixedOf = row.fixedOf
        maybeRepeated = row.maybeRepeated
        displayName = row.displayName
        categorySource = row.categorySource
        countedAmount = counted
        uncountedReason = row.uncountedReason
    }

    /// Says all that `other` says, but for which one it is: its id, and the fraction of a second that goes
    /// with it. Only what differs is written: what isn't touched isn't sent to iCloud.
    func say(as other: Expense) {
        func put<Value: Equatable>(_ path: ReferenceWritableKeyPath<Expense, Value>) {
            if self[keyPath: path] != other[keyPath: path] { self[keyPath: path] = other[keyPath: path] }
        }
        put(\.amount); put(\.currencyMarker); put(\.merchant); put(\.card); put(\.category); put(\.rawAmount); put(\.rawNotice)
        put(\.latitude); put(\.longitude); put(\.placeName)
        put(\.repeatsMonthly); put(\.repeatsThrough); put(\.repeatDay); put(\.repeatRule); put(\.isRepeat); put(\.fixedOf)
        put(\.maybeRepeated); put(\.displayName); put(\.categorySource); put(\.countedAmount); put(\.uncountedReason)
        if !FixedTwins.areTwins(date, other.date) { date = other.date }
        if fixedID == nil { put(\.fixedID) }
    }
}
