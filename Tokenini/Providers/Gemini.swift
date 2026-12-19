import Foundation

enum Gemini {
    static func hasUsage(_ help: Data) -> Bool {
        String(decoding: help, as: UTF8.self).split(separator: "\n").contains {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("gemini usage ")
        }
    }

    static func auth(_ data: Data, accounts: Data? = nil) -> AuthState {
        guard let json = try? JSON.parse(data) else { return .unknown }
        let type = json.object("security")?.object("auth")?["selectedType"] as? String ?? json["selectedAuthType"] as? String
        switch type {
        case "vertex-ai", "gemini-api-key", "api-key": return .notASubscription
        case "oauth-personal", nil:
            guard let accounts, let state = try? JSON.parse(accounts) else { return .unknown }
            if let active = state["active"] as? String, !active.isEmpty { return .accountDetected }
            return state["active"] is NSNull ? .authRequired : .unknown
        default: return .unknown
        }
    }

    static func login() -> AuthState {
        let settings = try? Data(contentsOf: Locations.gemini.appending(path: "settings.json"))
        let accounts = try? Data(contentsOf: Locations.gemini.appending(path: "google_accounts.json"))
        return auth(settings ?? Data("{}".utf8), accounts: accounts)
    }

    static func isAntigravity(_ binary: String) -> Bool {
        URL(fileURLWithPath: binary).lastPathComponent == "agy"
    }

    static func loginState(_ binary: String) async throws -> AuthState {
        guard isAntigravity(binary) else { return login() }
        do { _ = try await CLIRunner.run(binary, ["login", "--status"]) }
        catch CLIError.nonZeroExit(1, _) { throw CLIError.notLoggedIn }
        return .signedIn
    }

    static func antigravity(_ data: Data) throws -> UsageSnapshot {
        let response = try JSON.parse(data)
        guard response["status"] as? String == "SUCCESS",
              let command = response.object("command"), command["name"] as? String == "usage",
              let groups = command.object("data")?["groups"] as? [JSON] else { throw CLIError.schemaMismatch }
        var windows = [QuotaWindow]()
        for group in groups {
            guard let buckets = group["buckets"] as? [JSON] else { continue }
            for bucket in buckets {
                guard let id = bucket["id"] as? String, id.hasPrefix("gemini-") else { continue }
                guard let remaining = bucket.number("remaining_fraction"), (0 ... 1).contains(remaining),
                      !windows.contains(where: { $0.id == id }) else { throw CLIError.schemaMismatch }
                let label: String
                switch id {
                case "gemini-5h": label = "5h"
                case "gemini-weekly": label = "7d"
                default: continue
                }
                let reset = bucket.date("reset_time").flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
                windows.append(.init(id: id, label: label, usedPercent: 100 - remaining * 100, resetsAt: reset))
            }
        }
        return .init(providerId: .gemini, authState: .signedIn, windows: windows.sorted { $0.label < $1.label })
    }

    static func fetch(_ binary: String) async throws -> UsageSnapshot {
        if isAntigravity(binary) {
            _ = try await loginState(binary)
            return try antigravity(await CLIRunner.run(binary, ["usage", "--json"]))
        }
        let mode = login()
        var snapshot = UsageSnapshot(providerId: .gemini, authState: mode)
        guard mode == .unknown || mode == .accountDetected else { return snapshot }
        let help = try await CLIRunner.run(binary, ["--help"])
        if hasUsage(help) {
            let usageHelp = try await CLIRunner.run(binary, ["usage", "--help"])
            if String(decoding: usageHelp, as: UTF8.self).contains("--json") {
                let value = try JSON.parse(await CLIRunner.run(binary, ["usage", "--json"]))
                snapshot.planInfo = PlanInfo(value["plan"] as? String)
                guard let windows = value["windows"] as? [JSON] else { throw CLIError.schemaMismatch }
                snapshot.windows = try windows.enumerated().map { index, window in
                    try window.window(id: "\(index)", label: PlanInfo(window["label"] as? String)?.name ?? "Window \(index + 1)")
                }
                snapshot.authState = .signedIn
                return snapshot
            }
        }
        let logs = Locations.gemini.appending(path: "tmp")
        if let file = Locations.latest(in: logs, extension: "log"),
           let data = try? Locations.tail(file, count: 65536),
           let event = data.split(separator: 10).reversed().first(where: { $0.range(of: Data("RESOURCE_EXHAUSTED".utf8)) != nil }),
           let obj = try? JSON.parse(Data(event)), let timestamp = obj.date("timestamp"),
           let delay = obj["retryDelay"] as? String, delay.hasSuffix("s"),
           let seconds = Double(delay.dropLast()), (0 ... 604800).contains(seconds), timestamp.addingTimeInterval(seconds) > Date() {
            snapshot.source = .estimate
            snapshot.observedAt = timestamp
            snapshot.windows = [.init(id: "retry", label: "RESOURCE_EXHAUSTED", resetsAt: timestamp.addingTimeInterval(seconds), resetPrecision: .estimated)]
        }
        return snapshot
    }
}
