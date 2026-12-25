import SwiftUI

/// One currency inside a currency menu: its flag and full name («🇲🇽 Peso mexicano»). The same in
/// every menu that picks a currency (the expense's, «Moneda principal», «Mi dinero»), so they read
/// as one (owner, 2026-11-15); before, one said «MXN», another «Pesos (MXN)», another «pesos».
/// The system's menu draws it, with the checkmark on the one chosen (it shows no subtitle).
struct CurrencyOption: View {
    let code: String

    init(_ code: String) {
        self.code = code
    }

    var body: some View {
        Text(CurrencyPreference.flagged(code))
    }
}

/// The options of a currency menu, each tagged with its code.
struct CurrencyOptions: View {
    let codes: [String]

    var body: some View {
        ForEach(codes, id: \.self) { code in
            CurrencyOption(code).tag(code)
        }
    }
}

/// «MXN ⌄»: what a currency menu shows beside an amount (the expense's, the welcome's budget).
struct CurrencyMenuLabel: View {
    let code: String

    var body: some View {
        HStack(spacing: Theme.Space.xxs) {
            Text(code)
                .font(.ticket(.label))
                .tracking(Theme.Tracking.label)
            Image(systemName: "chevron.down") // ds-allow: parte de «MXN ⌄»: lleva el color de la moneda
                .font(Theme.Symbol.regular)
                .imageScale(.small)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Theme.brass)
    }
}

enum CurrencySymbol {
    /// What goes before an amount being typed.
    static func of(_ code: String) -> String {
        // In the United States its own is «$», as in every other figure; there, the peso says which it is.
        let isHome = Locale.current.region?.identifier == "US" && CurrencyPreference.current == "USD"
        return switch code {
        case "USD" where isHome: "$"
        case "MXN" where isHome: "MX$"
        case "MXN": "$"
        case "USD": "US$"
        case "EUR": "€"
        // Apart from the figure: «COP 8,000», not «COP8,000».
        default: code + "\u{00A0}"
        }
    }
}
