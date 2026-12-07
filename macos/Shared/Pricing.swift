import Foundation

/// USD per million tokens. Keep in step with PRICING in scripts/export_usage.py.
/// Cache writes: 1.25x input (5-minute TTL), 2x input (1-hour TTL).
struct Price {
    let input: Double
    let output: Double
    let cacheRead: Double
}

enum Pricing {
    static let table: [String: Price] = [
        "claude-fable-5-2": Price(input: 8, output: 40, cacheRead: 0.20),
        "claude-mythos-5-2": Price(input: 8, output: 40, cacheRead: 0.20),
        "claude-fable-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-mythos-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-fable-5": Price(input: 10, output: 50, cacheRead: 1.00),
        "claude-mythos-5": Price(input: 10, output: 50, cacheRead: 1.00),
        "claude-opus-5-5": Price(input: 4, output: 20, cacheRead: 0.20),
        "claude-opus-5": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-8": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-7": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-6": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-opus-4-5": Price(input: 5, output: 25, cacheRead: 0.50),
        "claude-sonnet-5-5": Price(input: 2, output: 10, cacheRead: 0.10),
        "claude-sonnet-5": Price(input: 2, output: 10, cacheRead: 0.20),
        "claude-sonnet-4-6": Price(input: 3, output: 15, cacheRead: 0.30),
        "claude-sonnet-4-5": Price(input: 3, output: 15, cacheRead: 0.30),
        "claude-haiku-5-5": Price(input: 0.10, output: 0.50, cacheRead: 0.01),
        "claude-haiku-4-5": Price(input: 1, output: 5, cacheRead: 0.10),
    ]
    /// Claude Haiku 5.5 bills prompts above 100K tokens at a higher rate.
    static let haiku55Long = Price(input: 0.50, output: 2.50, cacheRead: 0.05)
    static let fastMultiplier = 2.0

    private static let keysByLength = table.keys.sorted { $0.count > $1.count }

    static func price(for model: String) -> Price? {
        if let p = table[model] { return p }
        // Tolerate dated / suffixed ids such as claude-opus-4-5-20251101.
        return keysByLength.first(where: { model.hasPrefix($0) }).flatMap { table[$0] }
    }
}

struct Plan: Identifiable, Hashable {
    let id: String
    let name: String
    let fee: Double

    static let all = [
        Plan(id: "pro", name: "Pro", fee: 20),
        Plan(id: "max5", name: "Max 5x", fee: 100),
        Plan(id: "max20", name: "Max 20x", fee: 200),
    ]
    static func byID(_ id: String) -> Plan { all.first { $0.id == id } ?? all[1] }
}

struct Rank {
    let threshold: Double
    let icon: String
    let name: String
    let motto: String

    /// By projected API-equivalent spend for the month. Same tiers as the web page.
    static let all = [
        Rank(threshold: 3000, icon: "🐉", name: "Leviathan", motto: "Anthropic should name a data center after you"),
        Rank(threshold: 1000, icon: "🐋", name: "Whale", motto: "The tokens come to you"),
        Rank(threshold: 400, icon: "💎", name: "Token Tycoon", motto: "Burns cache like it's kindling"),
        Rank(threshold: 150, icon: "🎩", name: "High Roller", motto: "Comfortably ahead of the fee"),
        Rank(threshold: 50, icon: "💼", name: "Respectable", motto: "Getting your money's worth"),
        Rank(threshold: 0, icon: "🪙", name: "Pocket Change", motto: "The vault is mostly empty"),
    ]
    static func forProjection(_ usd: Double) -> Rank { all.first { usd >= $0.threshold } ?? all.last! }
}
