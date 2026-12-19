import Foundation

enum Grok {
    static func isCask(_ binary: String) -> Bool {
        URL(fileURLWithPath: binary).lastPathComponent.hasPrefix("agent-host-")
    }

    static func auth(_ data: Data) -> AuthState {
        let first = String(decoding: data, as: UTF8.self).split(separator: "\n").first
        switch first {
        case "You are logged in with grok.com.", "You are logged in with cursor.com.": return .signedIn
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
            if let status = value["status"] as? String, status != "ok" { throw CLIError.schemaMismatch }
            let plan = PlanInfo(value["plan"] as? String)
            var windows = [QuotaWindow]()
            if let raw = value["windows"] as? [JSON] {
                windows = try raw.enumerated().map { index, window in
                    let label = PlanInfo(window["label"] as? String)?.name ?? "Window \(index + 1)"
                    return try window.window(id: "\(index)", label: label)
                }
            } else if value["used_percent"] != nil || value["usedPercent"] != nil {
                let label = value["period"] as? String == "weekly" ? "7d" : "Plan"
                windows = [try value.window(id: "plan", label: label)]
            } else if plan == nil { throw CLIError.schemaMismatch }
            return .init(providerId: .grok, authState: .signedIn, planInfo: plan, windows: windows)
        }
        if text == "Usage limits are managed by your team." { return .init(providerId: .grok, authState: .signedIn) }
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

    static func sessionID(_ listing: Data) -> String? {
        for line in String(decoding: listing, as: UTF8.self).split(separator: "\n") {
            guard let field = line.split(separator: " ", maxSplits: 1).first,
                  let id = UUID(uuidString: String(field)) else { continue }
            return id.uuidString.lowercased()
        }
        return nil
    }

    static func sessionUsage(_ data: Data) throws -> UsageSnapshot {
        let response = try JSON.parse(data)
        guard let total = response.object("session")?.number("totalTokens"), total > 0,
              let updated = response.date("updatedAt") else { throw CLIError.schemaMismatch }
        return .init(providerId: .grok, authState: .signedIn,
                     windows: [.init(id: "session", label: "Session tokens", used: total)], observedAt: updated)
    }

    private static func latestSession(_ binary: String, login: AuthState) async throws -> UsageSnapshot {
        let empty = UsageSnapshot(providerId: .grok, authState: login)
        guard login == .signedIn else { return empty }
        do {
            let listing = try await CLIRunner.run(binary, ["sessions", "list", "--all", "--limit", "1"])
            guard let id = sessionID(listing) else { return empty }
            return try sessionUsage(await CLIRunner.run(binary, ["usage", id]))
        } catch {
            try Task.checkCancellation()
            return empty
        }
    }

    static func fetch(_ binary: String, legacy: String? = nil) async throws -> UsageSnapshot {
        let mode: AuthState
        do { mode = try auth(await CLIRunner.run(binary, ["models"])) }
        catch CLIError.notLoggedIn { mode = .authRequired }
        if mode.needsLogin, let legacy,
           let models = try? await CLIRunner.run(legacy, ["models"]), auth(models) == .signedIn {
            var session = try await latestSession(legacy, login: .signedIn)
            session.authState = .quotaLoginRequired
            return session
        }
        if mode.needsLogin || mode == .notASubscription { return .init(providerId: .grok, authState: mode) }
        do { return try parse(await CLIRunner.run(binary, ["usage", "--json"])) }
        catch CLIError.nonZeroExit(_, "unavailable") { return try await latestSession(binary, login: mode) }
        catch CLIError.nonZeroExit { return try parse(await CLIRunner.run(binary, ["usage"])) }
        catch CLIError.schemaMismatch {
            var fallback = try parse(await CLIRunner.run(binary, ["usage"]))
            fallback.changedSchema = true
            return fallback
        }
    }
}
