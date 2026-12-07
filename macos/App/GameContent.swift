import Foundation
import SwiftUI

// MARK: - Token lanes

/// Real Claude tokens arrive in three lanes, each worth its real API price.
enum Lane: Int, CaseIterable, Identifiable, Codable {
    case output, context, cached
    var id: Int { rawValue }
    var emoji: String { ["✍️", "📥", "♻️"][rawValue] }
    var name: String { ["Fresh Output", "Context", "Cache Reads"][rawValue] }
    var short: String { ["Output", "Context", "Cache"][rawValue] }
    var blurb: String {
        ["Tokens Claude wrote. Rare and precious",
         "Prompts and cache writes",
         "Re-read context. Cheap, but oceans of it"][rawValue]
    }
    var color: Color {
        [Color(red: 1.0, green: 0.80, blue: 0.35),
         Color(red: 0.45, green: 0.75, blue: 1.0),
         Color(red: 0.55, green: 0.85, blue: 0.55)][rawValue]
    }
}

// MARK: - Buildings

struct BuildingDef {
    enum Kind { case throughput, capacity, synthetic, value }
    let emoji: String
    let name: String
    let flavor: String
    let kind: Kind
    let baseCost: Double
    /// tokens/sec (throughput), tokens (capacity), fraction of the 7-day
    /// average (synthetic) or value bonus (value), per building.
    let effect: Double
}

enum GameContent {
    /// In-game dollars per real API dollar: a token sells for its API price
    /// per *million* tokens (an Opus 5.5 output token: $20).
    static let valueScale = 1e6

    /// Tuned with tools/balance_sim.py against real usage replayed for two years.
    static let buildings: [BuildingDef] = [
        BuildingDef(emoji: "🐒", name: "Prompt Monkey", flavor: "Types 'make it better' on loop", kind: .throughput, baseCost: 500, effect: 0.25),
        BuildingDef(emoji: "🤖", name: "Junior Agent", flavor: "Ships code. Sometimes it compiles", kind: .throughput, baseCost: 8_000, effect: 2.5),
        BuildingDef(emoji: "🖥️", name: "GPU Rack", flavor: "Doubles as a space heater", kind: .throughput, baseCost: 250_000, effect: 25),
        BuildingDef(emoji: "🗄️", name: "Cache Vault", flavor: "Holds the tokens you can't process yet", kind: .capacity, baseCost: 200_000, effect: 2_000_000),
        BuildingDef(emoji: "🏭", name: "Data Center", flavor: "Visible from low orbit", kind: .throughput, baseCost: 10_000_000, effect: 300),
        BuildingDef(emoji: "⚛️", name: "Fusion Plant", flavor: "Finally, enough power for one more prompt", kind: .throughput, baseCost: 400_000_000, effect: 4_000),
        BuildingDef(emoji: "🛰️", name: "Orbital Cluster", flavor: "Distills synthetic data from your real habits", kind: .synthetic, baseCost: 1e9, effect: 0.02),
        BuildingDef(emoji: "☀️", name: "Dyson Cloud", flavor: "Wraps a star. Makes every token shine", kind: .value, baseCost: 3e10, effect: 0.10),
    ]
    static let costGrowth = 1.15

    /// Each building gets x2 upgrades when you own this many of it.
    static let tierThresholds = [10, 25, 50, 100, 150, 200]
    static let tierCostFactor: [Double] = [10, 50, 500, 5_000, 50_000, 500_000]
    static let tierNames = ["Fine-tuned", "Distilled", "Turbo", "Quantized", "Agentic", "Transcendent"]

    /// Clicking upgrades: x2 tokens per ship, and +1% of throughput per ship each.
    static let clickUpgrades: [(name: String, cost: Double, clicksNeeded: Int)] = [
        ("Better Prompts", 2_000, 25),
        ("Mechanical Keyboard", 25_000, 100),
        ("System Prompt Mastery", 500_000, 300),
        ("10x Engineer Energy", 20_000_000, 800),
        ("Ship on Fridays", 1e9, 2_000),
    ]

    // Tank
    static let baseCapacity = 2_000_000.0
    static let baseSynthetic = 0.05          // everyone distills 5% of their 7-day average
    static let maxSynthetic = 1.0

    // Refining: each level multiplies a lane's price by 1.5 and costs 10x more.
    static let refineBase: [Double] = [20_000, 200_000, 2_000_000]
    static let refineGrowth = 10.0
    static let refineStep = 1.5

    // IPO
    static let ipoThreshold = 5e9
    static let shareBonus = 0.03
    /// Shares are owed on *lifetime* earnings by cube root: 10 at $5B, 20 at
    /// $40B, 100 at $5T. Shares boost income, income grows lifetime; the cube
    /// root keeps that loop slow (~80 shares after a year in the simulator).
    static func sharesOwed(lifetime: Double) -> Int {
        guard lifetime.isFinite, lifetime > 0 else { return 0 }
        return Int(min(1e9, floor(10 * cbrt(lifetime / ipoThreshold))))
    }
    static func lifetimeFor(shares n: Int) -> Double { ipoThreshold * pow(Double(n) / 10, 3) }

    /// Timed perks can be banked at most this far ahead.
    static let maxPerkBank: TimeInterval = 3600
    static let rushThreshold = 1.0           // real $ in the last 10 minutes
    static let streakBonus = 0.05            // per day, up to 10 days
}

// MARK: - Perks (one-off, paid with Burn credits)

enum Perk: String, CaseIterable, Identifiable {
    case overclock, angel, ghostwriter
    var id: String { rawValue }
    var emoji: String { ["overclock": "⚡", "angel": "😇", "ghostwriter": "👻"][rawValue]! }
    var name: String { ["overclock": "Overclock", "angel": "Angel Investor", "ghostwriter": "Ghostwriter"][rawValue]! }
    var detail: String {
        switch self {
        case .overclock: return "x2 token value for 10 minutes"
        case .angel: return "30 minutes of income now (+30% cost each time)"
        case .ghostwriter: return "Auto-ships 10 times a second for 5 minutes"
        }
    }
}

// MARK: - Research (permanent, paid with Burn credits)

struct ResearchDef: Identifiable {
    let id: String
    let emoji: String
    let name: String
    let detail: String
    let maxLevel: Int?           // nil: unlimited
    let baseCost: Double
    let growth: Double
    let requires: (String, Int)?
    let column: Int              // position in the lab grid
    let row: Int

    func cost(level: Int) -> Double { baseCost * pow(growth, Double(level)) }
}

enum Research {
    static let all: [ResearchDef] = [
        ResearchDef(id: "craft", emoji: "👆", name: "Prompt Craft", detail: "Ships process x3 tokens per level",
                    maxLevel: 3, baseCost: 15, growth: 2, requires: nil, column: 0, row: 0),
        ResearchDef(id: "lucky", emoji: "🍀", name: "Lucky Tokens", detail: "Golden tokens show up 25% more often per level",
                    maxLevel: 3, baseCost: 30, growth: 2, requires: ("craft", 1), column: 0, row: 1),
        ResearchDef(id: "lawyer", emoji: "📜", name: "Contract Lawyer", detail: "Contract rewards +50% per level; level 2 adds a 4th contract",
                    maxLevel: 2, baseCost: 50, growth: 2, requires: ("lucky", 1), column: 0, row: 2),

        ResearchDef(id: "tanks", emoji: "🫙", name: "Bigger Tanks", detail: "Tank capacity x1.5 per level",
                    maxLevel: 5, baseCost: 20, growth: 2, requires: nil, column: 1, row: 0),
        ResearchDef(id: "recycle", emoji: "♻️", name: "Overflow Recycling", detail: "Spilled tokens still sell for 10% per level",
                    maxLevel: 3, baseCost: 30, growth: 2, requires: ("tanks", 1), column: 1, row: 1),
        ResearchDef(id: "synth", emoji: "🧪", name: "Synthetic Data", detail: "+5% of your 7-day average distilled into the tank per level",
                    maxLevel: 5, baseCost: 60, growth: 1.8, requires: ("tanks", 2), column: 1, row: 2),

        ResearchDef(id: "cache", emoji: "🏆", name: "Golden Cache", detail: "+10% token value per level, forever",
                    maxLevel: nil, baseCost: 25, growth: 1.6, requires: nil, column: 2, row: 0),
        ResearchDef(id: "rush", emoji: "🔥", name: "Afterburner", detail: "Rush Hour: half the real spend needed, +50% bonus per level",
                    maxLevel: 3, baseCost: 40, growth: 2, requires: ("cache", 1), column: 2, row: 1),
        ResearchDef(id: "streak", emoji: "🛡️", name: "Streak Insurance", detail: "One quiet day no longer breaks your streak",
                    maxLevel: 1, baseCost: 80, growth: 1, requires: ("rush", 1), column: 2, row: 2),
    ]
    static func byID(_ id: String) -> ResearchDef? { all.first { $0.id == id } }
}

// MARK: - Daily contracts

struct Contract: Codable, Identifiable {
    var id: String               // template id
    var target: Double
    var claimed = false
}

struct ContractDay: Codable {
    var day: String
    var contracts: [Contract]
}

/// Today's in-game activity, for contracts and the ledger.
struct DayStat: Codable {
    var realIngested = 0.0       // real $ that flowed into the tank
    var tokensIn = 0.0
    var processed = 0.0          // tokens
    var earned = 0.0
    var spilled = 0.0            // tokens lost to overflow
    var built = 0
    var golden = 0
    var ships = 0
    var refines = 0
    var rushSeconds = 0.0
}

// MARK: - Random events

struct TimedEffect: Codable, Identifiable {
    var id = UUID()
    var label: String
    var valueMult = 1.0
    var throughputMult = 1.0
    var monkeyMult = 1.0
    var until: Date
}

struct GameEvent: Identifiable {
    struct Option: Identifiable {
        let id = UUID()
        let label: String
        let action: @MainActor (GameModel) -> String
    }
    let id = UUID()
    let emoji: String
    let title: String
    let text: String
    let options: [Option]
    let expires: Date
}
