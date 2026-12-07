import AppKit
import Foundation

struct Achievement: Identifiable {
    enum Category: String, CaseIterable {
        case shipping = "Shipping"
        case money = "Money"
        case empire = "Empire"
        case tank = "Token Tank"
        case daily = "Daily Grind"
        case luck = "Luck & Perks"
        case wallStreet = "Wall Street"
        case realBurn = "Real Burn"
        case secret = "Secret"
    }

    let id: String
    let emoji: String
    let name: String
    let detail: String
    let category: Category
    var hidden = false
    let check: @MainActor (GameModel) -> Bool
}

/// Each unlocked achievement adds +1% token value, forever (survives IPOs).
enum Achievements {
    static let bonusEach = 0.01

    static let all: [Achievement] = {
        typealias A = Achievement
        var list: [A] = [
            // Shipping
            A(id: "ship1", emoji: "👋", name: "Hello, World", detail: "Ship your first feature", category: .shipping) { $0.s.clicks >= 1 },
            A(id: "ship100", emoji: "🚢", name: "Ship It", detail: "Ship 100 features", category: .shipping) { $0.s.clicks >= 100 },
            A(id: "ship1k", emoji: "🏃", name: "Move Fast", detail: "Ship 1,000 features", category: .shipping) { $0.s.clicks >= 1_000 },
            A(id: "ship10k", emoji: "💥", name: "Break Things", detail: "Ship 10,000 features", category: .shipping) { $0.s.clicks >= 10_000 },

            // Money
            A(id: "earn1k", emoji: "🌱", name: "Seed Round", detail: "Earn $1K in total", category: .money) { $0.s.lifetimeEarned >= 1e3 },
            A(id: "earn1m", emoji: "🅰️", name: "Series A", detail: "Earn $1M in total", category: .money) { $0.s.lifetimeEarned >= 1e6 },
            A(id: "earn1b", emoji: "🦄", name: "Unicorn", detail: "Earn $1B in total", category: .money) { $0.s.lifetimeEarned >= 1e9 },
            A(id: "earn1t", emoji: "🏦", name: "Too Big to Fail", detail: "Earn $1T in total", category: .money) { $0.s.lifetimeEarned >= 1e12 },
            A(id: "earn1qa", emoji: "🌌", name: "Post-Scarcity", detail: "Earn $1Qa in total", category: .money) { $0.s.lifetimeEarned >= 1e15 },
            A(id: "rate100", emoji: "📈", name: "Revenue Positive", detail: "Make $100 per second", category: .money) { $0.s.bestIncome >= 100 },
            A(id: "rate10k", emoji: "🏒", name: "Hockey Stick", detail: "Make $10K per second", category: .money) { $0.s.bestIncome >= 1e4 },
            A(id: "rate1m", emoji: "🖨️", name: "Money Printer", detail: "Make $1M per second", category: .money) { $0.s.bestIncome >= 1e6 },

            // Empire
            A(id: "monkeys100", emoji: "🐒", name: "Infinite Monkeys", detail: "Own 100 Prompt Monkeys. One of them wrote Hamlet", category: .empire) { $0.s.owned[0] >= 100 },
            A(id: "gpu50", emoji: "🔥", name: "Space Heater", detail: "Own 50 GPU Racks", category: .empire) { $0.s.owned[2] >= 50 },
            A(id: "dc1", emoji: "🏭", name: "Hyperscaler", detail: "Build a Data Center", category: .empire) { $0.s.owned[4] >= 1 },
            A(id: "dyson", emoji: "☀️", name: "Kardashev II", detail: "Build a Dyson Cloud", category: .empire) { $0.s.owned[7] >= 1 },
            A(id: "fullstack", emoji: "🧱", name: "Full Stack", detail: "Own at least one of everything", category: .empire) { $0.s.owned.allSatisfy { $0 > 0 } },
            A(id: "headcount", emoji: "👥", name: "Headcount", detail: "Own 500 things in total", category: .empire) { $0.s.owned.reduce(0, +) >= 500 },
            A(id: "upg10", emoji: "🔧", name: "Optimizer", detail: "Buy 10 upgrades", category: .empire) { $0.s.upgrades.count >= 10 },
            A(id: "transcend", emoji: "✨", name: "Transcendence", detail: "Max out every upgrade tier on one building", category: .empire) { m in
                GameContent.buildings.indices.contains { m.tierCount($0) == GameContent.tierThresholds.count }
            },

            // Luck & perks
            A(id: "gold1", emoji: "🪙", name: "Lucky Penny", detail: "Catch a golden token", category: .luck) { $0.s.goldenCaught >= 1 },
            A(id: "gold25", emoji: "⛏️", name: "Gold Rush", detail: "Catch 25 golden tokens", category: .luck) { $0.s.goldenCaught >= 25 },
            A(id: "perk1", emoji: "💎", name: "Burn Baby Burn", detail: "Spend Burn credits on a perk", category: .luck) { $0.s.perksUsed >= 1 },
            A(id: "cache5", emoji: "🏆", name: "Cache Money", detail: "Research Golden Cache to level 5", category: .luck) { $0.level("cache") >= 5 },
            A(id: "event1", emoji: "🎲", name: "Plot Twist", detail: "Answer a random event", category: .luck) { $0.s.eventsSeen >= 1 },
            A(id: "event25", emoji: "🎭", name: "Seen It All", detail: "Live through 25 random events", category: .luck) { $0.s.eventsSeen >= 25 },
            A(id: "lab1", emoji: "🧪", name: "Lab Rat", detail: "Finish your first research", category: .luck) { !$0.s.research.isEmpty },
            A(id: "laball", emoji: "🧬", name: "Mad Scientist", detail: "Max out every research that has a maximum", category: .luck) { m in
                Research.all.allSatisfy { $0.maxLevel == nil || m.researchMaxed($0) }
            },

            // Token tank
            A(id: "proc1m", emoji: "⚙️", name: "Tokenizer", detail: "Process 1M tokens", category: .tank) { $0.s.lifetimeProcessed >= 1e6 },
            A(id: "proc100m", emoji: "🏗️", name: "Pipeline", detail: "Process 100M tokens", category: .tank) { $0.s.lifetimeProcessed >= 1e8 },
            A(id: "proc10b", emoji: "🌊", name: "Token Ocean", detail: "Process 10B tokens", category: .tank) { $0.s.lifetimeProcessed >= 1e10 },
            A(id: "refine5", emoji: "💠", name: "Refined Taste", detail: "Refine any lane to level 5", category: .tank) { $0.s.refine.contains { $0 >= 5 } },
            A(id: "refineall", emoji: "🔱", name: "Triple Distilled", detail: "Refine all three lanes to level 3", category: .tank) { $0.s.refine.allSatisfy { $0 >= 3 } },
            A(id: "thru10k", emoji: "🚿", name: "Firehose", detail: "Reach 10K tokens/sec of throughput", category: .tank) { $0.throughput >= 1e4 },
            A(id: "dry", emoji: "🏜️", name: "Bone Dry", detail: "Empty the tank completely with 10+ buildings", category: .tank) { m in
                m.tankTokens < 1 && m.s.owned.reduce(0, +) >= 10
            },
            A(id: "synth100", emoji: "🛸", name: "Self-Sufficient", detail: "Distill 100% of your 7-day average as synthetic data", category: .tank) { $0.syntheticFraction >= 1 },

            // Daily grind
            A(id: "contract1", emoji: "📜", name: "Signed", detail: "Complete a daily contract", category: .daily) { $0.s.contractsDone >= 1 },
            A(id: "contract25", emoji: "🗂️", name: "Contractor", detail: "Complete 25 daily contracts", category: .daily) { $0.s.contractsDone >= 25 },
            A(id: "contract100", emoji: "🏛️", name: "Government Work", detail: "Complete 100 daily contracts", category: .daily) { $0.s.contractsDone >= 100 },
            A(id: "rush1", emoji: "🔥", name: "Rush Hour", detail: "Trigger Rush Hour with real Claude usage", category: .daily) { $0.s.rushSeconds > 0 },
            A(id: "rush10h", emoji: "🌋", name: "Always On Fire", detail: "Spend 10 hours in Rush Hour", category: .daily) { $0.s.rushSeconds >= 36_000 },
            A(id: "streak3", emoji: "📅", name: "Habit", detail: "Use Claude 3 days in a row", category: .daily) { $0.streak >= 3 },
            A(id: "streak10", emoji: "🗓️", name: "Ten Day Streak", detail: "Use Claude 10 days in a row", category: .daily) { $0.streak >= 10 },
            A(id: "polyglot", emoji: "🎼", name: "Model Polyglot", detail: "Feed the tank tokens from 3 Claude model families", category: .daily) { $0.s.families.count >= 3 },

            // Wall Street
            A(id: "ipo1", emoji: "🔔", name: "Ring the Bell", detail: "IPO once", category: .wallStreet) { $0.s.ipos >= 1 },
            A(id: "ipo5", emoji: "🔁", name: "Serial Founder", detail: "IPO 5 times", category: .wallStreet) { $0.s.ipos >= 5 },
            A(id: "shares100", emoji: "🎩", name: "Majority Holder", detail: "Hold 100 shares", category: .wallStreet) { $0.s.shares >= 100 },

            // Real Claude usage
            A(id: "real50", emoji: "💸", name: "Big Spender", detail: "Burn $50 of real Claude usage in one day", category: .realBurn) { $0.todayBurn >= 50 },
            A(id: "real100", emoji: "🐋", name: "Whale Watching", detail: "Burn $100 of real Claude usage in one day", category: .realBurn) { $0.todayBurn >= 100 },
            A(id: "real250", emoji: "🐉", name: "Leviathan Day", detail: "Burn $250 of real Claude usage in one day", category: .realBurn) { $0.todayBurn >= 250 },
            A(id: "tok100m", emoji: "🔥", name: "Token Torcher", detail: "Torch 100M real tokens in one day", category: .realBurn) { $0.todayTokens >= 100_000_000 },
            A(id: "tok1b", emoji: "☄️", name: "Billion Token Day", detail: "Torch 1B real tokens in one day", category: .realBurn) { $0.todayTokens >= 1_000_000_000 },
            A(id: "life1k", emoji: "🧾", name: "Four Figures", detail: "$1,000 of real usage, all time", category: .realBurn) { $0.allTimeBurn >= 1_000 },
        ]
        // Secret ones: shown as ??? until unlocked
        list += [
            A(id: "nightowl", emoji: "🦉", name: "Night Owl", detail: "Play between 2 and 5 a.m.", category: .secret, hidden: true) { m in
                let h = Calendar.current.component(.hour, from: Date()); return m.isPlaying && (2..<5).contains(h)
            },
            A(id: "carpal", emoji: "🫠", name: "Carpal Tunnel", detail: "Ship 15 features within 2 seconds", category: .secret, hidden: true) { $0.burstClicks >= 15 },
            A(id: "whammy", emoji: "🎰", name: "Double Whammy", detail: "Have Frenzy and Overclock running at once", category: .secret, hidden: true) { $0.frenzy && $0.overclocked },
            A(id: "spill", emoji: "🌧️", name: "Should Have Built a Vault", detail: "Spill 100M tokens out of a full tank", category: .secret, hidden: true) {
                $0.s.lifetimeSpilled >= 1e8
            },
            A(id: "broke", emoji: "🫗", name: "Burn Rate", detail: "Spend down to under $1 with at least 50 things owned", category: .secret, hidden: true) { m in
                m.s.cash < 1 && m.s.owned.reduce(0, +) >= 50
            },
        ]
        return list
    }()

    static func byID(_ id: String) -> Achievement? { all.first { $0.id == id } }
}

extension GameModel {
    var achievementBonus: Double { 1 + Achievements.bonusEach * Double(s.achieved.count) }

    /// Unlock anything newly earned. Called about once a second and after actions.
    func checkAchievements() {
        s.bestIncome = max(s.bestIncome, income)
        var newly: [Achievement] = []
        for a in Achievements.all where s.achieved[a.id] == nil && a.check(self) {
            s.achieved[a.id] = Date()
            newly.append(a)
        }
        guard let first = newly.first else { return }
        play("Glass")
        if newly.count == 1 {
            say("\(first.emoji) Achievement unlocked: \(first.name)  ·  +1% value")
        } else {
            say("\(first.emoji) \(newly.count) achievements unlocked!  ·  +\(newly.count)% value")
        }
        lastUnlocked = first.id
    }
}
