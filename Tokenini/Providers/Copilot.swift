import Foundation

enum Copilot {
    static func parse(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        let json = try JSON.parse(data)
        guard let plan = PlanInfo(json["copilot_plan"] as? String) else { throw CLIError.schemaMismatch }
        let quota = json.object("quota_snapshots")?.object("premium_interactions")
        let credits = quota?["token_based_billing"] as? Bool ?? json["token_based_billing"] as? Bool ?? false
        let exact = quota?.date("quota_reset_at") ?? json.date("quota_reset_date_utc") ?? json.date("quota_reset_date")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let limit = quota?.number("entitlement").flatMap { $0 > 0 ? $0 : nil }
        let left = quota?.number("remaining") ?? quota?.number("quota_remaining")
        var used = credits ? quota?.number("credits_used") : nil
        if used == nil, let left, let limit, (0 ... limit).contains(left) { used = limit - left }
        let remaining = quota?.number("percent_remaining")
        if let remaining, !(0 ... 100).contains(remaining) { throw CLIError.schemaMismatch }
        var percent = remaining.map { 100 - $0 }
        if percent == nil, let limit, let used, used >= 0 { percent = min(100, used / limit * 100) }
        let unlimited = quota?["unlimited"] as? Bool == true
        let window = QuotaWindow(id: "monthly", label: credits ? "AI credits" : "Premium requests",
                                 usedPercent: unlimited ? nil : percent, used: used, limit: limit,
                                 isUnlimited: unlimited, resetsAt: exact ?? utc.dateInterval(of: .month, for: now)?.end,
                                 resetPrecision: exact == nil ? .derived : .exact)
        return .init(providerId: .copilot, authState: .signedIn, planInfo: plan, windows: [window],
                     source: .undocumentedAPI, observedAt: quota?.date("timestamp_utc") ?? now, fetchedAt: now)
    }
}
