import AppKit
import Charts
import SwiftUI

@main
struct TokenTreasuryApp: App {
    @StateObject private var store = UsageStore()
    /// Not a @StateObject on purpose: the App body would then re-evaluate (and
    /// relayout the menu bar) on every game tick. Only the views that show the
    /// game observe it.
    private let game = GameModel.shared
    @ObservedObject private var fx = FX.shared

    init() {
        // `TokenTreasury --print` prints today's numbers and exits (for checks).
        if CommandLine.arguments.contains("--print") {
            let scanner = UsageScanner()
            let t0 = Date()
            scanner.scan()
            let s = UsageStore.summarize(Array(scanner.entries.values), history: UsageStore.loadHistory())
            print(String(format: "today $%.2f  tokens %d  requests %d  7d $%.2f  month $%.2f  projected $%.0f  all $%.2f  (%.1fs)",
                         s.todayCost, s.todayTokens, s.todayRequests, s.last7, s.monthToDate,
                         s.projectedMonth, s.allTime, Date().timeIntervalSince(t0)))
            exit(0)
        }
        if CommandLine.arguments.contains("--login-status") {
            print("login item: " + LoginItem.statusText)
            exit(0)
        }
        LoginItem.enableOnFirstRun()
    }

    /// Rush Hour in the game: enough real spend in the last 10 minutes.
    private var rush: Bool {
        store.snap.last10MinCost >= game.rushThreshold && Date().timeIntervalSince(store.snap.updated) < 180
    }

    /// Real burn right now: API-equivalent spend per second, averaged over the last minute.
    private var burnRate: String {
        _ = fx.rate   // redraw when the currency or its rate changes
        let fresh = Date().timeIntervalSince(store.snap.updated) < 180
        return Fmt.rate(fresh ? store.snap.burnPerSecond : 0)
    }

    var body: some Scene {
        MenuBarExtra {
            TreasuryView()
                .environmentObject(store)
                .environmentObject(game)
        } label: {
            // Menu bar shows today's burn, and a flame during Rush Hour.
            MenuBarLabel(text: store.loading ? "◆ …" : (rush ? "🔥 " : "◆ ") + Fmt.usd(store.snap.todayCost) + " · " + burnRate)
                .onAppear { game.bind(to: store) }
        }
        .menuBarExtraStyle(.window)

        Window("Token Tycoon", id: "game") {
            GameView()
                .environmentObject(store)
                .environmentObject(game)
        }
        .defaultSize(width: 1180, height: 880)
        // Don't pop the game open at login.
        .defaultLaunchBehavior(.suppressed)
    }
}

/// The menu bar title. Also opens the game at launch with `--open-game` (for testing).
struct MenuBarLabel: View {
    let text: String
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(text)
            .monospacedDigit()
            .onAppear {
                if CommandLine.arguments.contains("--open-game") { openWindow(id: "game") }
            }
    }
}

// MARK: - Main view

struct TreasuryView: View {
    @EnvironmentObject var store: UsageStore
    @AppStorage("plan") private var planID = "max5"
    @ObservedObject private var fx = FX.shared
    @State private var launchAtLogin = LoginItem.isEnabled
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject var game: GameModel
    @AppStorage("webURL") private var webURL = "https://boring89.github.io/Personal_Dashboard/"

    private var s: Snapshot { store.snap }
    private var plan: Plan { Plan.byID(planID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            hero
            HStack(spacing: 10) {
                stat("Last 7 days", Fmt.usd(s.last7))
                stat("This month", Fmt.usd(s.monthToDate))
                stat("All-time", Fmt.usd(s.allTime), gold: true)
            }
            chart
            planCard
            playButton
            footer
        }
        .padding(16)
        .frame(width: 380)
        .background(Gold.bg)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("◆")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Gold.gradient))
            VStack(alignment: .leading, spacing: 0) {
                Text("Token Treasury")
                    .font(.custom("Didot", size: 19).weight(.bold))
                    .foregroundStyle(.white)
                Text("Updated " + s.updated.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11))
                    .foregroundStyle(Gold.secondary)
            }
            Spacer()
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .foregroundStyle(Gold.mid)
                .help("Refresh now")
        }
    }

    private var hero: some View {
        let rank = Rank.forProjection(s.projectedMonth)
        let diff = s.todayCost - s.yesterdayCost
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Label2(text: "Burned today · API prices")
                    Text(Fmt.usd(s.todayCost))
                        .font(.custom("Didot", size: 46).weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .goldText()
                        .shadow(color: Gold.mid.opacity(0.3), radius: 10)
                    if s.yesterdayCost > 0 {
                        Text((diff >= 0 ? "▲ " : "▼ ") + Fmt.usd(abs(diff)) + (diff >= 0 ? " more" : " less") + " than yesterday")
                            .font(.system(size: 11))
                            .foregroundStyle(diff >= 0 ? Gold.mid : .green)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(rank.icon).font(.system(size: 30))
                    Text(rank.name)
                        .font(.custom("Didot", size: 15).weight(.bold))
                        .goldText()
                    Text("on pace for " + Fmt.usd(s.projectedMonth, digits: 0))
                        .font(.system(size: 10))
                        .foregroundStyle(Gold.secondary)
                        .lineLimit(1)
                }
                .fixedSize()
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Gold.mid.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Gold.border))
                .help(rank.motto)
            }
            HStack(spacing: 6) {
                chip(Fmt.compact(s.todayTokens), "tokens torched")
                chip(Fmt.usd(s.burnPerHour), "per hour")
                chip("\(s.todayRequests)", "requests")
            }
        }
        .card(gilded: true)
    }

    private func chip(_ value: String, _ label: String) -> some View {
        (Text(value).bold().foregroundColor(.white) + Text(" " + label).foregroundColor(Gold.secondary))
            .font(.system(size: 11))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Gold.mid.opacity(0.07)))
            .overlay(Capsule().stroke(Gold.border))
    }

    private func stat(_ label: String, _ value: String, gold: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label2(text: label)
            Group {
                if gold {
                    Text(value).goldText()
                } else {
                    Text(value).foregroundStyle(.white)
                }
            }
            .font(.custom("Didot", size: 18).weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label2(text: "Last 14 days")
            Chart(s.recent) { p in
                BarMark(x: .value("Day", p.day, unit: .day), y: .value("Cost", p.cost), width: .ratio(0.7))
                    .foregroundStyle(Calendar.current.isDateInToday(p.day)
                        ? AnyShapeStyle(Gold.gradient) : AnyShapeStyle(Gold.deep.opacity(0.85)))
                    .cornerRadius(3)
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel {
                        if let d = v.as(Double.self) { Text(Fmt.usd(d, digits: 0)).font(.system(size: 9)) }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
                        .font(.system(size: 9))
                }
            }
            .frame(height: 110)
        }
        .card()
    }

    private var planCard: some View {
        let ratio = s.monthToDate / plan.fee
        let scale = max(s.projectedMonth, plan.fee, s.monthToDate) * 1.05
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label2(text: "Subscription heist")
                Spacer()
                Picker("", selection: $planID) {
                    ForEach(Plan.all) { p in Text(p.name).tag(p.id) }
                }
                .pickerStyle(.segmented)
                .onChange(of: planID) { store.publishToWidget(force: true) }
                .labelsHidden()
                .frame(width: 200)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.1f×", ratio))
                    .font(.custom("Didot", size: 34).weight(.bold))
                    .goldText()
                Text(ratio >= 1
                     ? Fmt.usd(s.monthToDate - plan.fee) + " of free tokens so far"
                     : Fmt.usd(plan.fee - s.monthToDate) + " to break even")
                    .font(.system(size: 11))
                    .foregroundStyle(ratio >= 1 ? .green : Gold.secondary)
                Spacer()
            }
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(Gold.mid.opacity(0.18))
                        .frame(width: w * min(1, s.projectedMonth / scale))
                    Capsule().fill(Gold.gradient)
                        .frame(width: w * min(1, s.monthToDate / scale))
                        .shadow(color: Gold.mid.opacity(0.5), radius: 6)
                    Rectangle().fill(.white).frame(width: 2, height: 16)
                        .offset(x: w * plan.fee / scale - 1)
                }
            }
            .frame(height: 10)
            HStack {
                kv("Projected", Fmt.usd(s.projectedMonth, digits: 0))
                Spacer()
                kv("Fee", Fmt.usd(plan.fee, digits: 0))
                Spacer()
                kv("Paid off", s.paidOffDay[plan.id].map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "Not yet")
            }
        }
        .card(gilded: true)
    }

    private func kv(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label2(text: k)
            Text(v).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var playButton: some View {
        Button {
            openWindow(id: "game")
            NSApp.activate(ignoringOtherApps: true)
        } label: {
            VStack(spacing: 6) {
                HStack {
                    Text("🎮")
                    Text("Play Token Tycoon").fontWeight(.semibold)
                    Spacer()
                    Text(Fmt.big(game.s.cash)).monospacedDigit()
                    Text("+" + Fmt.big(game.income) + "/s").monospacedDigit().foregroundStyle(Gold.secondary)
                }
                HStack(spacing: 6) {
                    Text("Tank").font(.system(size: 10, weight: .bold)).foregroundStyle(Gold.secondary)
                    GeometryReader { g in
                        let cap = max(1, game.capacity)
                        HStack(spacing: 1) {
                            ForEach(Lane.allCases) { l in
                                let w = g.size.width * min(1, game.s.tank[l.rawValue].tokens / cap)
                                if w >= 1 { Rectangle().fill(l.color.opacity(0.85)).frame(width: w) }
                            }
                            Spacer(minLength: 0)
                        }
                        .clipShape(Capsule())
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .frame(height: 6)
                    Text(String(format: "%.0f%%", game.tankFill * 100)).font(.system(size: 10)).monospacedDigit()
                        .foregroundStyle(Gold.secondary)
                    if let c = game.s.contracts {
                        let ready = c.contracts.filter { !$0.claimed && game.contractProgress($0) >= 1 }.count
                        if ready > 0 {
                            Text("📜 \(ready) to claim").font(.system(size: 10, weight: .bold)).foregroundStyle(Gold.mid)
                        }
                    }
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Gold.mid.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Gold.border))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack {
            Button("Open web dashboard") {
                if let url = URL(string: webURL) { NSWorkspace.shared.open(url) }
            }
            Spacer()
            Picker("", selection: $fx.code) {
                ForEach(Currency.codes, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 72)
            .onChange(of: fx.rate) { store.publishToWidget(force: true) }
            .help(fx.code == "USD" ? "Display currency" : String(format: "1 USD = %.4g %@", fx.rate, fx.code))
            Toggle("Open at login", isOn: Binding(
                get: { launchAtLogin },
                set: { LoginItem.set($0); launchAtLogin = LoginItem.isEnabled }))
                .toggleStyle(.checkbox)
                .tint(Gold.mid)
            Button("Quit") { NSApp.terminate(nil) }
                .padding(.leading, 8)
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12))
        .foregroundStyle(Gold.mid)
    }
}
