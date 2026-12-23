import CentavoCore
import SwiftUI

/// The big field where an amount is typed: decimal pad, thousands put in while typing,
/// receipt figures. The same in the expense sheet, the budget and the fixed expenses.
///
///     AmountInputField("Monto", text: $amountText, prompt: "0.00", identifier: "monto")
///         .focused($amountFocused)
struct AmountInputField: View {
    enum Size {
        /// 44 pt, tight tracking: the first row of a sheet's form.
        case regular
        /// 68 pt, brass: the figure that leads the page, being typed (the welcome's budget).
        case hero
    }

    let title: String
    @Binding var text: String
    var prompt: String = "0"
    var size: Size = .regular
    var identifier: String?
    /// «$», in front of what is typed and of its size.
    var symbol: String?
    /// What was pasted, read whole, when it carried what the decimal pad cannot type: a
    /// currency («USD 25.00», «€20») or a minus («-$50», «(50.00)»). The field keeps only the
    /// figure; the screen decides what to do with the rest (2026-11-18).
    var onPaste: ((ParsedAmount) -> Void)?
    /// A paste with no amount in it («Pedido 4521 total»): the field went back to what it held
    /// (passed here), and the screen says why (2026-11-18). `isOneFigure`: it was a single figure
    /// that doesn't read as an amount («1,234,567,890,123»: too many digits), not words.
    var onUnreadablePaste: ((_ restored: String, _ isOneFigure: Bool) -> Void)?

    /// A literal title (what VoiceOver calls the field): looked up in the catalog. The prompt
    /// is a figure («0.00») and is shown as it is.
    init(_ title: LocalizedStringResource, text: Binding<String>, prompt: String = "0", size: Size = .regular,
         identifier: String? = nil, symbol: String? = nil, onPaste: ((ParsedAmount) -> Void)? = nil,
         onUnreadablePaste: ((_ restored: String, _ isOneFigure: Bool) -> Void)? = nil) {
        self.init(String(localized: title), text: text, prompt: prompt, size: size,
                  identifier: identifier, symbol: symbol, onPaste: onPaste, onUnreadablePaste: onUnreadablePaste)
    }

    /// A title made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: String = "0", size: Size = .regular,
                            identifier: String? = nil, symbol: String? = nil, onPaste: ((ParsedAmount) -> Void)? = nil,
                            onUnreadablePaste: ((_ restored: String, _ isOneFigure: Bool) -> Void)? = nil) {
        self.title = String(title)
        self._text = text
        self._typed = State(initialValue: text.wrappedValue)
        self.prompt = prompt
        self.size = size
        self.identifier = identifier
        self.symbol = symbol
        self.onPaste = onPaste
        self.onUnreadablePaste = onUnreadablePaste
    }

    @Environment(\.multilineTextAlignment) private var alignment
    @State private var width: CGFloat = Theme.Space.none
    /// What the field holds while the fingers move (`GroupsThousands`).
    @State private var typed: String
    @ScaledMetric(relativeTo: .largeTitle) private var fullSize = TicketStyle.amountInput.size
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = TicketStyle.hero.size

    /// The figure's size: whole while it fits, smaller as it grows, never cut (G2, 2026-12-22: a
    /// field being typed in ignores `minimumScaleFactor`, and a long amount lost its start). The
    /// ticket's type is monospaced, so how much fits is known without drawing it.
    private var fitted: CGFloat {
        let full = size == .regular ? fullSize : heroSize
        let count = CGFloat(max(typed.count, 1) + (symbol?.count ?? 0))
        guard width > 0 else { return full }
        let each = width / (count + Theme.Size.amountCursorRoom)
        return min(full, max(each / TicketFont.advance, TicketStyle.body.size))
    }

    var body: some View {
        HStack(spacing: Theme.Space.none) {
            if let symbol, !isCentered { sign(symbol) }
            if isCentered {
                // The field takes the whole row and the sign goes with the figure, both centred
                // as one («$0.00», G2, 2026-12-23).
                field
                    .padding(.leading, signWidth)
                    .overlay {
                        if let symbol { sign(symbol).offset(x: signShift) }
                    }
            } else if size == .hero {
                // The cursor is as tall as the whole line and reached what is over the figure.
                field.mask { Rectangle().padding(.top, cursorTrim).padding(.bottom, Theme.Space.xxs) }
            } else {
                field
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Trimmed to the digits, as `heroFigure()`: the figure stays put between typed and shown.
        .padding(.leading, size == .hero ? Theme.Space.outset : Theme.Space.none)
        .padding(.top, size == .hero ? Theme.Space.heroTrimTop : Theme.Space.none)
        .padding(.bottom, size == .hero ? Theme.Space.heroTrim : Theme.Space.none)
        .anchorsRowSeparator()
    }

    private var isCentered: Bool { alignment == .center && size == .regular }
    /// The width of one character: the ticket's type is monospaced.
    private var advance: CGFloat { fitted * TicketFont.advance }
    private var signWidth: CGFloat { advance * CGFloat(symbol?.count ?? 0) }
    /// From the middle of the row to the sign's: half of the figure it goes before.
    private var signShift: CGFloat { -advance * CGFloat(typed.isEmpty ? prompt.count : typed.count) / 2 }

    /// «$», quiet while nothing is typed.
    private func sign(_ symbol: String) -> some View {
        Text(symbol)
            .font(TicketFont.fixed(size: fitted, weight: .medium))
            .foregroundStyle(typed.isEmpty ? Theme.faint : tint)
            .lineLimit(1)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The air over the digits, as big as the figure is now.
    private var cursorTrim: CGFloat { -Theme.Space.heroTrimTop * fitted / heroSize }

    private var tint: Color { size == .hero ? Theme.brass : Theme.ink }

    private var field: some View {
        TextField(title, text: $typed, prompt: Text(prompt).foregroundStyle(Theme.faint))
            .font(TicketFont.fixed(size: fitted, weight: .medium))
            .lineLimit(1)
            .multilineTextAlignment(alignment)
            .foregroundStyle(tint)
            .keyboardType(.decimalPad)
            .modifier(GroupsThousands(typed: $typed, text: $text, onPaste: onPaste, onUnreadablePaste: onUnreadablePaste))
            .anchorsRowSeparator()
            .accessibilityIdentifier(identifier ?? "")
    }
}

/// A one-line text field in the ticket's type: comercio, nombre, nota.
struct TicketTextField: View {
    let title: String
    @Binding var text: String
    var prompt: String
    var identifier: String?

    /// A literal title (what VoiceOver calls the field): looked up in the catalog. The prompt
    /// is shown as it is: pass `String(localized: "…")` when it is words, not a name.
    init(_ title: LocalizedStringResource, text: Binding<String>, prompt: String, identifier: String? = nil) {
        self.init(String(localized: title), text: text, prompt: prompt, identifier: identifier)
    }

    /// A title made at run time, shown as it is.
    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: String, identifier: String? = nil) {
        self.title = String(title)
        self._text = text
        self.prompt = prompt
        self.identifier = identifier
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
            .ticketField()
            .accessibilityIdentifier(identifier ?? "")
    }
}

extension View {
    /// What makes a text field the ticket's (owner, 2026-11-16, D8-A): its letter and spacing,
    /// ink for what's typed, and the row's line starting at its edge. Every `TextField` wears it
    /// (`Tools/lint-design.py`, `ticket-field`); the prompt stays `Theme.faint`.
    func ticketField(_ style: TicketStyle = .field) -> some View {
        font(.ticket(style))
            .tracking(Theme.Tracking.detail)
            .foregroundStyle(Theme.ink)
            .anchorsRowSeparator()
    }

    /// The line under a form row starts at this field's edge. Left alone, iOS starts it at the
    /// row's first text: beside a field that is the currency menu, and under «Monto» the line
    /// showed only beneath «MXN», as if broken (owner, 2026-11-14). Every field component carries
    /// it (`Tools/lint-design.py`, `field-separator`).
    func anchorsRowSeparator() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct GroupsThousands: ViewModifier {
    /// What the field holds: for a moment, without its commas.
    @Binding var typed: String
    /// The amount the screen reads: always written with its commas.
    @Binding var text: String
    let onPaste: ((ParsedAmount) -> Void)?
    let onUnreadablePaste: ((_ restored: String, _ isOneFigure: Bool) -> Void)?
    /// The commas about to go in, once the fingers rest.
    @State private var commas: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onChange(of: typed) { old, new in read(old: old, new: new) }
            // Put there by the screen: an expense being corrected, a sentence, a chip.
            .onChange(of: text, initial: true) { _, new in
                if AmountTyping.grouped(typed) != new { typed = new }
            }
    }

    private func read(old: String, new: String) {
        commas?.cancel()
        let commaIsDecimal = Locale.current.decimalSeparator == ","
        switch AmountFieldEdit.read(old: old, new: new, commaIsDecimal: commaIsDecimal) {
        case .typed(let shown):
            if text != shown { text = shown }
            guard shown != new else { return }
            if AmountFieldEdit.canWait(from: new, to: shown) { rest(new, shown: shown) } else { typed = shown }
        case .pasted(let shown, carried: let carried):
            // A currency or a minus the field cannot keep goes to the screen, not away
            // (2026-11-18).
            if let carried { onPaste?(carried) }
            if text != shown { text = shown }
            if shown != new { typed = shown }
        case .unreadable:
            // «Pedido 4521 total $230» became 4,521,230 with nothing said (2026-11-18): the
            // field goes back to what it held, and the screen says why.
            typed = old
            onUnreadablePaste?(AmountTyping.grouped(old), AmountFieldEdit.isOneFigure(new))
        }
    }

    /// iOS drops the keys on their way when the app rewrites the field: «12345678» typed fast
    /// stayed at 1,234 (2026-12-23). The commas wait for a pause; the amount doesn't.
    private func rest(_ new: String, shown: String) {
        commas = Task { @MainActor in
            try? await Task.sleep(for: Theme.Motion.typingPause)
            guard !Task.isCancelled, typed == new else { return }
            typed = shown
        }
    }
}

/// What a change in the amount field was, and what the field shows after it (2026-11-18).
///
/// A paste is told apart by what it is, not by how much the text grew: «12,50» pasted over
/// «89.00» kept the same length, was read the field's way (commas are thousands) and saved
/// 1,250. Typing on the decimal pad puts in or takes out one run of characters; the field's
/// own rewrite («1,2345» → «12,345») is already written its way. Anything else, or anything
/// with what the pad cannot type («-», «$», letters), is read whole like any amount.
enum AmountFieldEdit: Equatable {
    /// Typed (or the field's own rewrite): what the field shows, thousands put in.
    case typed(String)
    /// Pasted and read whole: what the field shows, and the reading when it carried a
    /// currency or a sign the field cannot keep.
    case pasted(String, carried: ParsedAmount?)
    /// Pasted, and no amount in it: the field keeps what it held.
    case unreadable

    /// Whether the rewrite can come a moment later: when only the thousands commas move. A decimal
    /// comma must be a point before the next key.
    static func canWait(from typed: String, to shown: String) -> Bool {
        !typed.hasSuffix(",") && typed.filter { $0 != "," } == shown.filter { $0 != "," }
    }

    static func read(old: String, new: String, commaIsDecimal: Bool) -> AmountFieldEdit {
        guard isPaste(old: old, new: new) else {
            var typed = new
            // Where the decimal pad has a "," key, the comma just typed is the decimal point;
            // the commas already there are the thousands this put in.
            // Also typed in the middle («125» → «12,5»): dropped there, it saved ten times more.
            // Not the field's own commas going in («1234» → «1,234»).
            if commaIsDecimal, typed.count == old.count + 1, typed != AmountTyping.grouped(old), let at = typedComma(old: old, new: typed) {
                typed.replaceSubrange(at...at, with: ".")
            }
            return .typed(AmountTyping.grouped(typed))
        }
        // Read like any amount, so «12,50» is twelve fifty and «1.234,56» is a thousand, then
        // written the way the field writes.
        guard let parsed = AmountParser.parse(new) else { return .unreadable }
        var typed = new
        let pasted = parsed.value.magnitude
        let asWritten = Decimal(string: new.replacingOccurrences(of: ",", with: ""), locale: AmountTyping.written)
        if asWritten != pasted {
            typed = BackupNumber.text(pasted)
            if let dot = typed.firstIndex(of: "."), typed[typed.index(after: dot)...].count == 1 { typed += "0" }
        }
        let carries = new.contains { !isWritten($0) }
        return .pasted(AmountTyping.grouped(typed), carried: carries ? parsed : nil)
    }

    /// Where the «,» just typed is: `new` is `old` with that one comma put in.
    private static func typedComma(old: String, new: String) -> String.Index? {
        for index in new.indices where new[index] == "," {
            var without = new
            without.remove(at: index)
            if without == old { return index }
        }
        return nil
    }

    /// Whether `new` came in whole rather than typed.
    static func isPaste(old: String, new: String) -> Bool {
        guard !new.isEmpty else { return false }
        if new.contains(where: { !isWritten($0) }) { return true }
        let before = Array(old)
        let after = Array(new)
        // Keys typed fast arrive together («1,850» → «1,85000»): still typed.
        if !old.isEmpty, new.hasPrefix(old), new.dropFirst(old.count).allSatisfy({ $0.isASCII && $0.isNumber }) { return false }
        // One key typed, or one run taken out (delete, cut).
        if after.count == before.count + 1, removesOneRun(from: after, leaving: before) { return false }
        if after.count < before.count, removesOneRun(from: before, leaving: after) { return false }
        // One key over a selection: «234» of «1,234» selected and «5» typed left «1,5», read as
        // a pasted decimal comma, 1.5 instead of 15 (2026-11-18). A one-digit paste is the same.
        if replacesWithOneDigit(from: before, to: after) { return false }
        // Already written the field's way: its own rewrite, or a paste that reads the same.
        return AmountTyping.grouped(new) != new
    }

    /// Whether `text` is one figure: its digits with only separators and spaces between them,
    /// and no more letters than a currency code («USD 1,234,567,890,123», «$12,34,5»), not
    /// words with numbers («Pedido 4521 total $230»).
    static func isOneFigure(_ text: String) -> Bool {
        guard let first = text.firstIndex(where: \.isNumber),
              let last = text.lastIndex(where: \.isNumber) else { return false }
        let between = text[first...last].allSatisfy { $0.isNumber || $0 == "," || $0 == "." || $0.isWhitespace }
        return between && text.filter(\.isLetter).count <= 3
    }

    /// What the field writes itself: digits, its thousands commas and the decimal point.
    private static func isWritten(_ character: Character) -> Bool {
        (character.isNumber && character.isASCII) || character == "," || character == "."
    }

    /// Whether `after` is `before` with one run (a selection) replaced by a single digit.
    private static func replacesWithOneDigit(from before: [Character], to after: [Character]) -> Bool {
        let shortest = min(before.count, after.count)
        var start = 0
        while start < shortest, before[start] == after[start] { start += 1 }
        var tail = 0
        while start + tail < shortest, before[before.count - 1 - tail] == after[after.count - 1 - tail] {
            tail += 1
        }
        guard after.count - tail - start == 1 else { return false }
        let key = after[start]
        return key.isNumber && key.isASCII
    }

    /// Whether `shorter` is `longer` with one run of characters taken out.
    private static func removesOneRun(from longer: [Character], leaving shorter: [Character]) -> Bool {
        var start = 0
        while start < shorter.count, longer[start] == shorter[start] { start += 1 }
        let tail = shorter.count - start
        return longer.suffix(tail).elementsEqual(shorter.suffix(tail))
    }
}

#Preview("Campos") {
    @Previewable @State var amount = "1,234.50"
    @Previewable @State var name = ""
    Form {
        Section {
            AmountInputField("Monto", text: $amount, prompt: "0.00")
            TicketTextField("Comercio", text: $name, prompt: "Tienda, taxi…")
        }
        .listRowBackground(Theme.surface)
        Section {
            AmountInputField("Presupuesto", text: $name, prompt: "0", size: .hero, symbol: "$")
        }
        .listRowBackground(Theme.surface)
    }
    .ticketForm()
    .ticketPreview()
}
