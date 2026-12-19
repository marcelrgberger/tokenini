import Foundation

enum Grok {
    static func auth(_ data: Data) -> AuthState {
        let first = String(decoding: data, as: UTF8.self).split(separator: "\n").first
        switch first {
        case "You are logged in with grok.com.": return .signedIn
        case "You are not authenticated.": return .authRequired
        case "You are logged in with an API key.": return .notASubscription
        default: return .unknown
        }
    }

    static func parse(_ data: Data) throws -> UsageSnapshot {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") {
            let value = try JSON.parse(data)
            if value["authenticated"] as? Bool == false { return .init(providerId: .grok, authState: .authRequired) }
            let plan = PlanInfo(value["plan"] as? String)
            var windows = [QuotaWindow]()
            if let raw = value["windows"] as? [JSON] {
                windows = try raw.enumerated().map { index, window in
                    let label = PlanInfo(window["label"] as? String)?.name ?? "Window \(index + 1)"
                    return try window.window(id: "\(index)", label: label)
                }
            } else if value["used_percent"] != nil || value["usedPercent"] != nil {
                windows = [try value.window(id: "plan", label: "Plan")]
            } else if plan == nil { throw CLIError.schemaMismatch }
            return .init(providerId: .grok, authState: .signedIn, planInfo: plan, windows: windows)
        }
        if text.contains("can't show your plan's usage") { return .init(providerId: .grok, authState: .unknown) }
        if text.localizedCaseInsensitiveContains("not logged in") || text.localizedCaseInsensitiveContains("grok login") {
            return .init(providerId: .grok, authState: .authRequired)
        }
        var plan: PlanInfo?
        var used: Double?
        var reset: Date?
        for line in text.split(separator: "\n") {
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            switch pair[0].lowercased() {
            case "plan": plan = PlanInfo(value)
            case "used", "usage": if value.hasSuffix("%") { used = Double(value.dropLast()) }
            case "resets", "reset": reset = try? Date(value, strategy: .iso8601)
            default: break
            }
        }
        guard plan != nil || used != nil, (0 ... 100).contains(used ?? 0) else { throw CLIError.schemaMismatch }
        return .init(providerId: .grok, authState: .signedIn, planInfo: plan,
                     windows: [QuotaWindow(id: "plan", label: "Plan", usedPercent: used, resetsAt: reset)])
    }

    static func fetch(_ binary: String) async throws -> UsageSnapshot {
        let mode = try auth(await CLIRunner.run(binary, ["models"]))
        if mode.needsLogin || mode == .notASubscription { return .init(providerId: .grok, authState: mode) }
        do { return try parse(await CLIRunner.run(binary, ["usage", "--json"])) }
        catch CLIError.nonZeroExit(_, "unavailable") { return .init(providerId: .grok, authState: mode) }
        catch CLIError.nonZeroExit { return try parse(await CLIRunner.run(binary, ["usage"])) }
        catch CLIError.schemaMismatch {
            var fallback = try parse(await CLIRunner.run(binary, ["usage"]))
            fallback.changedSchema = true
            return fallback
        }
    }
}
