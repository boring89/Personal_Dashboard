import Foundation
import SwiftUI
import WidgetKit

struct DayPoint: Identifiable {
    let day: Date
    let cost: Double
    var id: Date { day }
}

/// One real request, as the game ingests it: tokens per lane and their
/// real API cost in dollars.
struct FeedItem: Identifiable {
    let id: String
    let date: Date
    let model: String
    let output: Int
    let context: Int      // fresh input + cache writes
    let cached: Int       // cache reads
    let costOutput: Double
    let costContext: Double
    let costCached: Double
    var cost: Double { costOutput + costContext + costCached }
    var tokens: Int { output + context + cached }
}

struct Snapshot {
    var todayCost = 0.0
    var todayInput = 0
    var todayTokens = 0
    var todayRequests = 0
    var todayOutput = 0
    var todayCacheRead = 0
    var todayCacheWrite = 0
    var yesterdayCost = 0.0
    var burnPerHour = 0.0
    var last7 = 0.0
    var monthToDate = 0.0
    var projectedMonth = 0.0
    var allTime = 0.0
    var paidOffDay: [String: Date] = [:]   // plan id -> day the fee was covered
    var recent: [DayPoint] = []            // last 14 days, oldest first
    var hourly: [Double] = Array(repeating: 0, count: 24)
    var updated = Date()
    /// Requests from the last 36 hours, oldest first (the game's intake).
    var feed: [FeedItem] = []
    /// Real cost of the last 10 minutes (Rush Hour).
    var last10MinCost = 0.0
    /// Real spend in the last minute, for the menu bar's burn rate.
    var last1MinCost = 0.0
    /// Real spend per second right now: the last minute's average. A request is
    /// only logged once it finishes, so while a long one is still running the
    /// last minute is empty; then fall back to the 5-minute average.
    var burnPerSecond: Double { last1MinCost > 0 ? last1MinCost / 60 : last5MinCost / 300 }
    var last5MinCost = 0.0
    /// 7-day averages: tokens and real $ per second per lane (output,
    /// context, cached), and per-day output tokens and requests.
    var avgLaneTokens: [Double] = [0, 0, 0]
    var avgLaneCost: [Double] = [0, 0, 0]
    var avgDailyOutput = 0.0
    var avgDailyRequests = 0.0
}

@MainActor
/// The display currency and its exchange rate. Rates are fetched once a day
/// (USD base, no key, nothing about the user is sent) and cached.
final class FX: ObservableObject {
    static let shared = FX()
    @Published var code: String {
        didSet {
            UserDefaults.standard.set(code, forKey: "currency")
            apply()
        }
    }
    @Published private(set) var rates: [String: Double]
    private var timer: Timer?

    private init() {
        let d = UserDefaults.standard
        code = d.string(forKey: "currency") ?? "USD"
        rates = (d.dictionary(forKey: "fxRates") as? [String: Double]) ?? [:]
        apply()
        fetchIfStale()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.fetchIfStale() }
    }

    var rate: Double { code == "USD" ? 1 : (rates[code] ?? Currency.fallback[code] ?? 1) }
    private func apply() { Currency.set(code: code, rate: rates[code]) }

    private func fetchIfStale() {
        let d = UserDefaults.standard
        if !rates.isEmpty, Date().timeIntervalSince1970 - d.double(forKey: "fxUpdated") < 86_400 { return }
        guard let url = URL(string: "https://open.er-api.com/v6/latest/USD") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let all = json["rates"] as? [String: Double] else { return }
            let picked = all.filter { Currency.codes.contains($0.key) && $0.value > 0 }
            guard !picked.isEmpty else { return }
            DispatchQueue.main.async {
                self.rates = picked
                UserDefaults.standard.set(picked, forKey: "fxRates")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "fxUpdated")
                self.apply()
            }
        }.resume()
    }
}

final class UsageStore: ObservableObject {
    @Published private(set) var snap = Snapshot()
    @Published private(set) var loading = true

    private let scanner = UsageScanner()
    private let queue = DispatchQueue(label: "usage.scan", qos: .utility)
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        let scanner = self.scanner
        queue.async {
            scanner.scan()
            let snap = Self.summarize(Array(scanner.entries.values), history: Self.loadHistory())
            DispatchQueue.main.async {
                self.snap = snap
                self.loading = false
                self.publishToWidget()
            }
        }
    }

    private var lastWidgetReload = Date.distantPast
    private var lastWidgetCost = -1.0
    private var lastWidgetSave = Date.distantPast

    /// Write the numbers for the desktop widget and ask it to redraw. Widget
    /// reloads are rationed by macOS, so redraw at most every 5 minutes.
    func publishToWidget(force: Bool = false) {
        let s = snap
        let data = WidgetData(
            updated: s.updated, todayCost: s.todayCost, todayTokens: s.todayTokens,
            todayRequests: s.todayRequests, yesterdayCost: s.yesterdayCost, burnPerHour: s.burnPerHour,
            last7: s.last7, monthToDate: s.monthToDate, projectedMonth: s.projectedMonth,
            allTime: s.allTime, paidOffDay: s.paidOffDay,
            recent: s.recent.map { WidgetData.Day(day: $0.day, cost: $0.cost) },
            planID: UserDefaults.standard.string(forKey: "plan") ?? "max5",
            currency: Currency.code, fxRate: Currency.rate)
        let changed = abs(s.todayCost - lastWidgetCost) >= 0.01
        // The widget redraws rarely, so don't rewrite its file on every 10-second scan.
        let reload = force || (changed && Date().timeIntervalSince(lastWidgetReload) >= 300)
        if reload || Date().timeIntervalSince(lastWidgetSave) >= 60 {
            try? data.save()
            lastWidgetSave = Date()
        }
        if reload {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetData.kind)
            lastWidgetReload = Date()
            lastWidgetCost = s.todayCost
        }
    }

    /// Daily totals already exported by scripts/export_usage.py. Used for days
    /// whose transcripts Claude Code has since pruned.
    nonisolated static func loadHistory() -> [String: Double] {
        // The export only changes hourly; re-read it at most every 5 minutes.
        historyLock.lock(); defer { historyLock.unlock() }
        if Date().timeIntervalSince(historyRead) < 300 { return historyCache }
        historyCache = readHistory()
        historyRead = Date()
        return historyCache
    }
    nonisolated(unsafe) private static var historyCache: [String: Double] = [:]
    nonisolated(unsafe) private static var historyRead = Date.distantPast
    private static let historyLock = NSLock()

    nonisolated private static func readHistory() -> [String: Double] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let url = home.appendingPathComponent("Library/Application Support/claude-usage-dashboard/data/usage.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let days = obj["days"] as? [[String: Any]] else { return [:] }
        var out: [String: Double] = [:]
        for d in days {
            if let k = d["date"] as? String, let c = (d["cost"] as? NSNumber)?.doubleValue { out[k] = c }
        }
        return out
    }

    nonisolated static func summarize(_ entries: [UsageEntry], history: [String: Double]) -> Snapshot {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"

        let now = Date()
        let today = cal.startOfDay(for: now)
        let todayKey = fmt.string(from: today)
        var daily: [String: Double] = [:]
        var s = Snapshot()

        for e in entries {
            let key = fmt.string(from: e.date)
            daily[key, default: 0] += e.cost
            if now.timeIntervalSince(e.date) < 36 * 3600 {
                s.feed.append(FeedItem(id: e.id, date: e.date, model: e.model, output: e.output,
                                       context: e.input + e.cacheWrite, cached: e.cacheRead,
                                       costOutput: e.costOutput, costContext: e.costInput + e.costWrite,
                                       costCached: e.costRead))
                if now.timeIntervalSince(e.date) < 600 { s.last10MinCost += e.cost }
                if now.timeIntervalSince(e.date) < 60 { s.last1MinCost += e.cost }
                if now.timeIntervalSince(e.date) < 300 { s.last5MinCost += e.cost }
            }
            if now.timeIntervalSince(e.date) < 7 * 86400 {
                let k = 1.0 / (7 * 86400)
                s.avgLaneTokens[0] += Double(e.output) * k
                s.avgLaneTokens[1] += Double(e.input + e.cacheWrite) * k
                s.avgLaneTokens[2] += Double(e.cacheRead) * k
                s.avgLaneCost[0] += e.costOutput * k
                s.avgLaneCost[1] += (e.costInput + e.costWrite) * k
                s.avgLaneCost[2] += e.costRead * k
                s.avgDailyOutput += Double(e.output) / 7
                s.avgDailyRequests += 1.0 / 7
            }
            if key == todayKey {
                s.todayCost += e.cost
                s.todayInput += e.input
                s.todayTokens += e.tokens
                s.todayRequests += 1
                s.todayOutput += e.output
                s.todayCacheRead += e.cacheRead
                s.todayCacheWrite += e.cacheWrite
                s.hourly[cal.component(.hour, from: e.date)] += e.cost
            }
        }
        s.feed.sort { $0.date < $1.date }
        // Older exported days fill in what the logs no longer have.
        for (k, v) in history where daily[k] == nil { daily[k] = v }

        func cost(_ d: Date) -> Double { daily[fmt.string(from: d)] ?? 0 }
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: today)! }

        s.yesterdayCost = cost(day(-1))
        s.last7 = (0..<7).reduce(0) { $0 + cost(day(-$1)) }
        s.recent = (0..<14).reversed().map { DayPoint(day: day(-$0), cost: cost(day(-$0))) }
        s.allTime = daily.values.reduce(0, +)

        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: today))!
        let dayOfMonth = cal.component(.day, from: today)
        let daysInMonth = cal.range(of: .day, in: .month, for: today)!.count
        var running = 0.0
        for i in 0..<dayOfMonth {
            let d = cal.date(byAdding: .day, value: i, to: monthStart)!
            running += cost(d)
            for plan in Plan.all where s.paidOffDay[plan.id] == nil && running >= plan.fee {
                s.paidOffDay[plan.id] = d
            }
        }
        s.monthToDate = running
        s.projectedMonth = running / Double(dayOfMonth) * Double(daysInMonth)

        let hoursSoFar = max(1, now.timeIntervalSince(today) / 3600)
        s.burnPerHour = s.todayCost / hoursSoFar
        s.updated = now
        return s
    }
}
