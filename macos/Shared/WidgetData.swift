import Foundation

/// What the menu bar app hands to the desktop widget. The widget is sandboxed
/// and cannot read ~/.claude, so the app writes this file and the widget reads it
/// (the widget's entitlements allow read-only access to this one folder).
struct WidgetData: Codable {
    struct Day: Codable, Hashable {
        let day: Date
        let cost: Double
    }

    var updated: Date
    var todayCost: Double
    var todayTokens: Int
    var todayRequests: Int
    var yesterdayCost: Double
    var burnPerHour: Double
    var last7: Double
    var monthToDate: Double
    var projectedMonth: Double
    var allTime: Double
    var paidOffDay: [String: Date]
    var recent: [Day]          // last 14 days, oldest first
    var planID: String
    var currency: String? = nil
    var fxRate: Double? = nil

    static let kind = "TokenTreasuryWidget"

    /// The real home folder, also from inside the widget's sandbox
    /// (where NSHomeDirectory() points at the container instead).
    static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir))
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var fileURL: URL {
        realHome.appendingPathComponent("Library/Application Support/TokenTreasury/widget.json")
    }

    static func load() -> WidgetData? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? dec.decode(WidgetData.self, from: data) else { return nil }
        Currency.set(code: d.currency ?? "USD", rate: d.fxRate)
        return d
    }

    func save() throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        let url = Self.fileURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: url, options: .atomic)
    }

    static let placeholder = WidgetData(
        updated: Date(), todayCost: 84.97, todayTokens: 181_900_000, todayRequests: 859,
        yesterdayCost: 41.68, burnPerHour: 3.77, last7: 130.04, monthToDate: 130.04,
        projectedMonth: 576, allTime: 399.25, paidOffDay: [:],
        recent: (0..<14).map { i in
            Day(day: Calendar.current.date(byAdding: .day, value: i - 13, to: Calendar.current.startOfDay(for: Date()))!,
                cost: [0, 0, 196, 19, 10, 4, 39, 2, 0, 0, 1, 0, 42, 85][i])
        },
        planID: "max5")
}
