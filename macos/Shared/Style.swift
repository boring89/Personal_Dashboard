import SwiftUI

// MARK: - Style

enum Gold {
    static let light = Color(red: 1.00, green: 0.945, blue: 0.722)
    static let mid = Color(red: 0.910, green: 0.761, blue: 0.353)
    static let deep = Color(red: 0.722, green: 0.525, blue: 0.169)
    static let gradient = LinearGradient(colors: [deep, mid, light, mid, deep],
                                         startPoint: .leading, endPoint: .trailing)
    static let bg = Color(red: 0.043, green: 0.039, blue: 0.031)
    static let card = Color(red: 0.094, green: 0.082, blue: 0.067)
    static let border = Color(red: 0.831, green: 0.651, blue: 0.290).opacity(0.35)
    static let secondary = Color(red: 0.639, green: 0.604, blue: 0.525)
}

/// The currency real spend is shown in. Amounts are kept in USD everywhere
/// and converted only for display.
enum Currency {
    static let codes = ["USD", "TWD", "JPY", "EUR", "GBP", "CNY", "HKD", "KRW"]
    /// Rough rates per USD, used until live rates have been fetched.
    static let fallback: [String: Double] = ["USD": 1, "TWD": 31.5, "JPY": 150, "EUR": 0.92, "GBP": 0.78,
                                             "CNY": 7.2, "HKD": 7.8, "KRW": 1400]
    static var code = "USD"
    static var rate = 1.0

    static func set(code: String, rate: Double?) {
        let c = codes.contains(code) ? code : "USD"
        self.code = c
        self.rate = c == "USD" ? 1 : (rate ?? fallback[c] ?? 1)
    }

    static func formatter(_ code: String = Currency.code) -> NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = code
        f.locale = Locale(identifier: "en_US")
        return f
    }
    static var symbol: String { formatter().currencySymbol ?? "$" }
}

enum Fmt {
    /// Format a USD amount in the chosen display currency.
    static func usd(_ v: Double, digits: Int? = nil) -> String {
        let f = Currency.formatter()
        let c = v * Currency.rate
        let d: Int
        if Currency.code == "USD" { d = digits ?? (c >= 1000 ? 0 : 2) }
        else { d = abs(c) >= 100 ? 0 : (digits ?? 2) }
        f.minimumFractionDigits = d
        f.maximumFractionDigits = d
        return f.string(from: NSNumber(value: c)) ?? "$0"
    }
    /// A small per-second rate, e.g. NT$0.43/s.
    static func rate(_ usdPerSecond: Double) -> String {
        let c = usdPerSecond * Currency.rate
        if c <= 0 { return Currency.symbol + "0/s" }
        return Currency.symbol + String(format: c >= 100 ? "%.0f" : c >= 1 ? "%.2f" : c >= 0.1 ? "%.3f" : "%.4f", c) + "/s"
    }
    static func compact(_ v: Int) -> String {
        let x = Double(v)
        switch abs(x) {
        case 1e9...: return String(format: "%.2fB", x / 1e9)
        case 1e6...: return String(format: "%.1fM", x / 1e6)
        case 1e3...: return String(format: "%.1fK", x / 1e3)
        default: return "\(v)"
        }
    }
}

extension View {
    func goldText() -> some View {
        overlay(Gold.gradient).mask(self)
    }
    func card(gilded: Bool = false) -> some View {
        padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Gold.card))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(gilded ? Gold.border : Color.white.opacity(0.06)))
    }
}

struct Label2: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .kerning(0.8)
            .foregroundStyle(Gold.secondary)
    }
}
