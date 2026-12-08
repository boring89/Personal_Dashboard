import Charts
import SwiftUI

// MARK: - Token tank

struct TankCard: View {
    @EnvironmentObject var game: GameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label2(text: "Token tank")
                Text(Fmt.tokens(game.tankTokens) + " / " + Fmt.tokens(game.capacity) + " tokens")
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                if game.tankFill >= 0.999 {
                    Text("FULL · cheapest tokens spill")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.orange)
                }
                Spacer()
                stat("💨", String(format: "x%.2f", game.pressure),
                     String(format: "Pressure: the fuller the tank, the more every token sells for. A full tank gives x%.2f; Vaults raise that.", 1 + game.pressureRating))
                stat("⚙️", Fmt.tokens(game.throughput) + " tok/s", "Throughput: tokens your buildings sell per second, most valuable lane first.")
                stat("🧪", String(format: "%.0f%%", game.syntheticFraction * 100),
                     "Synthetic data: this share of your 7-day average usage is distilled into the tank, even on quiet days.")
            }
            gauge
            valve
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 4) {
                    ForEach(Lane.allCases) { laneRow($0) }
                }
                intakeTicker.frame(width: 230)
            }
        }
        .card()
    }

    private func stat(_ icon: String, _ text: String, _ help: String) -> some View {
        HStack(spacing: 4) {
            Text(icon).font(.system(size: 11))
            Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Gold.light)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(Color.white.opacity(0.05)))
        .help(help)
    }

    /// One bar, segmented by lane, against the tank's capacity.
    private var gauge: some View {
        GeometryReader { g in
            let cap = max(1, game.capacity)
            HStack(spacing: 2) {
                ForEach(Lane.allCases) { l in
                    let w = g.size.width * min(1, game.s.tank[l.rawValue].tokens / cap)
                    if w >= 1 {
                        Rectangle().fill(l.color.opacity(0.85)).frame(width: w)
                    }
                }
                Spacer(minLength: 0)
            }
            .clipShape(Capsule())
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(alignment: .leading) {
                // Where the valve holds the tank.
                if game.s.reserve > 0 {
                    Rectangle().fill(Color.white.opacity(0.9))
                        .frame(width: 2, height: 16)
                        .offset(x: g.size.width * game.s.reserve - 1)
                }
            }
        }
        .frame(height: 10)
    }

    /// How much of the tank to hold back for pressure.
    private var valve: some View {
        HStack(spacing: 8) {
            Text("HOLD BACK").font(.system(size: 9, weight: .heavy)).foregroundStyle(Gold.secondary)
            Picker("", selection: Binding(get: { game.s.reserve }, set: { game.setReserve($0) })) {
                ForEach([0.0, 0.25, 0.5, 0.75, 0.9], id: \.self) { Text("\(Int($0 * 100))%").tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 230)
            Text(game.tankTokens < game.reserveTokens
                 ? "Filling: half of what arrives is sold, half is kept"
                 : "Buildings sell everything above the line")
                .font(.system(size: 10)).foregroundStyle(Gold.secondary)
            Spacer()
        }
        .help("The valve keeps this share of the tank in stock. Stock builds pressure, which raises what tokens sell for, but leaves less room for bursts: a full tank spills its cheapest tokens. Clicking the coin ships from the reserve anyway.")
    }

    private func laneRow(_ l: Lane) -> some View {
        let st = game.s.tank[l.rawValue]
        let c = game.refineCost(l)
        let ok = game.s.cash >= c
        return HStack(spacing: 8) {
            Circle().fill(l.color).frame(width: 8, height: 8)
            Text(l.emoji).font(.system(size: 15))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(l.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    if game.s.refine[l.rawValue] > 0 {
                        Text("Lv\(game.s.refine[l.rawValue])").font(.system(size: 9, weight: .bold)).foregroundStyle(Gold.mid)
                    }
                }
                Text(Fmt.tokens(st.tokens) + " waiting · " + priceText(game.price(l) * game.multiplier) + " each")
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(Gold.secondary)
            }
            Spacer()
            Button { game.refineLane(l) } label: {
                VStack(spacing: 0) {
                    Text("Refine x1.5").font(.system(size: 9, weight: .bold))
                    Text(Fmt.big(c)).font(.system(size: 11, weight: .bold)).monospacedDigit()
                }
                .frame(width: 78)
            }
            .buttonStyle(GoldButton(enabled: ok))
            .disabled(!ok)
            .help("\(l.blurb). Refining multiplies what every \(l.short.lowercased()) token sells for.")
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.025)))
    }

    private func priceText(_ v: Double) -> String {
        v >= 100 ? Fmt.big(v) : "$" + String(format: v >= 1 ? "%.2f" : "%.3f", v)
    }

    private var intakeTicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("LIVE INTAKE").font(.system(size: 9, weight: .heavy)).foregroundStyle(Gold.secondary)
                Spacer()
                if game.rushActive {
                    Text("🔥 RUSH x\(String(format: "%.1f", game.rushMult))")
                        .font(.system(size: 9, weight: .heavy)).foregroundStyle(Color.orange)
                }
            }
            if game.intake.isEmpty {
                Text("Waiting for your next Claude request…")
                    .font(.system(size: 10)).italic().foregroundStyle(Gold.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(game.intake.prefix(4)) { it in
                    HStack(spacing: 5) {
                        Text(it.family).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 46, alignment: .leading)
                        Text(Fmt.tokens(Double(it.tokens)) + " tok").font(.system(size: 10)).monospacedDigit()
                            .foregroundStyle(Gold.secondary)
                        Spacer()
                        Text("+" + Fmt.big(it.value)).font(.system(size: 10, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Gold.mid)
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.25)))
        .animation(.spring(duration: 0.4), value: game.intake.first?.id)
    }
}

// MARK: - Daily contracts

struct ContractsCard: View {
    @EnvironmentObject var game: GameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label2(text: "Daily contracts")
                Spacer()
                Text("new ones in " + timeLeft).font(.system(size: 10)).foregroundStyle(Gold.secondary)
            }
            if let day = game.s.contracts {
                ForEach(day.contracts) { row($0) }
            } else {
                Text("Reading your Claude usage…").font(.system(size: 11)).foregroundStyle(Gold.secondary)
            }
        }
        .card()
    }

    private var timeLeft: String {
        let cal = Calendar.current
        let end = cal.startOfDay(for: Date()).addingTimeInterval(86400)
        let m = Int(end.timeIntervalSinceNow / 60)
        return "\(m / 60)h \(m % 60)m"
    }

    private func row(_ c: Contract) -> some View {
        let t = Contracts.template(c.id)
        let p = game.contractProgress(c)
        let done = p >= 1
        return HStack(spacing: 8) {
            Text(t?.emoji ?? "📜").font(.system(size: 17))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(t?.title(c.target) ?? c.id)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.claimed ? Gold.secondary : .white)
                        .strikethrough(c.claimed)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if t?.real == true {
                        Text("REAL").font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                            .padding(.horizontal, 3).padding(.vertical, 1)
                            .background(Capsule().fill(Lane.context.color))
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.06))
                        Capsule().fill(done ? AnyShapeStyle(Gold.gradient) : AnyShapeStyle(Gold.mid.opacity(0.5)))
                            .frame(width: g.size.width * p)
                    }
                }
                .frame(height: 4)
            }
            if c.claimed {
                Text("✓").font(.system(size: 14, weight: .bold)).foregroundStyle(Gold.mid).frame(width: 52)
            } else if done {
                Button("Claim") { game.claim(c) }
                    .font(.system(size: 11, weight: .bold))
                    .buttonStyle(GoldButton(enabled: true))
                    .frame(width: 52)
            } else {
                Text(progressText(c, t)).font(.system(size: 9)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(Gold.secondary).frame(width: 64, alignment: .trailing)
            }
        }
        .help(rewardText(c))
    }

    private func progressText(_ c: Contract, _ t: ContractTemplate?) -> String {
        guard let t else { return "" }
        if c.id == "cachehit" { return "\(game.snap.todayRequests)/50 req" }
        return t.format(t.progress(game)) + "/" + t.format(c.target)
    }

    private func rewardText(_ c: Contract) -> String {
        let r = game.contractReward(c)
        return "Reward: \(Fmt.big(r.cash)) and 💎 \(Fmt.big(r.credits, dollar: false)) Burn credits"
    }
}

// MARK: - Research lab

struct ResearchLab: View {
    @EnvironmentObject var game: GameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("The Lab").font(.custom("Didot", size: 24).weight(.bold)).goldText()
                Spacer()
                Text("💎 " + Fmt.big(game.burnAvailable, dollar: false) + " Burn credits")
                    .font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(.white)
            }
            Text("Research is permanent: it survives IPOs. Paid with Burn credits, which only real Claude usage (and contracts) earn.")
                .font(.system(size: 11)).foregroundStyle(Gold.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<3) { col in
                    VStack(spacing: 6) {
                        ForEach(Research.all.filter { $0.column == col }.sorted { $0.row < $1.row }) { r in
                            node(r)
                            if r.row < 2 {
                                Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Gold.secondary.opacity(0.6))
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 720)
        .background(Gold.bg)
        .environment(\.colorScheme, .dark)
    }

    private func node(_ r: ResearchDef) -> some View {
        let lv = game.level(r.id)
        let unlocked = game.researchUnlocked(r)
        let maxed = game.researchMaxed(r)
        let ok = game.canResearch(r)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(unlocked ? r.emoji : "🔒").font(.system(size: 20))
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.name).font(.system(size: 12, weight: .bold)).foregroundStyle(unlocked ? .white : Gold.secondary)
                    Text(r.maxLevel.map { "Level \(lv)/\($0)" } ?? "Level \(lv)")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(Gold.mid)
                }
                Spacer()
            }
            Text(r.detail).font(.system(size: 10)).foregroundStyle(Gold.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if maxed {
                Text("Maxed").font(.system(size: 11, weight: .bold)).foregroundStyle(Gold.mid)
            } else if !unlocked, let req = r.requires, let def = Research.byID(req.0) {
                Text("Needs \(def.name) \(req.1)").font(.system(size: 10)).italic().foregroundStyle(Gold.secondary)
            } else {
                Button { game.doResearch(r) } label: {
                    Text("💎 " + Fmt.big(game.researchCost(r), dollar: false))
                        .font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GoldButton(enabled: ok))
                .disabled(!ok)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 122, maxHeight: 122, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(lv > 0 ? Gold.mid.opacity(0.10) : Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(lv > 0 ? Gold.border : Color.white.opacity(0.06)))
        .opacity(unlocked ? 1 : 0.6)
    }
}

// MARK: - Ledger

struct LedgerView: View {
    @EnvironmentObject var game: GameModel

    private struct Day: Identifiable {
        let date: Date
        let real: Double
        let earned: Double
        var id: Date { date }
    }

    private var days: [Day] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<14).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            let st = game.s.stats[GameModel.dayFormat.string(from: d)]
            return Day(date: d, real: st?.realIngested ?? 0, earned: st?.earned ?? 0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The Ledger").font(.custom("Didot", size: 24).weight(.bold)).goldText()
            HStack(spacing: 12) {
                chart("Real Claude usage poured in", days.map { ($0.date, $0.real) }) { Fmt.usd($0) }
                chart("Earned in game", days.map { ($0.date, $0.earned) }) { Fmt.big($0) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                fact("Tokens processed", Fmt.tokens(game.s.lifetimeProcessed))
                fact("Tokens spilled", Fmt.tokens(game.s.lifetimeSpilled))
                fact("Real usage ingested", Fmt.usd(game.s.lifetimeIngested))
                fact("Lifetime earned", Fmt.big(game.s.lifetimeEarned))
                fact("Rush Hour", "\(Int(game.s.rushSeconds / 3600))h \(Int(game.s.rushSeconds / 60) % 60)m")
                fact("Contracts done", "\(game.s.contractsDone)")
                fact("Events lived", "\(game.s.eventsSeen)")
                fact("IPOs", "\(game.s.ipos)")
                fact("Streak", "\(game.streak) days")
                fact("Golden tokens", "\(game.s.goldenCaught)")
                fact("Features shipped", "\(game.s.clicks)")
                fact("Models used", game.s.families.sorted().joined(separator: ", ").isEmpty ? "–" : game.s.families.sorted().joined(separator: ", "))
            }
        }
        .padding(18)
        .frame(width: 720)
        .background(Gold.bg)
        .environment(\.colorScheme, .dark)
    }

    private func chart(_ title: String, _ points: [(Date, Double)], _ fmt: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label2(text: title)
            Chart(points, id: \.0) { p in
                BarMark(x: .value("Day", p.0, unit: .day), y: .value("Value", p.1))
                    .foregroundStyle(Gold.gradient)
                    .cornerRadius(3)
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(fmt(d)).font(.system(size: 9)) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.system(size: 9))
                }
            }
            .frame(height: 140)
        }
        .card()
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k.uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Gold.secondary)
            Text(v).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.03)))
    }
}

// MARK: - Random event card

struct EventCard: View {
    @EnvironmentObject var game: GameModel
    let event: GameEvent

    var body: some View {
        VStack(spacing: 10) {
            Text(event.emoji).font(.system(size: 40))
            Text(event.title).font(.custom("Didot", size: 22).weight(.bold)).goldText()
            Text(event.text).font(.system(size: 12)).foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach(event.options) { o in
                    Button { game.choose(o) } label: {
                        Text(o.label).font(.system(size: 12, weight: .bold)).frame(minWidth: 120)
                    }
                    .buttonStyle(GoldButton(enabled: true))
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, event.expires.timeIntervalSince(ctx.date))
                GeometryReader { g in
                    Capsule().fill(Gold.mid.opacity(0.5)).frame(width: g.size.width * left / 40)
                }
                .frame(height: 3)
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 16).fill(Gold.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Gold.border, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.6), radius: 30)
    }
}
