import Foundation

enum Codex {
    static func login(_ status: Data) -> AuthState {
        let text = String(decoding: status, as: UTF8.self)
        if text.contains("Logged in using ChatGPT") { return .signedIn }
        if text.contains("API key") { return .notASubscription }
        return .unknown
    }

    static func rpc(_ data: Data) throws -> UsageSnapshot {
        var replies = [Int: JSON]()
        for line in data.split(separator: 10) {
            guard let frame = try? JSON.parse(Data(line)), let id = frame["id"] as? Int else { continue }
            if let error = frame.object("error") {
                switch error["code"] as? Int {
                case 401: throw CLIError.notLoggedIn
                case 429: throw CLIError.rateLimited(error.number("retryAfter") ?? 60)
                case -32601, -32602: throw CLIError.unsupportedVersion
                default: throw CLIError.nonZeroExit(-1, "RPC unavailable")
                }
            }
            replies[id] = frame.object("result")
        }
        guard let user = replies[2], let raw = user["account"] else { throw CLIError.schemaMismatch }
        if raw is NSNull { return .init(providerId: .codex, authState: .authRequired) }
        guard let account = raw as? JSON, let type = account["type"] as? String else { throw CLIError.schemaMismatch }
        if type == "apiKey" || type == "amazonBedrock" { return .init(providerId: .codex, authState: .notASubscription) }
        guard type == "chatgpt", let result = replies[3] else { throw CLIError.schemaMismatch }
        let groups: [JSON]
        if let buckets = result["rateLimitsByLimitId"] as? [String: JSON], !buckets.isEmpty {
            groups = buckets.keys.sorted().compactMap { buckets[$0] }
        } else if let one = result.object("rateLimits") { groups = [one] }
        else { throw CLIError.schemaMismatch }
        let windows = try groups.enumerated().flatMap { try windowsFor($0.element, index: $0.offset, multiple: groups.count > 1) }
        return UsageSnapshot(providerId: .codex, authState: .signedIn,
                             planInfo: PlanInfo(account["planType"] as? String ?? groups.first?["planType"] as? String), windows: windows)
    }

    private static func windowsFor(_ bucket: JSON, index: Int, multiple: Bool) throws -> [QuotaWindow] {
        let keys = ["primary", "secondary"] + bucket.keys.sorted().filter {
            $0 != "primary" && $0 != "secondary" && bucket.object($0)?["windowDurationMins"] != nil
        }
        guard keys.contains(where: bucket.keys.contains) else { throw CLIError.schemaMismatch }
        return try keys.enumerated().compactMap { position, key in
            guard let raw = bucket[key], !(raw is NSNull) else { return nil }
            guard let value = raw as? JSON else { throw CLIError.schemaMismatch }
            var label = "Window \(position + 1)"
            if let mins = (value["windowDurationMins"] ?? value["window_minutes"]) as? Int, mins > 0 {
                label = mins % 1440 == 0 ? "\(mins / 1440)d" : mins % 60 == 0 ? "\(mins / 60)h" : "\(mins)m"
            }
            if multiple {
                let name = PlanInfo(bucket["limitName"] as? String ?? bucket["limitId"] as? String)?.name
                label = (name ?? "#\(index + 1)") + " · " + label
            }
            return try value.window(id: "\(index)-\(position)", label: label)
        }
    }

    static func rollout(_ data: Data) throws -> UsageSnapshot {
        for line in data.split(separator: 10).reversed() where line.range(of: Data("token_count".utf8)) != nil {
            guard let event = try? JSON.parse(Data(line)), event["type"] as? String == "event_msg",
                  let payload = event.object("payload"), payload["type"] as? String == "token_count",
                  let limits = payload.object("rate_limits"), let date = event.date("timestamp") else { continue }
            let plan = limits["plan_type"] as? String ?? payload["chatgpt_plan_type"] as? String
            return UsageSnapshot(providerId: .codex, authState: .unknown, planInfo: PlanInfo(plan),
                                 windows: try windowsFor(limits, index: 0, multiple: false), source: .localLogs, observedAt: date)
        }
        throw CLIError.schemaMismatch
    }

    static func fallback() throws -> UsageSnapshot {
        guard let file = Locations.latest(in: Locations.sessions, prefix: "rollout-") else { throw CLIError.binaryNotFound }
        return try rollout(Locations.tail(file, count: 4 * 1024 * 1024))
    }
}
