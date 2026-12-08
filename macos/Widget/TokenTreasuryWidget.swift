import Charts
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let data: WidgetData
    let isPlaceholder: Bool
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), data: .placeholder, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let d = WidgetData.load()
        completion(Entry(date: Date(), data: d ?? .placeholder, isPlaceholder: d == nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let d = WidgetData.load()
        let entry = Entry(date: Date(), data: d ?? .placeholder, isPlaceholder: d == nil)
        // The menu bar app also asks for a reload when the numbers move.
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

@main
struct TokenTreasuryWidgetBundle: WidgetBundle {
    var body: some Widget { TokenTreasuryWidget() }
}

struct TokenTreasuryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetData.kind, provider: Provider()) { entry in
            WidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ZStack {
                        Gold.bg
                        RadialGradient(colors: [Gold.mid.opacity(0.16), .clear],
                                       center: .topLeading, startRadius: 0, endRadius: 260)
                    }
                }
        }
        .configurationDisplayName("Token Treasury")
        .description("Today's Claude burn at API prices.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Views

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    private var d: WidgetData { entry.data }
    private var rank: Rank { Rank.forProjection(d.projectedMonth) }
    private var plan: Plan { Plan.byID(d.planID) }
    /// Widgets don't run between reloads; anything older than a day reads as $0 today.
    private var stale: Bool { !Calendar.current.isDateInToday(d.updated) }
    private var today: Double { stale ? 0 : d.todayCost }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemMedium: medium
            default: large
            }
        }
        .environment(\.colorScheme, .dark)
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
    }

    // Small: today + rank
    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            brand
            Spacer(minLength: 0)
            Label2(text: "Burned today")
            heroNumber(size: 34)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text(rank.icon).font(.system(size: 14))
                Text(rank.name)
                    .font(.custom("Didot", size: 13).weight(.bold))
                    .goldText()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(Fmt.compact(stale ? 0 : d.todayTokens) + " tokens torched")
                .font(.system(size: 10))
                .foregroundStyle(Gold.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // Medium: today + 14-day bars
    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                brand
                Spacer(minLength: 0)
                Label2(text: "Burned today")
                heroNumber(size: 34)
                delta
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(rank.icon).font(.system(size: 13))
                    Text(rank.name).font(.custom("Didot", size: 13).weight(.bold)).goldText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                bars(height: nil)
                HStack {
                    mini("7 days", Fmt.usd(d.last7, digits: 0))
                    Spacer()
                    mini("Month", Fmt.usd(d.monthToDate, digits: 0))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // Large: everything
    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                brand
                Spacer()
                Text("Updated " + d.updated.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10))
                    .foregroundStyle(Gold.secondary)
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Label2(text: "Burned today · API prices")
                    heroNumber(size: 44)
                    delta
                }
                Spacer()
                VStack(spacing: 1) {
                    Text(rank.icon).font(.system(size: 26))
                    Text(rank.name).font(.custom("Didot", size: 14).weight(.bold)).goldText()
                    Text("on pace for " + Fmt.usd(d.projectedMonth, digits: 0))
                        .font(.system(size: 9))
                        .foregroundStyle(Gold.secondary)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Gold.mid.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Gold.border))
            }
            bars(height: 90)
            planBlock
            HStack {
                mini("7 days", Fmt.usd(d.last7))
                Spacer()
                mini("Month", Fmt.usd(d.monthToDate))
                Spacer()
                mini("All-time", Fmt.usd(d.allTime), gold: true)
            }
        }
    }

    // MARK: pieces

    private var brand: some View {
        HStack(spacing: 5) {
            Text("◆")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                .frame(width: 16, height: 16)
                .background(RoundedRectangle(cornerRadius: 4).fill(Gold.gradient))
            Text("TOKEN TREASURY")
                .font(.system(size: 9, weight: .bold))
                .kerning(1)
                .foregroundStyle(Gold.mid)
        }
    }

    private func heroNumber(size: CGFloat) -> some View {
        Text(Fmt.usd(today))
            .font(.custom("Didot", size: size).weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .goldText()
            .shadow(color: Gold.mid.opacity(0.3), radius: 8)
    }

    @ViewBuilder private var delta: some View {
        if !stale && d.yesterdayCost > 0 {
            let diff = d.todayCost - d.yesterdayCost
            Text((diff >= 0 ? "▲ " : "▼ ") + Fmt.usd(abs(diff)) + " vs yesterday")
                .font(.system(size: 10))
                .foregroundStyle(diff >= 0 ? Gold.mid : .green)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func bars(height: CGFloat?) -> some View {
        Chart(d.recent, id: \.day) { p in
            BarMark(x: .value("Day", p.day, unit: .day), y: .value("Cost", p.cost), width: .ratio(0.7))
                .foregroundStyle(Calendar.current.isDate(p.day, inSameDayAs: d.updated)
                    ? AnyShapeStyle(Gold.gradient) : AnyShapeStyle(Gold.deep.opacity(0.85)))
                .cornerRadius(2)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel {
                    if let x = v.as(Double.self) { Text(Fmt.usd(x, digits: 0)).font(.system(size: 8)) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 4)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(.system(size: 8))
            }
        }
        .frame(height: height)
    }

    private var planBlock: some View {
        let ratio = d.monthToDate / plan.fee
        let scale = max(d.projectedMonth, plan.fee, d.monthToDate) * 1.05
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%.1f×", ratio))
                    .font(.custom("Didot", size: 24).weight(.bold))
                    .goldText()
                Text("of your \(plan.name) fee this month")
                    .font(.system(size: 10))
                    .foregroundStyle(Gold.secondary)
                Spacer()
                Text(ratio >= 1 ? "+" + Fmt.usd(d.monthToDate - plan.fee, digits: 0) + " free" : "Not paid off")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ratio >= 1 ? .green : Gold.secondary)
            }
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(Gold.mid.opacity(0.18)).frame(width: w * min(1, d.projectedMonth / scale))
                    Capsule().fill(Gold.gradient).frame(width: w * min(1, d.monthToDate / scale))
                    Rectangle().fill(.white).frame(width: 2, height: 12).offset(x: w * plan.fee / scale - 1)
                }
            }
            .frame(height: 8)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Gold.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Gold.border))
    }

    private func mini(_ label: String, _ value: String, gold: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label2(text: label)
            Group {
                if gold { Text(value).goldText() } else { Text(value).foregroundStyle(.white) }
            }
            .font(.custom("Didot", size: 15).weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
    }
}
