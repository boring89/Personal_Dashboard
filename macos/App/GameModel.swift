import AppKit
import Combine
import Foundation
import SwiftUI

// MARK: - Saved state

/// Tokens waiting in one lane of the tank, and what they sell for before
/// refining and multipliers (in-game dollars).
struct LaneStock: Codable {
    var tokens = 0.0
    var value = 0.0
}

struct GameState: Codable {
    var version = 2
    var cash = 0.0
    var runEarned = 0.0              // since the last IPO
    var lifetimeEarned = 0.0
    var owned = Array(repeating: 0, count: GameContent.buildings.count)
    var upgrades: Set<String> = []
    var refine = [0, 0, 0]
    var clicks = 0
    var burnSpent = 0.0
    var bonusCredits = 0.0           // Burn credits won from contracts
    var reserve = 0.5                // Share of the tank the valve holds back
    var shares = 0
    var ipos = 0
    var overclockUntil: Date?
    var ghostUntil: Date?
    var frenzyUntil: Date?
    var lastSaved = Date()
    var achieved: [String: Date] = [:]
    var goldenCaught = 0
    var perksUsed = 0
    var bestIncome = 0.0
    var angelUses = 0                // this run; each angel costs 30% more
    // The reservoir
    var tank = [LaneStock(), LaneStock(), LaneStock()]
    var watermark: Date?             // newest real request already poured in
    var recentKeys: [String: Date] = [:]
    var research: [String: Int] = [:]
    var contracts: ContractDay?
    var contractsDone = 0
    var stats: [String: DayStat] = [:]
    var lifetimeProcessed = 0.0
    var lifetimeSpilled = 0.0
    var lifetimeIngested = 0.0       // real $
    var rushSeconds = 0.0
    var eventsSeen = 0
    var families: Set<String> = []
    var effects: [TimedEffect] = []

    init() {}

    /// Every field is optional on disk, so saves from later versions of
    /// this format keep loading.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GameState()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? def
        }
        version = v(.version, 1)
        cash = v(.cash, d.cash)
        runEarned = v(.runEarned, d.runEarned)
        lifetimeEarned = v(.lifetimeEarned, d.lifetimeEarned)
        owned = v(.owned, d.owned)
        upgrades = v(.upgrades, d.upgrades)
        refine = v(.refine, d.refine)
        clicks = v(.clicks, d.clicks)
        burnSpent = v(.burnSpent, d.burnSpent)
        bonusCredits = v(.bonusCredits, d.bonusCredits)
        reserve = min(0.9, max(0, v(.reserve, d.reserve)))
        shares = v(.shares, d.shares)
        ipos = v(.ipos, d.ipos)
        overclockUntil = v(.overclockUntil, nil as Date?)
        ghostUntil = v(.ghostUntil, nil as Date?)
        frenzyUntil = v(.frenzyUntil, nil as Date?)
        lastSaved = v(.lastSaved, d.lastSaved)
        achieved = v(.achieved, d.achieved)
        goldenCaught = v(.goldenCaught, d.goldenCaught)
        perksUsed = v(.perksUsed, d.perksUsed)
        bestIncome = v(.bestIncome, d.bestIncome)
        angelUses = v(.angelUses, d.angelUses)
        tank = v(.tank, d.tank)
        watermark = v(.watermark, nil as Date?)
        recentKeys = v(.recentKeys, d.recentKeys)
        research = v(.research, d.research)
        contracts = v(.contracts, nil as ContractDay?)
        contractsDone = v(.contractsDone, d.contractsDone)
        stats = v(.stats, d.stats)
        lifetimeProcessed = v(.lifetimeProcessed, d.lifetimeProcessed)
        lifetimeSpilled = v(.lifetimeSpilled, d.lifetimeSpilled)
        lifetimeIngested = v(.lifetimeIngested, d.lifetimeIngested)
        rushSeconds = v(.rushSeconds, d.rushSeconds)
        eventsSeen = v(.eventsSeen, d.eventsSeen)
        families = v(.families, d.families)
        effects = v(.effects, d.effects)
        // Repair shapes from older or hand-edited saves.
        if owned.count < GameContent.buildings.count {
            owned += Array(repeating: 0, count: GameContent.buildings.count - owned.count)
        }
        if refine.count < 3 { refine += Array(repeating: 0, count: 3 - refine.count) }
        if tank.count < 3 { tank += Array(repeating: LaneStock(), count: 3 - tank.count) }
    }
}

struct GoldenToken: Identifiable {
    let id = UUID()
    let x: Double   // 0...1 of the play area
    let y: Double
    let expires: Date
}

/// A real request as it showed up in the tank, for the intake ticker.
struct IntakeItem: Identifiable {
    let id: String
    let date: Date
    let family: String
    let tokens: Int
    let value: Double            // in-game dollars, before refining
}

// MARK: - Model

@MainActor
final class GameModel: ObservableObject {
    @Published var s = GameState()
    @Published var toast: String?
    @Published var golden: GoldenToken?
    @Published var event: GameEvent?
    @Published var buyQty = 1          // 1, 10, or 0 for max
    @Published private(set) var snap = Snapshot()
    @Published private(set) var intake: [IntakeItem] = []
    /// True while the game window is open. Closed, the game ticks once a
    /// second instead of five times, and nothing is drawn.
    @Published var isPlaying = false {
        didSet {
            if isPlaying != oldValue { startTimer() }
            if isPlaying && !oldValue { nextEvent = Date().addingTimeInterval(.random(in: 150...300)) }
        }
    }
    @Published var lastUnlocked: String?

    /// Dollars earned per second, smoothed over ~20 seconds (display) and ~1 hour (rewards).
    private(set) var income = 0.0
    private(set) var incomeLong = 0.0
    private(set) var burstClicks = 0
    private(set) var hasUsage = false
    private var clickTimes: [Date] = []
    private var lastAchievementCheck = Date.distantPast
    private var timer: Timer?
    private var usageSub: AnyCancellable?
    private var lastTick = Date()
    private var nextGolden = Date().addingTimeInterval(45)
    private var nextEvent = Date().addingTimeInterval(240)
    private var lastSave = Date()
    private var toastClear: DispatchWorkItem?
    var soundOn: Bool { UserDefaults.standard.object(forKey: "sound") as? Bool ?? true }

    private static var saveURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TokenTreasury/game.json")
    }

    static let shared = GameModel()

    /// `--demo`: a throwaway empire with one of everything, never saved (for checks).
    private let demo = CommandLine.arguments.contains("--demo")

    private init() {
        if demo {
            s.owned = [60, 40, 20, 12, 8, 3, 2, 1]
            s.cash = 5e9
            s.refine = [3, 2, 1]
            s.research = ["tanks": 2, "cache": 2, "craft": 1]
            s.upgrades = ["b0-0", "b0-1", "b1-0", "b2-0", "b3-0", "c0"]
            s.clicks = 150
        } else {
            load()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
        startTimer()
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: isPlaying ? 0.3 : 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = isPlaying ? 0.05 : 0.5   // let macOS batch wakeups
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Follow real Claude usage, also while the game window is closed.
    func bind(to store: UsageStore) {
        guard usageSub == nil else { return }
        usageSub = store.$snap.sink { [weak self] snap in
            guard let self, !snap.recent.isEmpty else { return }
            self.snap = snap
            self.hasUsage = true
            self.ingest(snap.feed)
            self.ensureContracts()
        }
    }

    // MARK: Real usage

    var todayBurn: Double { snap.todayCost }
    var allTimeBurn: Double { snap.allTime }
    var todayTokens: Int { snap.todayTokens }

    static func family(of model: String) -> String {
        for f in ["opus", "sonnet", "haiku", "fable", "mythos"] where model.contains(f) { return f.capitalized }
        return "Claude"
    }

    /// Pour new real requests into the tank. A request counts once: by the
    /// newest one already taken (with 15 minutes of slack for late log
    /// lines) and the ids taken within that slack.
    private func ingest(_ feed: [FeedItem]) {
        let now = Date()
        var welcome = false
        if s.watermark == nil {
            s.watermark = now.addingTimeInterval(-24 * 3600)
            welcome = true
        }
        let slack: TimeInterval = 900
        let floor = s.watermark!.addingTimeInterval(-slack)
        var poured = 0.0
        var newest = s.watermark!
        for f in feed where f.date > floor && s.recentKeys[f.id] == nil {
            s.recentKeys[f.id] = f.date
            newest = max(newest, f.date)
            let k = GameContent.valueScale
            add(.output, tokens: Double(f.output), value: f.costOutput * k)
            add(.context, tokens: Double(f.context), value: f.costContext * k)
            add(.cached, tokens: Double(f.cached), value: f.costCached * k)
            let fam = Self.family(of: f.model)
            s.families.insert(fam)
            s.lifetimeIngested += f.cost
            today { $0.realIngested += f.cost; $0.tokensIn += Double(f.tokens) }
            poured += f.cost
            if !welcome {
                intake.insert(IntakeItem(id: f.id, date: f.date, family: fam, tokens: f.tokens,
                                         value: f.cost * k), at: 0)
            }
        }
        s.watermark = newest
        s.recentKeys = s.recentKeys.filter { $0.value > newest.addingTimeInterval(-slack) }
        if intake.count > 8 { intake.removeLast(intake.count - 8) }
        if welcome {
            // Show the newest few in the ticker.
            intake = feed.suffix(6).reversed().map {
                IntakeItem(id: $0.id, date: $0.date, family: Self.family(of: $0.model), tokens: $0.tokens,
                           value: $0.cost * GameContent.valueScale)
            }
        }
        spill()
        if welcome && poured > 0 {
            say("🎁 Your last 24h of Claude usage just poured into the tank: \(Fmt.big(poured * GameContent.valueScale))")
        }
    }

    private func add(_ lane: Lane, tokens: Double, value: Double) {
        guard tokens > 0, tokens.isFinite, value.isFinite else { return }
        s.tank[lane.rawValue].tokens += tokens
        s.tank[lane.rawValue].value += max(0, value)
        inflow += tokens
    }
    /// Tokens that arrived since the last tick.
    private var inflow = 0.0
    /// While the tank is below its reserve, half of what arrives may still be sold.
    private var bypass = 0.0

    // MARK: Tank

    var tankTokens: Double { s.tank.reduce(0) { $0 + $1.tokens } }
    var tankFill: Double { min(1, tankTokens / max(1, capacity)) }

    /// Tokens the valve holds back: buildings only sell what sits above this.
    var reserveTokens: Double { s.reserve * capacity }
    func setReserve(_ r: Double) {
        s.reserve = min(0.9, max(0, r))
        bypass = 0
    }
    /// Bonus at a full tank. Bigger tanks build more pressure.
    var pressureRating: Double {
        0.5 + 0.15 * log2(max(1, capacity / GameContent.baseCapacity))
    }
    /// Stored tokens press on the outlet: the fuller the tank, the more every token sells for.
    var pressure: Double { 1 + tankFill * pressureRating }
    /// How many tokens buildings may sell this tick.
    private func valveBudget(_ want: Double) -> Double {
        let above = tankTokens - reserveTokens
        if above > 0 {
            bypass = 0
            return min(want, above)
        }
        let b = min(want, bypass)
        bypass -= b
        return b
    }

    /// Unrefined price of one token in a lane: what's in the tank, else the
    /// 7-day average, else Opus list prices.
    func basePrice(_ l: Lane) -> Double {
        let st = s.tank[l.rawValue]
        if st.tokens > 1 { return st.value / st.tokens }
        let t = snap.avgLaneTokens[l.rawValue], c = snap.avgLaneCost[l.rawValue]
        if t > 0 { return c / t * GameContent.valueScale }
        return [20, 6.9, 0.23][l.rawValue]
    }
    func refineMult(_ l: Lane) -> Double { pow(GameContent.refineStep, Double(s.refine[l.rawValue])) }
    func price(_ l: Lane) -> Double { basePrice(l) * refineMult(l) }
    /// Lanes in the order they get processed: most valuable first.
    var lanesByPrice: [Lane] { Lane.allCases.sorted { price($0) > price($1) } }

    var capacity: Double {
        let vaults = GameContent.buildings.indices
            .filter { GameContent.buildings[$0].kind == .capacity }
            .reduce(0.0) { $0 + effect(of: $1) * Double(s.owned[$1]) }
        return (GameContent.baseCapacity + vaults) * pow(1.5, Double(level("tanks")))
    }

    var syntheticFraction: Double {
        let orbit = GameContent.buildings.indices
            .filter { GameContent.buildings[$0].kind == .synthetic }
            .reduce(0.0) { $0 + effect(of: $1) * Double(s.owned[$1]) }
        return min(GameContent.maxSynthetic, GameContent.baseSynthetic + 0.05 * Double(level("synth")) + orbit)
    }

    /// Over capacity, the cheapest tokens spill first. Recycling research
    /// still sells a share of them.
    func spill() {
        var over = tankTokens - capacity
        guard over > 0 else { return }
        var recycled = 0.0
        for l in lanesByPrice.reversed() where over > 0 {
            let st = s.tank[l.rawValue]
            guard st.tokens > 0 else { continue }
            let drop = min(st.tokens, over)
            let dropValue = st.value * drop / st.tokens
            s.tank[l.rawValue].tokens -= drop
            s.tank[l.rawValue].value -= dropValue
            recycled += dropValue * refineMult(l)
            over -= drop
            s.lifetimeSpilled += drop
            today { $0.spilled += drop }
        }
        let r = 0.10 * Double(level("recycle"))
        if r > 0 { earn(recycled * r * multiplier) }
    }

    /// Sell up to `budget` tokens, most valuable lane first. Returns dollars earned.
    @discardableResult
    private func process(_ budget: Double, mult: Double) -> Double {
        guard budget > 0, budget.isFinite else { return 0 }
        var left = budget
        var earned = 0.0
        var used = 0.0
        for l in lanesByPrice where left > 0 {
            let st = s.tank[l.rawValue]
            guard st.tokens > 0 else { continue }
            let take = min(left, st.tokens)
            let v = st.value * take / st.tokens
            earned += v * refineMult(l) * mult
            s.tank[l.rawValue].tokens -= take
            s.tank[l.rawValue].value -= v
            if s.tank[l.rawValue].tokens < 0.5 { s.tank[l.rawValue] = LaneStock() }
            left -= take
            used += take
        }
        if used > 0 {
            s.lifetimeProcessed += used
            today { $0.processed += used }
        }
        earn(earned)
        return earned
    }

    // MARK: Multipliers

    var burnAvailable: Double { max(0, allTimeBurn + s.bonusCredits - s.burnSpent) }
    var overclocked: Bool { (s.overclockUntil ?? .distantPast) > Date() }
    var frenzy: Bool { (s.frenzyUntil ?? .distantPast) > Date() }
    var ghosting: Bool { (s.ghostUntil ?? .distantPast) > Date() }
    var activeEffects: [TimedEffect] { s.effects.filter { $0.until > Date() } }

    var rushThreshold: Double { GameContent.rushThreshold * pow(0.5, Double(level("rush"))) }
    /// Rush Hour: real Claude spend in the last 10 minutes is over the bar.
    var rushActive: Bool { snap.last10MinCost >= rushThreshold && Date().timeIntervalSince(snap.updated) < 180 }
    var rushMult: Double { 2 + 0.5 * Double(level("rush")) }

    /// Days in a row (ending today or yesterday) with at least $1 of real usage.
    var streak: Int {
        var n = 0, misses = 0
        let allowance = level("streak")
        for (i, d) in snap.recent.reversed().enumerated() {
            if d.cost >= 1 { n += 1 }
            else if i == 0 { continue }            // today isn't over yet
            else if misses < allowance { misses += 1 }
            else { break }
        }
        return n
    }
    var streakMult: Double { 1 + GameContent.streakBonus * Double(min(10, streak)) }

    var valueBonus: Double {
        GameContent.buildings.indices
            .filter { GameContent.buildings[$0].kind == .value }
            .reduce(0.0) { $0 + effect(of: $1) * Double(s.owned[$1]) }
    }
    var permanentMultiplier: Double {
        (1 + valueBonus) * (1 + GameContent.shareBonus * Double(s.shares))
            * (1 + 0.10 * Double(level("cache"))) * achievementBonus * streakMult * pressure
    }
    var multiplier: Double {
        var m = permanentMultiplier * (rushActive ? rushMult : 1) * (overclocked ? 2 : 1) * (frenzy ? 7 : 1)
        for e in activeEffects { m *= e.valueMult }
        return m
    }

    func tierCount(_ i: Int) -> Int {
        GameContent.tierThresholds.indices.filter { s.upgrades.contains("b\(i)-\($0)") }.count
    }
    /// What one building does: tokens/sec, tank space, synthetic share or value bonus.
    func effect(of i: Int) -> Double {
        var e = GameContent.buildings[i].effect * pow(2, Double(tierCount(i)))
        if i == 0 { for x in activeEffects { e *= x.monkeyMult } }
        return e
    }
    var throughput: Double {
        var t = GameContent.buildings.indices
            .filter { GameContent.buildings[$0].kind == .throughput }
            .reduce(0.0) { $0 + effect(of: $1) * Double(s.owned[$1]) }
        for e in activeEffects { t *= e.throughputMult }
        return t
    }

    var clickUpgradeCount: Int {
        GameContent.clickUpgrades.indices.filter { s.upgrades.contains("c\($0)") }.count
    }
    var clickTokens: Double {
        let n = Double(clickUpgradeCount)
        return (pow(2, n) + throughput * 0.01 * n) * pow(3, Double(level("craft")))
    }
    /// What the next ship would sell for, without selling it.
    var clickValue: Double {
        var left = clickTokens, v = 0.0
        for l in lanesByPrice where left > 0 {
            let take = min(left, s.tank[l.rawValue].tokens)
            v += take * price(l)
            left -= take
        }
        return v * multiplier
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

    func quantity(for i: Int) -> Int { buyQty == 0 ? max(1, maxAffordable(i)) : buyQty }

    func buy(_ i: Int) {
        let q = quantity(for: i)
        let c = cost(of: i, qty: q)
        guard s.cash >= c else { return }
        s.cash -= c
        s.owned[i] += q
        today { $0.built += q }
        if s.owned[i] == q { say("\(GameContent.buildings[i].emoji) First \(GameContent.buildings[i].name) hired!") }
    }

    func isUnlocked(_ i: Int) -> Bool { i == 0 || s.owned[i - 1] > 0 || s.owned[i] > 0 }

    var upgradeOffers: [UpgradeOffer] {
        var out: [UpgradeOffer] = []
        for (i, b) in GameContent.buildings.enumerated() {
            for (t, need) in GameContent.tierThresholds.enumerated()
            where s.owned[i] >= need && !s.upgrades.contains("b\(i)-\(t)") {
                let what: String
                switch b.kind {
                case .throughput: what = "throughput"
                case .capacity: what = "tank space"
                case .synthetic: what = "synthetic data"
                case .value: what = "value bonus"
                }
                out.append(UpgradeOffer(id: "b\(i)-\(t)", emoji: b.emoji,
                                        name: "\(GameContent.tierNames[t]) \(b.name)s",
                                        detail: "\(b.name) \(what) x2",
                                        cost: b.baseCost * GameContent.tierCostFactor[t]))
                break   // one tier at a time per building
            }
        }
        for (c, u) in GameContent.clickUpgrades.enumerated()
        where s.clicks >= u.clicksNeeded && !s.upgrades.contains("c\(c)") {
            out.append(UpgradeOffer(id: "c\(c)", emoji: "👆", name: u.name,
                                    detail: "Ships x2, +1% of throughput per ship", cost: u.cost))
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

    func refineCost(_ l: Lane) -> Double {
        GameContent.refineBase[l.rawValue] * pow(GameContent.refineGrowth, Double(s.refine[l.rawValue]))
    }

    func refineLane(_ l: Lane) {
        let c = refineCost(l)
        guard s.cash >= c else { return }
        s.cash -= c
        s.refine[l.rawValue] += 1
        today { $0.refines += 1 }
        say("\(l.emoji) \(l.name) refined to level \(s.refine[l.rawValue]): x\(String(format: "%.1f", refineMult(l))) value")
    }

    // MARK: Clicking

    /// Hand-process a scoop of tokens. Returns dollars earned (0: tank empty).
    @discardableResult
    func ship() -> Double {
        let v = process(clickTokens, mult: multiplier)
        s.clicks += 1
        today { $0.ships += 1 }
        let now = Date()
        clickTimes.append(now)
        clickTimes.removeAll { now.timeIntervalSince($0) > 2 }
        burstClicks = clickTimes.count
        if s.clicks == 1 || burstClicks >= 15 { checkAchievements() }
        return v
    }

    // MARK: Perks

    func perkCost(_ p: Perk) -> Double {
        switch p {
        case .overclock: return 10
        case .angel: return 15 * pow(1.3, Double(s.angelUses))
        case .ghostwriter: return 8
        }
    }

    func perkFull(_ p: Perk) -> Bool {
        let until: Date?
        switch p {
        case .overclock: until = s.overclockUntil
        case .ghostwriter: until = s.ghostUntil
        case .angel: return false
        }
        return (until ?? .distantPast).timeIntervalSinceNow > GameContent.maxPerkBank - 60
    }

    func usePerk(_ p: Perk) {
        let c = perkCost(p)
        guard burnAvailable >= c, !perkFull(p) else { return }
        s.burnSpent += c
        s.perksUsed += 1
        let now = Date()
        let cap = now.addingTimeInterval(GameContent.maxPerkBank)
        switch p {
        case .overclock:
            s.overclockUntil = min(max(s.overclockUntil ?? now, now).addingTimeInterval(600), cap)
            say("⚡ Overclocked! x2 token value for 10 minutes")
        case .angel:
            let gift = max(incomeLong * 1800, 5_000)
            s.angelUses += 1
            earn(gift)
            say("😇 An angel invested \(Fmt.big(gift))")
        case .ghostwriter:
            s.ghostUntil = min(max(s.ghostUntil ?? now, now).addingTimeInterval(300), cap)
            say("👻 Ghostwriter on duty for 5 minutes")
        }
    }

    // MARK: Research

    func level(_ id: String) -> Int { s.research[id] ?? 0 }

    func researchCost(_ r: ResearchDef) -> Double { r.cost(level: level(r.id)) }
    func researchMaxed(_ r: ResearchDef) -> Bool { r.maxLevel.map { level(r.id) >= $0 } ?? false }
    func researchUnlocked(_ r: ResearchDef) -> Bool {
        guard let req = r.requires else { return true }
        return level(req.0) >= req.1
    }
    func canResearch(_ r: ResearchDef) -> Bool {
        researchUnlocked(r) && !researchMaxed(r) && burnAvailable >= researchCost(r)
    }

    func doResearch(_ r: ResearchDef) {
        guard canResearch(r) else { return }
        s.burnSpent += researchCost(r)
        s.research[r.id, default: 0] += 1
        say("\(r.emoji) \(r.name) level \(level(r.id))")
        play("Purr")
        spill()
        checkAchievements()
    }

    // MARK: IPO (prestige)

    var ipoShares: Int { max(0, GameContent.sharesOwed(lifetime: s.lifetimeEarned) - s.shares) }
    var canIPO: Bool { s.runEarned >= GameContent.ipoThreshold && ipoShares > 0 }
    var nextShareAt: Double { GameContent.lifetimeFor(shares: s.shares + ipoShares + 1) }

    /// New run: the empire resets; the tank (real tokens), research,
    /// achievements and stats stay. Shares pay a small starter kit.
    func ipo() {
        guard canIPO else { return }
        let gained = ipoShares
        var n = s
        n.shares += gained
        n.ipos += 1
        n.cash = 1_000 * Double(n.shares)
        n.runEarned = 0
        n.owned = Array(repeating: 0, count: GameContent.buildings.count)
        n.upgrades = []
        n.refine = [0, 0, 0]
        n.angelUses = 0
        n.effects = []
        n.overclockUntil = nil
        n.ghostUntil = nil
        n.frenzyUntil = nil
        s = n
        say("🔔 IPO #\(s.ipos)! +\(gained) shares (+\(gained * 3)% value forever)")
        save()
    }

    // MARK: Golden token

    func catchGolden() {
        guard golden != nil else { return }
        golden = nil
        s.goldenCaught += 1
        today { $0.golden += 1 }
        if Bool.random() {
            s.frenzyUntil = Date().addingTimeInterval(30)
            say("🪙 Golden token! FRENZY: x7 token value for 30s")
        } else {
            // 15% of the bank, never more than 15 minutes of income.
            let gift = max(min(s.cash * 0.15, incomeLong * 900), incomeLong * 90, 500)
            earn(gift)
            say("🪙 Golden token! +\(Fmt.big(gift))")
        }
    }

    // MARK: Loop

    func earn(_ v: Double) {
        guard v.isFinite, v > 0 else { return }
        s.cash += v
        s.runEarned += v
        s.lifetimeEarned += v
        today { $0.earned += v }
    }

    private func tick() {
        let now = Date()
        let dt = min(5, now.timeIntervalSince(lastTick))   // the closed-window tick can run late
        lastTick = now
        if s.effects.contains(where: { $0.until <= now }) { s.effects.removeAll { $0.until <= now } }

        // Synthetic data, distilled from the 7-day average of real usage.
        let f = syntheticFraction
        for l in Lane.allCases {
            add(l, tokens: snap.avgLaneTokens[l.rawValue] * f * dt,
                value: snap.avgLaneCost[l.rawValue] * GameContent.valueScale * f * dt)
        }
        bypass = min(bypass + inflow * 0.5, capacity)
        inflow = 0
        spill()
        let mult = multiplier
        var earned = process(valveBudget(throughput * dt), mult: mult)
        if ghosting { earned += process(clickTokens * 10 * dt, mult: mult) }
        if dt > 0 {
            income += (earned / dt - income) * min(1, dt / 20)
            incomeLong += (earned / dt - incomeLong) * min(1, dt / 3600)
        }
        if rushActive {
            s.rushSeconds += dt
            today { $0.rushSeconds += dt }
        }

        if let g = golden, g.expires < now { golden = nil }
        if let e = event, e.expires < now { event = nil }
        if !isPlaying {
            golden = nil
        } else {
            if golden == nil && now >= nextGolden {
                golden = GoldenToken(x: .random(in: 0.1...0.9), y: .random(in: 0.15...0.85),
                                     expires: now.addingTimeInterval(12))
                let speed = 1 + 0.25 * Double(level("lucky"))
                nextGolden = now.addingTimeInterval(.random(in: 60...180) / speed)
            }
            if event == nil && now >= nextEvent {
                event = makeEvent()
                s.eventsSeen += 1
                play("Blow")
                nextEvent = now.addingTimeInterval(.random(in: 360...720))
            }
        }
        if now.timeIntervalSince(lastAchievementCheck) >= 1 {
            lastAchievementCheck = now
            ensureContracts()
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

    func play(_ sound: String) {
        if soundOn { NSSound(named: sound)?.play() }
    }

    // MARK: Day stats

    static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    var todayKey: String { Self.dayFormat.string(from: Date()) }
    var todayStat: DayStat { s.stats[todayKey] ?? DayStat() }

    func today(_ change: (inout DayStat) -> Void) {
        let k = todayKey
        var d = s.stats[k] ?? DayStat()
        change(&d)
        s.stats[k] = d
        if s.stats.count > 40 {
            let keep = Set(s.stats.keys.sorted().suffix(30))
            s.stats = s.stats.filter { keep.contains($0.key) }
        }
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
              let st = try? dec.decode(GameState.self, from: data) else { return }
        // Saves from before the token tank (version 1) start over.
        guard st.version >= 2 else { return }
        s = st
        // While the app was quit: buildings keep draining the tank at half speed, up to 12 hours.
        let away = min(12 * 3600, Date().timeIntervalSince(st.lastSaved))
        if away > 60 {
            let got = process(min(throughput * away * 0.5, max(0, tankTokens - reserveTokens)), mult: permanentMultiplier)
            if got > 0 { say("💤 While you were away: +\(Fmt.big(got))") }
        }
    }

    /// Start over. Burn credits already spent stay spent, otherwise a reset
    /// would hand every credit back.
    func resetEverything() {
        let spent = s.burnSpent
        s = GameState()
        s.burnSpent = spent
        intake = []
        event = nil
        if hasUsage { ingest(snap.feed); ensureContracts() }
        save()
        say("Fresh start. The tokens remember nothing.")
    }
}

struct UpgradeOffer: Identifiable {
    let id: String
    let emoji: String
    let name: String
    let detail: String
    let cost: Double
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

    /// 1.2M tokens style.
    static func tokens(_ v: Double) -> String {
        if v > 0 && v < 10 && v != v.rounded() {
            return String(format: "%.2f", v).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
        }
        let s = big(v, dollar: false)
        return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
    }
}
