import Foundation

// MARK: - Daily contracts

/// A contract kind: what to do, measured on real usage or in-game activity.
struct ContractTemplate {
    let id: String
    let emoji: String
    let real: Bool
    let title: @MainActor (Double) -> String
    let progress: @MainActor (GameModel) -> Double
    let makeTarget: @MainActor (GameModel) -> Double
    var format: (Double) -> String = { Fmt.tokens($0) }
}

enum Contracts {
    private static func round(_ v: Double, to step: Double) -> Double { max(step, (v / step).rounded() * step) }

    static let templates: [ContractTemplate] = [
        // Real Claude usage
        ContractTemplate(id: "burn", emoji: "💸", real: true,
                         title: { "Burn \(Fmt.usd($0)) of real Claude usage" },
                         progress: { $0.snap.todayCost },
                         makeTarget: { round(max(3, $0.snap.last7 / 7 * 0.8), to: 1) },
                         format: { Fmt.usd($0) }),
        ContractTemplate(id: "output", emoji: "✍️", real: true,
                         title: { "Have Claude write \(Fmt.tokens($0)) output tokens" },
                         progress: { Double($0.snap.todayOutput) },
                         makeTarget: { round(max(20_000, $0.snap.avgDailyOutput * 0.8), to: 10_000) }),
        ContractTemplate(id: "requests", emoji: "📨", real: true,
                         title: { "Make \(Int($0)) Claude requests" },
                         progress: { Double($0.snap.todayRequests) },
                         makeTarget: { round(max(30, $0.snap.avgDailyRequests * 0.8), to: 10) },
                         format: { String(Int($0)) }),
        ContractTemplate(id: "cachehit", emoji: "🎯", real: true,
                         title: { _ in "Keep a 90%+ cache hit rate over 50+ requests" },
                         progress: { m in
                             let s = m.snap
                             let all = Double(s.todayCacheRead + s.todayCacheWrite + s.todayInput)
                             guard s.todayRequests >= 50, all > 0 else { return 0 }
                             return Double(s.todayCacheRead) / all >= 0.9 ? 1 : 0
                         },
                         makeTarget: { _ in 1 },
                         format: { $0 >= 1 ? "done" : "not yet" }),
        ContractTemplate(id: "rush", emoji: "🔥", real: true,
                         title: { "Spend \(Int($0 / 60)) minutes in Rush Hour" },
                         progress: { $0.todayStat.rushSeconds },
                         makeTarget: { _ in 900 },
                         format: { "\(Int($0 / 60))m" }),
        // In-game
        ContractTemplate(id: "process", emoji: "⚙️", real: false,
                         title: { "Process \(Fmt.tokens($0)) tokens" },
                         progress: { $0.todayStat.processed },
                         makeTarget: { m in round(max(200_000, m.throughput * 3600), to: 100_000) }),
        ContractTemplate(id: "build", emoji: "🏗️", real: false,
                         title: { "Hire \(Int($0)) buildings" },
                         progress: { Double($0.todayStat.built) },
                         makeTarget: { _ in 25 },
                         format: { String(Int($0)) }),
        ContractTemplate(id: "golden", emoji: "🪙", real: false,
                         title: { "Catch \(Int($0)) golden tokens" },
                         progress: { Double($0.todayStat.golden) },
                         makeTarget: { _ in 3 },
                         format: { String(Int($0)) }),
        ContractTemplate(id: "ship", emoji: "🚢", real: false,
                         title: { "Ship \(Int($0)) features by hand" },
                         progress: { Double($0.todayStat.ships) },
                         makeTarget: { _ in 300 },
                         format: { String(Int($0)) }),
        ContractTemplate(id: "refine", emoji: "💎", real: false,
                         title: { "Refine a lane \(Int($0)) times" },
                         progress: { Double($0.todayStat.refines) },
                         makeTarget: { _ in 2 },
                         format: { String(Int($0)) }),
    ]

    static func template(_ id: String) -> ContractTemplate? { templates.first { $0.id == id } }
}

/// Small deterministic generator so a day's contracts are the same all day.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension GameModel {
    var contractSlots: Int { level("lawyer") >= 2 ? 4 : 3 }
    var contractRewardMult: Double { 1 + 0.5 * Double(level("lawyer")) }

    /// Deal today's contracts (2 on real usage, the rest in-game) once real usage has loaded.
    func ensureContracts() {
        guard hasUsage else { return }
        let day = todayKey
        guard var c = s.contracts, c.day == day else { s.contracts = deal(day); return }
        if c.contracts.count < contractSlots, let fresh = deal(day) {
            let extra = fresh.contracts.filter { f in !c.contracts.contains { $0.id == f.id } }
            c.contracts += extra.prefix(contractSlots - c.contracts.count)
            s.contracts = c
        }
    }

    private func deal(_ day: String) -> ContractDay? {
        var rng = SeededRandom(state: UInt64(stableHash(day)))
        let real = Contracts.templates.filter(\.real).shuffled(using: &rng)
        let game = Contracts.templates.filter { !$0.real }.shuffled(using: &rng)
        let picks = Array(real.prefix(2)) + Array(game.prefix(contractSlots - 2))
        return ContractDay(day: day, contracts: picks.map { Contract(id: $0.id, target: $0.makeTarget(self)) })
    }

    private func stableHash(_ s: String) -> Int {
        s.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fff_ffff }
    }

    func contractProgress(_ c: Contract) -> Double {
        guard let t = Contracts.template(c.id) else { return 0 }
        return min(1, t.progress(self) / max(c.target, 1e-9))
    }

    func contractReward(_ c: Contract) -> (cash: Double, credits: Double) {
        let real = Contracts.template(c.id)?.real ?? false
        let cash = max(25_000, incomeLong * 600) * contractRewardMult
        return (cash, (real ? 6 : 3) * contractRewardMult)
    }

    func claim(_ c: Contract) {
        guard var day = s.contracts, let i = day.contracts.firstIndex(where: { $0.id == c.id }),
              !day.contracts[i].claimed, contractProgress(c) >= 1 else { return }
        day.contracts[i].claimed = true
        s.contracts = day
        let r = contractReward(c)
        earn(r.cash)
        s.bonusCredits += r.credits
        s.contractsDone += 1
        play("Hero")
        say("📜 Contract done! +\(Fmt.big(r.cash)) and 💎 \(Fmt.big(r.credits, dollar: false))")
        checkAchievements()
    }
}

// MARK: - Random events

extension GameModel {
    /// Minutes of recent income, with a floor so events matter early on.
    private func minutes(_ n: Double) -> Double { max(5_000, incomeLong * 60 * n) }

    private func effect(_ label: String, seconds: Double, value: Double = 1, throughput: Double = 1, monkeys: Double = 1) {
        s.effects.append(TimedEffect(label: label, valueMult: value, throughputMult: throughput,
                                     monkeyMult: monkeys, until: Date().addingTimeInterval(seconds)))
    }

    func choose(_ option: GameEvent.Option) {
        guard event != nil else { return }
        let text = option.action(self)
        event = nil
        say(text)
        checkAchievements()
    }

    func makeEvent() -> GameEvent {
        let expires = Date().addingTimeInterval(40)
        typealias O = GameEvent.Option
        let pick = Int.random(in: 0..<8)
        switch pick {
        case 0:
            let offer = minutes(10)
            return GameEvent(emoji: "🤵", title: "A VC wants in",
                             text: "\(Fmt.big(offer)) now for a board seat. Board meetings slow everything: -10% value for 30 minutes.",
                             options: [O(label: "Take the money") { m in
                                           m.earn(offer); m.effect("🤵 Board meetings", seconds: 1800, value: 0.9)
                                           return "🤵 Funded! +\(Fmt.big(offer))" },
                                       O(label: "Stay lean") { _ in "🤵 You kept your cap table clean" }],
                             expires: expires)
        case 1:
            let fee = minutes(3)
            return GameEvent(emoji: "📉", title: "GPU shortage",
                             text: "Supply is tight: throughput -40% for 5 minutes, unless you pay \(Fmt.big(fee)) for priority access.",
                             options: [O(label: "Pay \(Fmt.big(fee))") { m in
                                           if m.s.cash >= fee { m.s.cash -= fee; return "📉 Priority access secured" }
                                           m.effect("📉 GPU shortage", seconds: 300, throughput: 0.6)
                                           return "📉 Couldn't afford it. Throughput -40% for 5 minutes" },
                                       O(label: "Ride it out") { m in
                                           m.effect("📉 GPU shortage", seconds: 300, throughput: 0.6)
                                           return "📉 Throughput -40% for 5 minutes" }],
                             expires: expires)
        case 2:
            let cash = minutes(5)
            return GameEvent(emoji: "🚀", title: "Your demo went viral",
                             text: "Everyone wants a piece. Ride the wave for x3 value over 60 seconds, or sell the clip for \(Fmt.big(cash)).",
                             options: [O(label: "Ride the wave") { m in
                                           m.effect("🚀 Viral", seconds: 60, value: 3)
                                           return "🚀 x3 value for 60 seconds. Process everything!" },
                                       O(label: "Cash out") { m in m.earn(cash); return "🚀 Sold the clip: +\(Fmt.big(cash))" }],
                             expires: expires)
        case 3:
            return GameEvent(emoji: "🧾", title: "Surprise audit",
                             text: "Settle for 5% of your cash, or gamble: a coin flip between nothing and losing 15%.",
                             options: [O(label: "Settle (5%)") { m in
                                           let fee = m.s.cash * 0.05; m.s.cash -= fee
                                           return "🧾 Settled for \(Fmt.big(fee))" },
                                       O(label: "Gamble") { m in
                                           if Bool.random() { return "🧾 The auditors found nothing. Lucky!" }
                                           let loss = m.s.cash * 0.15; m.s.cash -= loss
                                           return "🧾 Ouch: -\(Fmt.big(loss))" }],
                             expires: expires)
        case 4:
            let cash = minutes(2)
            return GameEvent(emoji: "🍌", title: "Banana shipment",
                             text: "A truckload of bananas arrived. Feed the monkeys (x5 monkey throughput for 3 minutes) or sell them for \(Fmt.big(cash)).",
                             options: [O(label: "Feed the monkeys") { m in
                                           m.effect("🍌 Banana rush", seconds: 180, monkeys: 5)
                                           return "🍌 The monkeys are typing furiously" },
                                       O(label: "Sell bananas") { m in m.earn(cash); return "🍌 +\(Fmt.big(cash))" }],
                             expires: expires)
        case 5:
            let tokens = max(1_000_000, capacity * 0.05)
            let cash = minutes(3)
            return GameEvent(emoji: "📦", title: "Open-source dataset",
                             text: "Someone dumped \(Fmt.tokens(tokens)) tokens of public data. Pour it into your tank as cache reads, or sell the mirror rights for \(Fmt.big(cash)).",
                             options: [O(label: "Pour it in") { m in
                                           m.pour(.cached, tokens: tokens)
                                           return "📦 +\(Fmt.tokens(tokens)) cache tokens in the tank" },
                                       O(label: "Sell the rights") { m in m.earn(cash); return "📦 +\(Fmt.big(cash))" }],
                             expires: expires)
        case 6:
            let fee = minutes(2)
            return GameEvent(emoji: "🌩️", title: "Upstream outage",
                             text: "Your cloud is down. Wait it out (no processing for 60s, then x1.5 throughput for 4 minutes as you catch up), or pay \(Fmt.big(fee)) for a failover.",
                             options: [O(label: "Wait it out") { m in
                                           m.effect("🌩️ Outage", seconds: 60, throughput: 0)
                                           m.effect("🌩️ Catching up", seconds: 300, throughput: 1.5)
                                           return "🌩️ Down for a minute, then catch-up mode" },
                                       O(label: "Failover") { m in
                                           m.s.cash = max(0, m.s.cash - fee); return "🌩️ Failover held. -\(Fmt.big(fee))" }],
                             expires: expires)
        default:
            let fee = minutes(5)
            return GameEvent(emoji: "🏆", title: "Weekend hackathon",
                             text: "Host it for \(Fmt.big(fee)) in pizza: +50% throughput for 15 minutes.",
                             options: [O(label: "Order the pizza") { m in
                                           guard m.s.cash >= fee else { return "🍕 Not enough cash for pizza" }
                                           m.s.cash -= fee
                                           m.effect("🍕 Hackathon", seconds: 900, throughput: 1.5)
                                           return "🍕 Hackathon on: +50% throughput" },
                                       O(label: "Skip it") { _ in "🏆 Maybe next weekend" }],
                             expires: expires)
        }
    }

    /// Tokens from events: priced like the lane's current stock.
    func pour(_ lane: Lane, tokens: Double) {
        let p = basePrice(lane)
        s.tank[lane.rawValue].tokens += tokens
        s.tank[lane.rawValue].value += tokens * p
        spill()
    }
}
