import AppKit
import Combine
import Foundation
import SwiftUI

// MARK: - Content

struct BuildingDef {
    let emoji: String
    let name: String
    let flavor: String
    let baseCost: Double
    let baseRate: Double   // $ per second, each
}

enum GameContent {
    static let buildings: [BuildingDef] = [
        BuildingDef(emoji: "🐒", name: "Prompt Monkey", flavor: "Types 'make it better' on loop", baseCost: 15, baseRate: 0.1),
        BuildingDef(emoji: "🤖", name: "Junior Agent", flavor: "Ships code. Sometimes it compiles", baseCost: 180, baseRate: 1),
        BuildingDef(emoji: "🖥️", name: "GPU Rack", flavor: "Doubles as a space heater", baseCost: 2_500, baseRate: 8),
        BuildingDef(emoji: "🗄️", name: "Cache Vault", flavor: "Never read the same token twice", baseCost: 35_000, baseRate: 47),
        BuildingDef(emoji: "🏭", name: "Data Center", flavor: "Visible from low orbit", baseCost: 500_000, baseRate: 260),
        BuildingDef(emoji: "⚛️", name: "Fusion Plant", flavor: "Finally, enough power for one more prompt", baseCost: 7_500_000, baseRate: 1_400),
        BuildingDef(emoji: "🛰️", name: "Orbital Cluster", flavor: "Latency: astronomical. Vibes: immaculate", baseCost: 120_000_000, baseRate: 7_800),
        BuildingDef(emoji: "☀️", name: "Dyson Cloud", flavor: "Wraps a star. Runs autocomplete", baseCost: 2_000_000_000, baseRate: 44_000),
    ]
    static let costGrowth = 1.15

    /// Each building gets x2 upgrades when you own this many of it.
    static let tierThresholds = [10, 25, 50, 100, 150, 200]
    static let tierCostFactor: [Double] = [10, 50, 500, 5_000, 50_000, 500_000]
    static let tierNames = ["Fine-tuned", "Distilled", "Turbo", "Quantized", "Agentic", "Transcendent"]

    /// Clicking upgrades: x2 click value and +1% of income per click each.
    static let clickUpgrades: [(name: String, cost: Double, clicksNeeded: Int)] = [
        ("Better Prompts", 100, 25),
        ("Mechanical Keyboard", 1_000, 100),
        ("System Prompt Mastery", 25_000, 300),
        ("10x Engineer Energy", 500_000, 800),
        ("Ship on Fridays", 20_000_000, 2_000),
    ]

    /// Pacing (tools/balance_sim.py, greedy play, Hype x1.8): every building
    /// within ~10 active hours, first IPO after ~17h with perks, ~29h without.
    static let ipoThreshold = 1e11
    /// Shares are owed on *lifetime* earnings, by cube root: 10 shares at
    /// $100B, 20 at $800B, 100 at $100Qa. Shares boost income, income grows
    /// lifetime, and the cube root keeps that loop from running away: about
    /// 900 shares after a year of daily play (tools/balance_sim.py --long).
    static func sharesOwed(lifetime: Double) -> Int {
        guard lifetime.isFinite, lifetime > 0 else { return 0 }
        return Int(min(1e9, floor(10 * cbrt(lifetime / ipoThreshold))))
    }
    /// Lifetime earnings at which share number `n` is owed.
    static func lifetimeFor(shares n: Int) -> Double { ipoThreshold * pow(Double(n) / 10, 3) }
    /// Timed perks can be banked at most this far ahead, so a pile of Burn
    /// credits can't become a permanent multiplier.
    static let maxPerkBank: TimeInterval = 3600
}

struct UpgradeOffer: Identifiable {
    let id: String
    let emoji: String
    let name: String
    let detail: String
    let cost: Double
}

enum Perk: String, CaseIterable, Identifiable {
    case overclock, angel, ghostwriter, goldenCache
    var id: String { rawValue }
    var emoji: String {
        switch self {
        case .overclock: return "⚡"
        case .angel: return "😇"
        case .ghostwriter: return "👻"
        case .goldenCache: return "🏆"
        }
    }
    var name: String {
        switch self {
        case .overclock: return "Overclock"
        case .angel: return "Angel Investor"
        case .ghostwriter: return "Ghostwriter"
        case .goldenCache: return "Golden Cache"
        }
    }
    var detail: String {
        switch self {
        case .overclock: return "x2 income for 10 minutes"
        case .angel: return "Instantly earn 30 minutes of income (+30% cost each time)"
        case .ghostwriter: return "Auto-ships 10 features/sec for 5 minutes"
        case .goldenCache: return "+10% income forever (stacks)"
        }
    }
}

// MARK: - Saved state

struct GameState: Codable {
    var cash: Double = 0
    var runEarned: Double = 0          // since the last IPO
    var lifetimeEarned: Double = 0
    var owned: [Int] = Array(repeating: 0, count: GameContent.buildings.count)
    var upgrades: Set<String> = []
    var clicks: Int = 0
    var burnSpent: Double = 0
    var goldenCacheLevel: Int = 0
    var shares: Int = 0
    var ipos: Int = 0
    var overclockUntil: Date?
    var ghostUntil: Date?
    var frenzyUntil: Date?
    var lastSaved = Date()
    // Added with achievements
    var achieved: [String: Date] = [:]
    var goldenCaught = 0
    var perksUsed = 0
    var bestIncome = 0.0
    var angelUses = 0          // this run; each angel costs 30% more

    init() {}

    /// Every field is optional on disk, so saves from older versions keep loading.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GameState()
        cash = try c.decodeIfPresent(Double.self, forKey: .cash) ?? d.cash
        runEarned = try c.decodeIfPresent(Double.self, forKey: .runEarned) ?? d.runEarned
        lifetimeEarned = try c.decodeIfPresent(Double.self, forKey: .lifetimeEarned) ?? d.lifetimeEarned
        owned = try c.decodeIfPresent([Int].self, forKey: .owned) ?? d.owned
        upgrades = try c.decodeIfPresent(Set<String>.self, forKey: .upgrades) ?? d.upgrades
        clicks = try c.decodeIfPresent(Int.self, forKey: .clicks) ?? d.clicks
        burnSpent = try c.decodeIfPresent(Double.self, forKey: .burnSpent) ?? d.burnSpent
        goldenCacheLevel = try c.decodeIfPresent(Int.self, forKey: .goldenCacheLevel) ?? d.goldenCacheLevel
        shares = try c.decodeIfPresent(Int.self, forKey: .shares) ?? d.shares
        ipos = try c.decodeIfPresent(Int.self, forKey: .ipos) ?? d.ipos
        overclockUntil = try c.decodeIfPresent(Date.self, forKey: .overclockUntil)
        ghostUntil = try c.decodeIfPresent(Date.self, forKey: .ghostUntil)
        frenzyUntil = try c.decodeIfPresent(Date.self, forKey: .frenzyUntil)
        lastSaved = try c.decodeIfPresent(Date.self, forKey: .lastSaved) ?? d.lastSaved
        achieved = try c.decodeIfPresent([String: Date].self, forKey: .achieved) ?? d.achieved
        goldenCaught = try c.decodeIfPresent(Int.self, forKey: .goldenCaught) ?? d.goldenCaught
        perksUsed = try c.decodeIfPresent(Int.self, forKey: .perksUsed) ?? d.perksUsed
        bestIncome = try c.decodeIfPresent(Double.self, forKey: .bestIncome) ?? d.bestIncome
        angelUses = try c.decodeIfPresent(Int.self, forKey: .angelUses) ?? d.angelUses
    }
}

struct GoldenToken: Identifiable {
    let id = UUID()
    let x: Double   // 0...1 of the play area
    let y: Double
    let expires: Date
}

// MARK: - Model

@MainActor
final class GameModel: ObservableObject {
    @Published var s = GameState()
    @Published var toast: String?
    @Published var golden: GoldenToken?
    @Published var buyQty = 1          // 1, 10, or 0 for max

    /// Real Claude usage, fed from UsageStore.
    @Published var todayBurn = 0.0
    @Published var allTimeBurn = 0.0
    @Published var todayTokens = 0
    /// True while the game window is open. Closed, the game ticks once a
    /// second instead of five times, and nothing is drawn.
    @Published var isPlaying = false {
        didSet { if isPlaying != oldValue { startTimer() } }
    }
    @Published var lastUnlocked: String?
    private(set) var burstClicks = 0
    private var clickTimes: [Date] = []
    private var lastAchievementCheck = Date.distantPast

    private var timer: Timer?
    private var usageSub: AnyCancellable?

    /// Follow real Claude usage, also while the game window is closed.
    func bind(to store: UsageStore) {
        guard usageSub == nil else { return }
        usageSub = store.$snap.sink { [weak self] snap in
            self?.todayBurn = snap.todayCost
            self?.allTimeBurn = snap.allTime
            self?.todayTokens = snap.todayTokens
        }
    }
    private var lastTick = Date()
    private var nextGolden = Date().addingTimeInterval(45)
    private var lastSave = Date()
    private var toastClear: DispatchWorkItem?

    private static var saveURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TokenTreasury/game.json")
    }

    static let shared = GameModel()

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: isPlaying ? 0.2 : 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = isPlaying ? 0.03 : 0.5   // let macOS batch wakeups
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// `--demo`: a throwaway empire with one of everything, never saved (for checks).
    private let demo = CommandLine.arguments.contains("--demo")

    private init() {
        if demo {
            s.owned = [120, 60, 40, 20, 10, 5, 3, 1]
            s.cash = 5e9
        } else {
            load()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
        startTimer()
    }

    // MARK: Multipliers

    /// Today's real Claude spend hypes the company: +1% income per $1 burned today.
    var hype: Double { 1 + todayBurn / 100 }
    /// Burn credits: $1 of real API-equivalent usage, ever, = 1 credit.
    var burnAvailable: Double { max(0, allTimeBurn - s.burnSpent) }
    var overclocked: Bool { (s.overclockUntil ?? .distantPast) > Date() }
    var frenzy: Bool { (s.frenzyUntil ?? .distantPast) > Date() }
    var ghosting: Bool { (s.ghostUntil ?? .distantPast) > Date() }

    var permanentMultiplier: Double {
        (1 + 0.02 * Double(s.shares)) * (1 + 0.10 * Double(s.goldenCacheLevel)) * achievementBonus
    }
    var multiplier: Double {
        permanentMultiplier * hype * (overclocked ? 2 : 1) * (frenzy ? 7 : 1)
    }

    func tierCount(_ i: Int) -> Int {
        GameContent.tierThresholds.indices.filter { s.upgrades.contains("b\(i)-\($0)") }.count
    }
    func rate(of i: Int) -> Double {
        GameContent.buildings[i].baseRate * pow(2, Double(tierCount(i)))
    }
    var baseIncome: Double {
        GameContent.buildings.indices.reduce(0) { $0 + rate(of: $1) * Double(s.owned[$1]) }
    }
    var income: Double { baseIncome * multiplier }

    var clickUpgradeCount: Int {
        GameContent.clickUpgrades.indices.filter { s.upgrades.contains("c\($0)") }.count
    }
    var clickValue: Double {
        let n = Double(clickUpgradeCount)
        return pow(2, n) * permanentMultiplier * hype * (frenzy ? 7 : 1) + income * 0.01 * n
    }

    // MARK: Buying

    func cost(of i: Int, qty: Int) -> Double {
        let b = GameContent.buildings[i]
        let g = GameContent.costGrowth
        let start = b.baseCost * pow(g, Double(s.owned[i]))
        return start * (pow(g, Double(qty)) - 1) / (g - 1)
    }

    func maxAffordable(_ i: Int) -> Int {
        let b = GameContent.buildings[i]
        let g = GameContent.costGrowth
        let start = b.baseCost * pow(g, Double(s.owned[i]))
        let n = floor(log(s.cash * (g - 1) / start + 1) / log(g))
        guard n.isFinite else { return 0 }
        return Int(max(0, min(n, 10_000)))
    }

    func quantity(for i: Int) -> Int {
        buyQty == 0 ? max(1, maxAffordable(i)) : buyQty
    }

    func buy(_ i: Int) {
        let q = quantity(for: i)
        let c = cost(of: i, qty: q)
        guard s.cash >= c else { return }
        s.cash -= c
        s.owned[i] += q
        if s.owned[i] == q { say("\(GameContent.buildings[i].emoji) First \(GameContent.buildings[i].name) hired!") }
    }

    func isUnlocked(_ i: Int) -> Bool {
        i == 0 || s.owned[i - 1] > 0 || s.owned[i] > 0
    }

    var upgradeOffers: [UpgradeOffer] {
        var out: [UpgradeOffer] = []
        for (i, b) in GameContent.buildings.enumerated() {
            for (t, need) in GameContent.tierThresholds.enumerated()
            where s.owned[i] >= need && !s.upgrades.contains("b\(i)-\(t)") {
                out.append(UpgradeOffer(id: "b\(i)-\(t)", emoji: b.emoji,
                                        name: "\(GameContent.tierNames[t]) \(b.name)s",
                                        detail: "\(b.name) income x2",
                                        cost: b.baseCost * GameContent.tierCostFactor[t]))
                break   // one tier at a time per building
            }
        }
        for (c, u) in GameContent.clickUpgrades.enumerated()
        where s.clicks >= u.clicksNeeded && !s.upgrades.contains("c\(c)") {
            out.append(UpgradeOffer(id: "c\(c)", emoji: "👆", name: u.name,
                                    detail: "Shipping x2, +1% of income per ship", cost: u.cost))
            break
        }
        return out.sorted { $0.cost < $1.cost }
    }

    func buyUpgrade(_ u: UpgradeOffer) {
        guard s.cash >= u.cost, !s.upgrades.contains(u.id) else { return }
        s.cash -= u.cost
        s.upgrades.insert(u.id)
        say("\(u.emoji) \(u.name) unlocked")
    }

    // MARK: Clicking

    @discardableResult
    func ship() -> Double {
        let v = clickValue
        earn(v)
        s.clicks += 1
        let now = Date()
        clickTimes.append(now)
        clickTimes.removeAll { now.timeIntervalSince($0) > 2 }
        burstClicks = clickTimes.count
        if s.clicks == 1 || burstClicks >= 15 { checkAchievements() }
        return v
    }

    // MARK: Perks (paid with real-usage Burn credits)

    func perkCost(_ p: Perk) -> Double {
        switch p {
        case .overclock: return 10
        case .angel: return 15 * pow(1.3, Double(s.angelUses))
        case .ghostwriter: return 8
        case .goldenCache: return 25 * pow(1.6, Double(s.goldenCacheLevel))
        }
    }

    /// Timed perks are full once an hour is banked.
    func perkFull(_ p: Perk) -> Bool {
        let until: Date?
        switch p {
        case .overclock: until = s.overclockUntil
        case .ghostwriter: until = s.ghostUntil
        default: return false
        }
        return (until ?? .distantPast).timeIntervalSinceNow > GameContent.maxPerkBank - 60
    }

    func usePerk(_ p: Perk) {
        let c = perkCost(p)
        guard burnAvailable >= c, !perkFull(p) else { return }
        s.burnSpent += c
        s.perksUsed += 1
        let now = Date()
        switch p {
        case .overclock:
            s.overclockUntil = min(max(s.overclockUntil ?? now, now).addingTimeInterval(600),
                                   now.addingTimeInterval(GameContent.maxPerkBank))
            say("⚡ Overclocked! x2 income for 10 minutes")
        case .angel:
            let gift = max(income * 1800, 100)
            s.angelUses += 1
            earn(gift)
            say("😇 An angel invested \(Fmt.big(gift))")
        case .ghostwriter:
            s.ghostUntil = min(max(s.ghostUntil ?? now, now).addingTimeInterval(300),
                               now.addingTimeInterval(GameContent.maxPerkBank))
            say("👻 Ghostwriter on duty for 5 minutes")
        case .goldenCache:
            s.goldenCacheLevel += 1
            say("🏆 Golden Cache level \(s.goldenCacheLevel): +\(s.goldenCacheLevel * 10)% income forever")
        }
    }

    // MARK: IPO (prestige)

    /// New shares an IPO would pay out now.
    var ipoShares: Int { max(0, GameContent.sharesOwed(lifetime: s.lifetimeEarned) - s.shares) }
    var canIPO: Bool { s.runEarned >= GameContent.ipoThreshold && ipoShares > 0 }
    /// Lifetime earnings at which the next share is owed.
    var nextShareAt: Double { GameContent.lifetimeFor(shares: s.shares + ipoShares + 1) }

    func ipo() {
        guard canIPO else { return }
        let gained = ipoShares
        let keep = s
        s = GameState()
        s.shares = keep.shares + gained
        s.ipos = keep.ipos + 1
        s.lifetimeEarned = keep.lifetimeEarned
        s.burnSpent = keep.burnSpent
        s.goldenCacheLevel = keep.goldenCacheLevel
        s.clicks = keep.clicks
        s.achieved = keep.achieved
        s.goldenCaught = keep.goldenCaught
        s.perksUsed = keep.perksUsed
        s.bestIncome = keep.bestIncome
        say("🔔 IPO #\(s.ipos)! +\(gained) shares (+\(gained * 2)% income forever)")
        save()
    }

    // MARK: Golden token

    func catchGolden() {
        guard golden != nil else { return }
        golden = nil
        s.goldenCaught += 1
        if Bool.random() {
            s.frenzyUntil = Date().addingTimeInterval(30)
            say("🪙 Golden token! FRENZY: x7 everything for 30s")
        } else {
            // 15% of the bank, but never more than 15 minutes of income:
            // uncapped, repeated catches would compound the bank forever.
            let gift = max(min(s.cash * 0.15, income * 900), income * 90, 50)
            earn(gift)
            say("🪙 Golden token! +\(Fmt.big(gift))")
        }
    }

    // MARK: Loop

    private func earn(_ v: Double) {
        guard v.isFinite, v > 0 else { return }
        s.cash += v
        s.runEarned += v
        s.lifetimeEarned += v
    }

    private func tick() {
        let now = Date()
        let dt = min(5, now.timeIntervalSince(lastTick))   // the closed-window tick can run late
        lastTick = now
        earn(income * dt)
        if ghosting { earn(clickValue * 10 * dt) }

        if let g = golden, g.expires < now { golden = nil }
        if !isPlaying {
            golden = nil
        } else if golden == nil && now >= nextGolden {
            golden = GoldenToken(x: .random(in: 0.1...0.9), y: .random(in: 0.15...0.85),
                                 expires: now.addingTimeInterval(12))
            nextGolden = now.addingTimeInterval(.random(in: 60...180))
        }
        if now.timeIntervalSince(lastAchievementCheck) >= 1 {
            lastAchievementCheck = now
            checkAchievements()
        }
        if now.timeIntervalSince(lastSave) > 10 { save() }
    }

    func say(_ text: String) {
        toast = text
        toastClear?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastClear = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }

    // MARK: Save / load

    func save() {
        if demo { return }
        s.lastSaved = Date()
        lastSave = Date()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let url = Self.saveURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(s).write(to: url, options: .atomic)
    }

    private func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: Self.saveURL),
              var st = try? dec.decode(GameState.self, from: data) else { return }
        if st.owned.count < GameContent.buildings.count {
            st.owned += Array(repeating: 0, count: GameContent.buildings.count - st.owned.count)
        }
        s = st
        // Offline earnings: half speed, up to 12 hours, permanent bonuses only.
        let away = min(12 * 3600, Date().timeIntervalSince(st.lastSaved))
        let offline = baseIncome * permanentMultiplier * away * 0.5
        if away > 60 && offline > 0 {
            earn(offline)
            say("💤 While you were away: +\(Fmt.big(offline))")
        }
    }

    func resetEverything() {
        // Burn credits come from real usage: what was spent stays spent,
        // otherwise a reset would hand every credit back.
        let spent = s.burnSpent
        s = GameState()
        s.burnSpent = spent
        save()
        say("Fresh start. The tokens remember nothing.")
    }
}

extension Fmt {
    /// $1.23M style for idle-game sized numbers.
    static func big(_ v: Double, dollar: Bool = true) -> String {
        if !v.isFinite { return dollar ? "$∞" : "∞" }
        if abs(v) >= 1e36 { return (dollar ? "$" : "") + String(format: "%.2e", v) }
        let units: [(Double, String)] = [(1e33, "Dc"), (1e30, "No"), (1e27, "Oc"), (1e24, "Sp"), (1e21, "Sx"),
                                         (1e18, "Qi"), (1e15, "Qa"), (1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K")]
        let p = dollar ? "$" : ""
        for (n, u) in units where abs(v) >= n {
            return p + String(format: "%.2f", v / n) + u
        }
        return p + (v < 100 ? String(format: "%.1f", v) : String(format: "%.0f", v))
    }
}
