import Foundation

/// One de-duplicated API response from the Claude Code logs.
struct UsageEntry {
    let id: String
    let date: Date
    let model: String
    let input: Int
    let output: Int
    let cacheWrite: Int
    let cacheRead: Int
    let costInput: Double
    let costOutput: Double
    let costWrite: Double
    let costRead: Double
    var cost: Double { costInput + costOutput + costWrite + costRead }
    var tokens: Int { input + output + cacheWrite + cacheRead }
}

/// Reads ~/.claude/projects/**/*.jsonl incrementally: each file is read from
/// where the last scan stopped, so refreshes only cost the new lines.
// Only ever used from UsageStore's serial queue, so unsynchronized state is safe.
final class UsageScanner: @unchecked Sendable {
    private struct FileState {
        var offset: UInt64
        var inode: UInt64
    }

    private var files: [String: FileState] = [:]
    private(set) var entries: [String: UsageEntry] = [:]
    private let roots: [URL]
    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let iso = ISO8601DateFormatter()
    private let needle = Data("\"usage\"".utf8)

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var r = [home.appendingPathComponent(".claude/projects"),
                 home.appendingPathComponent(".config/claude/projects")]
        if let extra = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            r.append(URL(fileURLWithPath: extra).appendingPathComponent("projects"))
        }
        roots = r
    }

    /// Scan for new lines. Returns true when anything changed.
    @discardableResult
    func scan() -> Bool {
        var changed = false
        let fm = FileManager.default
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let it = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in it where url.pathExtension == "jsonl" {
                if scanFile(url) { changed = true }
            }
        }
        return changed
    }

    private func scanFile(_ url: URL) -> Bool {
        let path = url.path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return false }
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        var state = files[path] ?? FileState(offset: 0, inode: inode)
        if state.inode != inode || size < state.offset { state = FileState(offset: 0, inode: inode) }
        guard size > state.offset, let fh = try? FileHandle(forReadingFrom: url) else {
            files[path] = state
            return false
        }
        defer { try? fh.close() }
        do { try fh.seek(toOffset: state.offset) } catch { return false }
        guard let data = try? fh.readToEnd(), !data.isEmpty else { return false }

        // Only consume complete lines; a partial last line is read next time.
        guard let lastNewline = data.lastIndex(of: 0x0A) else { files[path] = state; return false }
        var changed = false
        var start = data.startIndex
        while start <= lastNewline {
            let end = data[start...lastNewline].firstIndex(of: 0x0A) ?? lastNewline
            let line = data[start..<end]
            if line.range(of: needle) != nil, parse(line) { changed = true }
            start = end + 1
        }
        state.offset += UInt64(lastNewline - data.startIndex + 1)
        files[path] = state
        return changed
    }

    private func parse(_ line: Data) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let msg = obj["message"] as? [String: Any],
              let usage = msg["usage"] as? [String: Any],
              let model = msg["model"] as? String, model.hasPrefix("claude-"),
              let ts = obj["timestamp"] as? String,
              let date = isoFrac.date(from: ts) ?? iso.date(from: ts) else { return false }

        // One response is logged once per content block: de-duplicate.
        let key = "\(msg["id"] as? String ?? UUID().uuidString)|\(obj["requestId"] as? String ?? "")"
        if entries[key] != nil { return false }

        func int(_ d: [String: Any]?, _ k: String) -> Int { (d?[k] as? NSNumber)?.intValue ?? 0 }
        let input = int(usage, "input_tokens")
        let output = int(usage, "output_tokens")
        let read = int(usage, "cache_read_input_tokens")
        let write = int(usage, "cache_creation_input_tokens")
        let cc = usage["cache_creation"] as? [String: Any]
        var w5 = int(cc, "ephemeral_5m_input_tokens"), w1h = int(cc, "ephemeral_1h_input_tokens")
        if cc == nil { w5 = write; w1h = 0 }

        var ci = 0.0, co = 0.0, cw = 0.0, cr = 0.0
        if var p = Pricing.price(for: model) {
            if model.hasPrefix("claude-haiku-5-5") && input + read + w5 + w1h > 100_000 { p = Pricing.haiku55Long }
            let k = ((usage["speed"] as? String) == "fast" ? Pricing.fastMultiplier : 1) / 1_000_000
            ci = Double(input) * p.input * k
            co = Double(output) * p.output * k
            cw = (Double(w5) * 1.25 + Double(w1h) * 2.0) * p.input * k
            cr = Double(read) * p.cacheRead * k
        }
        entries[key] = UsageEntry(id: key, date: date, model: model, input: input, output: output,
                                  cacheWrite: write, cacheRead: read,
                                  costInput: ci, costOutput: co, costWrite: cw, costRead: cr)
        return true
    }
}
