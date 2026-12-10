import AppKit
import SwiftUI

struct FloatText: Identifiable {
    let id = UUID()
    let text: String
    let dx: CGFloat
}

struct GameView: View {
    @EnvironmentObject var game: GameModel
    @EnvironmentObject var store: UsageStore
    @AppStorage("sound") private var sound = true
    @State private var floats: [FloatText] = []
    @State private var confirmReset = false
    @State private var showTrophies = false
    @State private var showLab = false
    @State private var showLedger = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background
                VStack(spacing: 12) {
                    topBar
                    HStack(alignment: .top, spacing: 12) {
                        leftColumn.frame(width: 300)
                        VStack(spacing: 12) {
                            TankCard()
                            upgradesCard
                            buildingsCard
                        }
                    }
                    ipoBar
                }
                .padding(16)

                if let g = game.golden {
                    goldenToken(g)
                        .position(x: geo.size.width * g.x, y: geo.size.height * g.y)
                        .transition(.scale.combined(with: .opacity))
                }
                if let e = game.event {
                    VStack {
                        EventCard(event: e).padding(.top, 90)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let t = game.toast {
                    VStack {
                        Spacer()
                        Text(t)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Capsule().fill(Gold.card))
                            .overlay(Capsule().stroke(Gold.border))
                            .shadow(color: .black.opacity(0.5), radius: 12)
                            .padding(.bottom, 80)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .animation(.spring(duration: 0.35), value: game.toast)
            .animation(.spring(duration: 0.4), value: game.golden?.id)
            .animation(.spring(duration: 0.4), value: game.event?.id)
        }
        .frame(minWidth: 1120, minHeight: 800)
        .environment(\.colorScheme, .dark)
        .onAppear {
            // Show in the Dock and Cmd-Tab while the game is open.
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            game.bind(to: store)
            game.isPlaying = true
            let args = CommandLine.arguments
            if args.contains("--show-trophies") {
                DebugSnapshot.render(TrophyRoom().environmentObject(game), size: CGSize(width: 720, height: 560), suffix: "-trophies")
            }
            if args.contains("--show-lab") {
                DebugSnapshot.render(ResearchLab().environmentObject(game), size: CGSize(width: 720, height: 520), suffix: "-lab")
            }
            if args.contains("--show-ledger") {
                DebugSnapshot.render(LedgerView().environmentObject(game), size: CGSize(width: 720, height: 470), suffix: "-ledger")
            }
            if args.contains("--show-treasury") {
                // Wait for the first usage scan so the numbers are real.
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    DebugSnapshot.render(TreasuryView().environmentObject(store).environmentObject(game).fixedSize(),
                                         size: CGSize(width: 380, height: 760), suffix: "-treasury")
                }
            }
            if args.contains("--show-event") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { game.event = game.makeEvent() }
            }
            DebugSnapshot.scheduleIfRequested(title: "Token Tycoon")
        }
        .onDisappear {
            game.isPlaying = false
            game.save()
            NSApp.setActivationPolicy(.accessory)
        }
        .confirmationDialog("Erase all progress?", isPresented: $confirmReset) {
            Button("Erase everything", role: .destructive) { game.resetEverything() }
        } message: {
            Text("Cash, buildings, research, shares and achievements go back to zero, and the tank refills from your last 24 hours. Burn credits you have already spent stay spent.")
        }
    }

    private var background: some View {
        ZStack {
            Gold.bg
            RadialGradient(colors: [Gold.mid.opacity(0.12), .clear], center: .topLeading, startRadius: 0, endRadius: 700)
            RadialGradient(colors: [Gold.mid.opacity(0.08), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 600)
        }
        .ignoresSafeArea()
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 10) {
                Text("◆")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Gold.gradient))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Token Tycoon").font(.custom("Didot", size: 22).weight(.bold)).foregroundStyle(.white)
                    Text("Every token you burn with Claude flows in here")
                        .font(.system(size: 11)).italic().foregroundStyle(Gold.mid)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(Fmt.big(game.s.cash))
                    .font(.custom("Didot", size: 38).weight(.bold))
                    .monospacedDigit()
                    .goldText()
                    .shadow(color: Gold.mid.opacity(0.35), radius: 10)
                Text("+" + Fmt.big(game.income) + " / sec  ·  value x" + String(format: "%.2f", game.multiplier))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Gold.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                if game.rushActive {
                    statChip("🔥", "Rush x" + String(format: "%.1f", game.rushMult),
                             "Rush Hour: you spent \(Fmt.usd(game.snap.last10MinCost)) of real Claude usage in the last 10 minutes.")
                }
                statChip("📅", "\(game.streak)d · x" + String(format: "%.2f", game.streakMult),
                         "Streak: \(game.streak) days in a row with $1+ of real Claude usage. +5% value per day, up to 10 days.")
                Button { showLab.toggle() } label: {
                    statChip("💎", Fmt.big(game.burnAvailable, dollar: false),
                             "Burn credits: $1 of real API-equivalent usage = 1 credit. Click for the Lab.")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showLab, arrowEdge: .bottom) { ResearchLab().environmentObject(game) }
                Button { showTrophies.toggle() } label: {
                    statChip("🏆", "\(game.s.achieved.count)/\(Achievements.all.count)",
                             "Achievements: +\(game.s.achieved.count)% value. Click to see them all.")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showTrophies, arrowEdge: .bottom) { TrophyRoom().environmentObject(game) }
                if game.s.shares > 0 {
                    statChip("📈", "\(game.s.shares)", "\(game.s.shares) shares: +\(game.s.shares * 3)% value forever, from IPOs.")
                }
                Button { showLedger.toggle() } label: { statChip("📒", "Ledger", "History and lifetime stats") }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showLedger, arrowEdge: .bottom) { LedgerView().environmentObject(game) }
                Menu {
                    Toggle("Sound effects", isOn: $sound)
                    Button("Save now") { game.save(); game.say("💾 Saved") }
                    Divider()
                    Button("Erase all progress…") { confirmReset = true }
                } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton)
                .frame(width: 28)
            }
        }
    }

    private func statChip(_ icon: String, _ text: String, _ help: String) -> some View {
        HStack(spacing: 4) {
            Text(icon)
            Text(text).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(Capsule().fill(Gold.mid.opacity(0.08)))
        .overlay(Capsule().stroke(Gold.border))
        .help(help)
    }

    // MARK: Left column

    private var leftColumn: some View {
        VStack(spacing: 12) {
            shipCard
            ContractsCard()
            perksCard
            Spacer(minLength: 0)
        }
    }

    private var shipCard: some View {
        VStack(spacing: 6) {
            Label2(text: "Ship a feature")
            ZStack {
                Button {
                    let v = game.ship()
                    let f = FloatText(text: v > 0 ? "+" + Fmt.big(v) : "Tank empty!", dx: .random(in: -50...50))
                    floats.append(f)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { floats.removeAll { $0.id == f.id } }
                } label: {
                    ZStack {
                        Circle()
                            .fill(RadialGradient(colors: [Gold.light, Gold.mid, Gold.deep],
                                                 center: .init(x: 0.35, y: 0.3), startRadius: 4, endRadius: 70))
                            .overlay(Circle().stroke(Gold.light.opacity(0.6), lineWidth: 2))
                            .shadow(color: Gold.mid.opacity(game.frenzy ? 0.9 : 0.45), radius: game.frenzy ? 30 : 16)
                        Text("◆")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundStyle(Color(red: 0.25, green: 0.17, blue: 0.04).opacity(0.85))
                    }
                    .frame(width: 92, height: 92)
                }
                .buttonStyle(PressScale())

                ForEach(floats) { f in
                    FloatingLabel(text: f.text, dx: f.dx)
                }
            }
            .frame(height: 100)
            Text(game.tankTokens < 1
                 ? "Tank empty. Go ship something with Claude!"
                 : Fmt.tokens(game.clickTokens) + (game.clickTokens == 1 ? " token · " : " tokens · ") + Fmt.big(game.clickValue) + " per ship")
                .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Gold.secondary)
            effectBadges
        }
        .frame(maxWidth: .infinity)
        .card(gilded: true)
    }

    private var effectBadges: some View {
        let effects = game.activeEffects
        return HStack(spacing: 4) {
            if game.overclocked { effectBadge("⚡ x2", game.s.overclockUntil) }
            if game.frenzy { effectBadge("🪙 x7", game.s.frenzyUntil) }
            if game.ghosting { effectBadge("👻", game.s.ghostUntil) }
            ForEach(effects.prefix(3)) { e in effectBadge(e.label, e.until, good: e.valueMult >= 1 && e.throughputMult >= 1) }
        }
        .frame(minHeight: 18)
    }

    private func effectBadge(_ text: String, _ until: Date?, good: Bool = true) -> some View {
        let left = max(0, Int((until ?? Date()).timeIntervalSinceNow))
        return Text("\(text) \(left / 60):\(String(format: "%02d", left % 60))")
            .font(.system(size: 9, weight: .bold)).monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(good ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(good ? AnyShapeStyle(Gold.gradient) : AnyShapeStyle(Color.red.opacity(0.6))))
    }

    private var perksCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label2(text: "Burn perks")
                Spacer()
                Button { showLab = true } label: {
                    Text("🧪 The Lab").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(GoldButton(enabled: true))
            }
            ForEach(Perk.allCases) { p in
                let cost = game.perkCost(p)
                let full = game.perkFull(p)
                let ok = game.burnAvailable >= cost && !full
                HStack(spacing: 8) {
                    Text(p.emoji).font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(p.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        Text(p.detail).font(.system(size: 9)).foregroundStyle(Gold.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { game.usePerk(p) } label: {
                        Text(full ? "1h max" : "💎 " + Fmt.big(cost, dollar: false))
                            .font(.system(size: 10, weight: .bold)).monospacedDigit()
                            .frame(minWidth: 46)
                    }
                    .buttonStyle(GoldButton(enabled: ok))
                    .disabled(!ok)
                }
            }
        }
        .card()
    }

    // MARK: Right column

    private var upgradesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label2(text: "Upgrades")
            let offers = game.upgradeOffers
            if offers.isEmpty {
                Text("Hire more staff and ship more features to unlock upgrades.")
                    .font(.system(size: 11)).foregroundStyle(Gold.secondary)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(offers) { u in
                            let ok = game.s.cash >= u.cost
                            Button { game.buyUpgrade(u) } label: {
                                HStack(spacing: 8) {
                                    Text(u.emoji).font(.system(size: 20))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(u.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                        Text(u.detail).font(.system(size: 9)).foregroundStyle(Gold.secondary)
                                        Text(Fmt.big(u.cost)).font(.system(size: 11, weight: .bold)).monospacedDigit()
                                            .foregroundStyle(ok ? Gold.mid : Gold.secondary)
                                    }
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 10).fill(ok ? Gold.mid.opacity(0.10) : Color.white.opacity(0.03)))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(ok ? Gold.border : Color.white.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .disabled(!ok)
                        }
                    }
                }
                .frame(height: 48)
            }
        }
        .card()
    }

    private var buildingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label2(text: "Your empire")
                Spacer()
                Segmented(options: [(1, "×1"), (10, "×10"), (0, "Max")], selection: game.buyQty) { game.buyQty = $0 }
                    .frame(width: 150)
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(GameContent.buildings.indices, id: \.self) { i in
                        if game.isUnlocked(i) { buildingRow(i) } else { lockedRow(i) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .card()
    }

    private func effectText(_ i: Int) -> String {
        let b = GameContent.buildings[i]
        let e = game.effect(of: i)
        let n = Double(game.s.owned[i])
        switch b.kind {
        case .throughput: return Fmt.tokens(e) + " tok/s each · " + Fmt.tokens(e * n) + " tok/s total"
        case .capacity: return "+" + Fmt.tokens(e) + " tank space each · " + Fmt.tokens(e * n) + " total"
        case .synthetic: return String(format: "+%.0f%% synthetic data each · %.0f%% total (max 100%%)", e * 100, e * n * 100)
        case .value: return String(format: "+%.0f%% token value each · +%.0f%% total", e * 100, e * n * 100)
        }
    }

    private func buildingRow(_ i: Int) -> some View {
        let b = GameContent.buildings[i]
        let q = game.quantity(for: i)
        let c = game.cost(of: i, qty: q)
        let ok = game.s.cash >= c
        return HStack(spacing: 12) {
            BuildingIcon(index: i, owned: game.s.owned[i])
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(b.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if game.tierCount(i) > 0 {
                        Text("★\(game.tierCount(i))").font(.system(size: 10, weight: .bold)).foregroundStyle(Gold.mid)
                    }
                }
                Text(b.flavor).font(.system(size: 10)).italic().foregroundStyle(Gold.secondary)
                Text(effectText(i)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Gold.secondary)
            }
            Spacer()
            Text("\(game.s.owned[i])")
                .font(.custom("Didot", size: 26).weight(.bold)).monospacedDigit()
                .goldText()
                .frame(minWidth: 50, alignment: .trailing)
            Button { game.buy(i) } label: {
                VStack(spacing: 0) {
                    Text("Buy ×\(q)").font(.system(size: 10, weight: .bold))
                    Text(Fmt.big(c)).font(.system(size: 12, weight: .bold)).monospacedDigit()
                }
                .frame(width: 92)
            }
            .buttonStyle(GoldButton(enabled: ok))
            .disabled(!ok)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.025)))
    }

    private func lockedRow(_ i: Int) -> some View {
        HStack(spacing: 12) {
            Text("❔").font(.system(size: 24)).frame(width: 48).opacity(0.4)
            Text("Hire a \(GameContent.buildings[i - 1].name) to reveal")
                .font(.system(size: 12)).foregroundStyle(Gold.secondary.opacity(0.6))
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.015)))
    }

    // MARK: IPO

    private var ipoBar: some View {
        let runReady = game.s.runEarned >= GameContent.ipoThreshold
        // Past the run threshold, the bar tracks lifetime toward the next share.
        let progress = runReady && !game.canIPO
            ? min(1, game.s.lifetimeEarned / game.nextShareAt)
            : min(1, game.s.runEarned / GameContent.ipoThreshold)
        return HStack(spacing: 14) {
            Text("🔔").font(.system(size: 22))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(game.canIPO
                         ? "Ready to IPO: reset your empire for \(game.ipoShares) shares (+\(game.ipoShares * 3)% value forever). Tank, research and trophies stay."
                         : runReady
                         ? "Next share at \(Fmt.big(game.nextShareAt)) lifetime: keep growing"
                         : "IPO at \(Fmt.big(GameContent.ipoThreshold)) earned this run")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    Text("Earned this run " + Fmt.big(game.s.runEarned) + " · lifetime " + Fmt.big(game.s.lifetimeEarned))
                        .font(.system(size: 10)).monospacedDigit().foregroundStyle(Gold.secondary)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.06))
                        Capsule().fill(Gold.gradient).frame(width: g.size.width * progress)
                    }
                }
                .frame(height: 8)
            }
            Button("Ring the bell") { game.ipo() }
                .buttonStyle(GoldButton(enabled: game.canIPO))
                .disabled(!game.canIPO)
        }
        .card(gilded: game.canIPO)
    }

    // MARK: Golden token

    private func goldenToken(_ g: GoldenToken) -> some View {
        Button { game.catchGolden() } label: {
            ZStack {
                Circle().fill(Gold.gradient).frame(width: 54, height: 54)
                    .shadow(color: Gold.light.opacity(0.9), radius: 18)
                Text("$").font(.custom("Didot", size: 30).weight(.bold))
                    .foregroundStyle(Color(red: 0.3, green: 0.2, blue: 0.05))
            }
        }
        .buttonStyle(PressScale())
        .help("Catch it!")
        .modifier(Pulse())
    }
}

// MARK: - Bits

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(duration: 0.15), value: configuration.isPressed)
    }
}

struct GoldButton: ButtonStyle {
    let enabled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Color(red: 0.1, green: 0.07, blue: 0.02) : Gold.secondary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(enabled ? AnyShapeStyle(Gold.gradient) : AnyShapeStyle(Color.white.opacity(0.05)))
            )
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(enabled ? Gold.light.opacity(0.4) : Color.white.opacity(0.08)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct FloatingLabel: View {
    let text: String
    let dx: CGFloat
    @State private var up = false
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .bold)).monospacedDigit()
            .foregroundStyle(Gold.light)
            .shadow(color: .black.opacity(0.6), radius: 3)
            .offset(x: dx, y: up ? -95 : -30)
            .opacity(up ? 0 : 1)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.85)) { up = true } }
    }
}

struct Pulse: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? 1.1 : 0.95)
            .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { on = true } }
    }
}

extension DebugSnapshot {
    /// Render a view in an off-screen window and save it next to the snapshot path.
    static func render<V: View>(_ view: V, size: CGSize, suffix: String) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1].replacingOccurrences(of: ".png", with: suffix + ".png")
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        win.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            win.orderOut(nil)
        }
    }
}

/// `--snapshot <path.png>`: save the game window to a PNG a few seconds after it
/// opens (for checking the layout without screen-recording permission).
enum DebugSnapshot {
    static func scheduleIfRequested(title: String) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1]
        let delay = Double(ProcessInfo.processInfo.environment["SNAPSHOT_DELAY"] ?? "") ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            // The game window, then any other visible window (popovers) as -2, -3...
            let wins = NSApp.windows.filter { $0.isVisible && ($0.title == title || $0.className.contains("Popover")) }
            for (n, w) in wins.enumerated() {
                guard let view = w.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let out = n == 0 ? path : path.replacingOccurrences(of: ".png", with: "-\(n + 1).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            }
        }
    }
}

// MARK: - Trophy room

struct TrophyRoom: View {
    @EnvironmentObject var game: GameModel
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Trophy Room").font(.custom("Didot", size: 24).weight(.bold)).goldText()
                Spacer()
                Text("\(game.s.achieved.count) of \(Achievements.all.count) · +\(game.s.achieved.count)% value forever")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Gold.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(Gold.gradient)
                        .frame(width: g.size.width * Double(game.s.achieved.count) / Double(Achievements.all.count))
                }
            }
            .frame(height: 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Achievement.Category.allCases, id: \.self) { cat in
                        let items = Achievements.all.filter { $0.category == cat }
                        let got = items.filter { game.s.achieved[$0.id] != nil }.count
                        VStack(alignment: .leading, spacing: 6) {
                            Label2(text: "\(cat.rawValue) · \(got)/\(items.count)")
                            LazyVGrid(columns: cols, spacing: 8) {
                                ForEach(items) { a in badge(a) }
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .padding(18)
        .frame(width: 720, height: 560)
        .background(Gold.bg)
        .environment(\.colorScheme, .dark)
    }

    private func badge(_ a: Achievement) -> some View {
        let date = game.s.achieved[a.id]
        let got = date != nil
        let secret = a.hidden && !got
        return HStack(spacing: 10) {
            Text(secret ? "❔" : a.emoji)
                .font(.system(size: 26))
                .grayscale(got ? 0 : 1)
                .opacity(got ? 1 : 0.35)
            VStack(alignment: .leading, spacing: 2) {
                Text(secret ? "???" : a.name)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(got ? Color.white : Gold.secondary)
                Text(secret ? "A secret. Keep playing." : a.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(Gold.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = date {
                    Text(d.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 9)).foregroundStyle(Gold.mid)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(got ? Gold.mid.opacity(0.10) : Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(got ? Gold.border : Color.white.opacity(0.06)))
        .overlay(alignment: .topTrailing) {
            if game.lastUnlocked == a.id {
                Text("NEW").font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Gold.gradient))
                    .padding(6)
            }
        }
    }
}


/// A segmented control drawn in SwiftUI. The system segmented Picker leaks
/// observation state every time its parent view updates, which here is
/// several times a second for as long as the window is open.
struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    let selection: T
    let pick: (T) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { o in
                let on = o.0 == selection
                Text(o.1)
                    .font(.system(size: 11, weight: on ? .bold : .medium))
                    .foregroundStyle(on ? Color(red: 0.1, green: 0.07, blue: 0.02) : Color.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(on ? AnyShapeStyle(Gold.mid) : AnyShapeStyle(Color.clear)))
                    .contentShape(Rectangle())
                    .onTapGesture { pick(o.0) }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
    }
}
