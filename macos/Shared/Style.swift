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

enum Fmt {
    static func usd(_ v: Double, digits: Int? = nil) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        let d = digits ?? (v >= 1000 ? 0 : 2)
        f.minimumFractionDigits = d
        f.maximumFractionDigits = d
        return f.string(from: NSNumber(value: v)) ?? "$0"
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
