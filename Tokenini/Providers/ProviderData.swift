import Foundation

typealias JSON = [String: Any]
extension Dictionary where Key == String, Value == Any {
    static func parse(_ data: Data) throws -> JSON {
        guard let value = try? JSONSerialization.jsonObject(with: data) as? JSON else { throw CLIError.schemaMismatch }
        return value
    }
    func object(_ key: String) -> JSON? { self[key] as? JSON }
    func number(_ key: String) -> Double? {
        guard let n = self[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    func date(_ key: String) -> Date? {
        if let n = number(key), n > 0, n < 253402300800 { return Date(timeIntervalSince1970: n) }
        guard var text = self[key] as? String else { return nil }
        if text.count == 10 { text += "T00:00:00Z" }
        return (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: .iso8601.time(includingFractionalSeconds: true)))
    }
    func window(id: String, label: String) throws -> QuotaWindow {
        let percent = number("usedPercent") ?? number("used_percent") ?? number("used_percentage")
        let reset = date("resetsAt") ?? date("resets_at")
        guard percent != nil || reset != nil, (0 ... 100).contains(percent ?? 0) else { throw CLIError.schemaMismatch }
        return QuotaWindow(id: id, label: label, usedPercent: percent, resetsAt: reset)
    }
}

enum Locations {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var support: URL { home.appending(path: "Library/Application Support/Tokenini") }
    static var codex: URL {
        if let root = ProcessInfo.processInfo.environment["CODEX_HOME"], root.hasPrefix("/") {
            return URL(fileURLWithPath: root)
        }
        return home.appending(path: ".codex")
    }
    static var sessions: URL { codex.appending(path: "sessions") }
    static var claude: URL { home.appending(path: ".claude") }
    static var status: URL { support.appending(path: "Claude/limits.json") }
    static var gemini: URL { home.appending(path: ".gemini") }
    static func latest(in folder: URL, prefix: String = "", extension suffix: String = "jsonl") -> URL? {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles]) else { return nil }
        var best: URL?
        var last = Date.distantPast
        for case let file as URL in files where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == suffix {
            guard let meta = try? file.resourceValues(forKeys: Set(keys)), meta.isRegularFile == true,
                  meta.isSymbolicLink != true, let date = meta.contentModificationDate, date > last else { continue }
            best = file
            last = date
        }
        return best
    }
    static func tail(_ file: URL, count: UInt64) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: size - min(count, size))
        return try handle.read(upToCount: Int(count)) ?? Data()
    }
}
