import Foundation

enum Claude {
    static func parse(_ data: Data, status: Data? = nil, observed: Date = Date()) throws -> UsageSnapshot {
        let auth = try JSON.parse(data)
        guard let signedIn = auth["loggedIn"] as? Bool else { throw CLIError.schemaMismatch }
        guard signedIn else { return .init(providerId: .claude, authState: .authRequired) }
        guard let method = auth["authMethod"] as? String else { throw CLIError.schemaMismatch }
        guard method == "claude.ai" else { return .init(providerId: .claude, authState: .notASubscription) }
        var snapshot = UsageSnapshot(providerId: .claude, authState: .signedIn, planInfo: PlanInfo(auth["subscriptionType"] as? String))
        if let status {
            let limits = try JSON.parse(status).object("rate_limits") ?? [:]
            for (key, label) in [("five_hour", "5h"), ("seven_day", "7d"), ("spend_limit", "Spend")] {
                if let value = limits.object(key) { snapshot.windows.append(try value.window(id: key, label: label)) }
            }
            if !snapshot.windows.isEmpty { snapshot.observedAt = observed }
        }
        return snapshot
    }
}

struct SessionEstimate {
    private var file: URL?
    private var inode: UInt64?
    private var offset: UInt64 = 0
    private var modified: Date?
    private var counts: [String: Int] = [:]
    private var total = 0

    mutating func tokens(in url: URL) throws -> Int {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let identity = attrs[.systemFileNumber] as? UInt64
        let date = attrs[.modificationDate] as? Date
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        if file != url || identity != inode || end < offset || (end == offset && modified != date) {
            self = SessionEstimate()
            inode = identity
            file = url
        }
        modified = date
        try handle.seek(toOffset: offset)
        var pending = Data()
        while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
            try Task.checkCancellation()
            pending.append(chunk)
            var start = pending.startIndex
            while let boundary = pending[start...].firstIndex(of: 10) {
                let line = pending[start ..< boundary]
                offset += UInt64(line.count + 1)
                start = boundary + 1
                guard line.range(of: Data("\"usage\"".utf8)) != nil, let event = try? JSON.parse(Data(line)), event["type"] as? String == "assistant",
                      let message = event.object("message"), let id = message["id"] as? String,
                      let usage = message.object("usage") else { continue }
                let count = ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                    .compactMap { usage[$0] as? Int }.filter { (0 ... 1_000_000_000).contains($0) }.reduce(0,+)
                total += count - (counts.updateValue(count, forKey: id) ?? 0)
            }
            pending = Data(pending[start...])
            if pending.count > 16_777_216 { throw CLIError.schemaMismatch }
        }
        return total
    }
}
