import Foundation

actor LocalProvider: UsageProvider {
    nonisolated let id: ProviderID
    nonisolated let capabilities: ProviderCapabilities
    private var estimate = SessionEstimate()
    private var skipRPC = false

    init(_ id: ProviderID) {
        self.id = id
        var flags: ProviderCapabilities = [.liveRefresh, .plan, .usedPercent, .resetTime]
        if id != .copilot { flags.insert(.multiWindow) }
        if [.claude, .codex, .gemini].contains(id) { flags.insert(.localFileWatch) }
        capabilities = flags
    }

    func detect() async -> DetectionResult {
        var result = DetectionResult()
        for app in id.applications {
            if ["/Applications", NSHomeDirectory() + "/Applications"].contains(where: {
                FileManager.default.fileExists(atPath: $0 + "/" + app + ".app")
            }) { result.apps.append(app) }
        }
        if id == .copilot, (try? await BinaryResolver.shared.resolve(.copilot)) != nil { result.apps.append("copilot") }
        do { result.binary = try await BinaryResolver.shared.resolve(id.tool) }
        catch CLIError.unsupportedVersion { result.foreign = true }
        catch { result.binary = nil }
        return result
    }

    func loginState(_ binary: String) async -> AuthState {
        do {
            switch id {
            case .codex: return try Codex.login(await CLIRunner.run(binary, ["login", "status"]))
            case .claude: return try Claude.parse(await CLIRunner.run(binary, ["auth", "status", "--json"])).authState
            case .copilot:
                _ = try await CLIRunner.run(binary, ["auth", "status", "--hostname", "github.com"])
                return .signedIn
            case .grok: return try Grok.auth(await CLIRunner.run(binary, ["models"]))
            case .gemini: return try await Gemini.loginState(binary)
            }
        } catch CLIError.notLoggedIn { return .authRequired }
        catch { return .unknown }
    }

    func fetch() async throws -> UsageSnapshot {
        if id == .codex { return try await codex() }
        let binary = try await BinaryResolver.shared.resolve(id.tool)
        switch id {
        case .grok:
            var legacy: String?
            if Grok.isCask(binary), let other = try? await BinaryResolver.shared.resolve(.grok, preferCask: false),
               URL(fileURLWithPath: other).resolvingSymlinksInPath().path != binary { legacy = other }
            return try await Grok.fetch(binary, legacy: legacy)
        case .claude: return try await claude(binary)
        case .copilot: return try Copilot.parse(await CLIRunner.run(binary, ["api", "--hostname", "github.com", "/copilot_internal/user"]))
        case .gemini: return try await Gemini.fetch(binary)
        case .codex: throw CLIError.unsupportedVersion
        }
    }

    private func codex() async throws -> UsageSnapshot {
        if skipRPC {
            var local = try Codex.fallback()
            local.changedSchema = true
            return local
        }
        do {
            let binary = try await BinaryResolver.shared.resolve(.codex)
            return try Codex.rpc(await CLIRunner.run(binary, ["app-server", "--stdio"], rpc: true))
        } catch CLIError.notLoggedIn { throw CLIError.notLoggedIn }
        catch CLIError.rateLimited(let wait) { throw CLIError.rateLimited(wait) }
        catch {
            try Task.checkCancellation()
            skipRPC = (error as? CLIError) == .schemaMismatch || (error as? CLIError) == .unsupportedVersion
            guard var local = try? Codex.fallback() else { throw error }
            local.changedSchema = skipRPC
            return local
        }
    }

    private func claude(_ binary: String) async throws -> UsageSnapshot {
        let auth = try await CLIRunner.run(binary, ["auth", "status", "--json"])
        let file = Locations.status
        let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let status = modified == nil ? nil : try? Data(contentsOf: file)
        var snapshot = try Claude.parse(auth, status: status, observed: modified ?? Date())
        if snapshot.authState == .signedIn, snapshot.windows.isEmpty,
           let url = Locations.latest(in: Locations.claude.appending(path: "projects")),
           let count = try? estimate.tokens(in: url), count > 0 {
            snapshot.windows = [.init(id: "local", label: "Session tokens", used: Double(count), resetPrecision: .estimated)]
            snapshot.source = .estimate
            snapshot.observedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        }
        return snapshot
    }
}
