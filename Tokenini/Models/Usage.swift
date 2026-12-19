import Foundation

enum ProviderID: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex, claude, grok, copilot, gemini
    var id: Self { self }
    var name: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .grok: "Grok"
        case .copilot: "GitHub Copilot"
        case .gemini: "Gemini"
        }
    }
    var tool: Tool {
        switch self {
        case .codex: .codex
        case .claude: .claude
        case .grok: .grok
        case .copilot: .gh
        case .gemini: .gemini
        }
    }
    func loginArguments(for binary: String) -> String {
        switch self {
        case .codex, .grok: "login"
        case .claude: ""
        case .copilot: "auth login"
        case .gemini: Gemini.isAntigravity(binary) ? "login" : ""
        }
    }

    func loginCommand(for binary: String) -> String {
        let name: String
        if self == .grok && Grok.isCask(binary) {
            let linked = ["/opt/homebrew/bin/grok", "/usr/local/bin/grok"].contains {
                URL(fileURLWithPath: $0).resolvingSymlinksInPath().path == binary
            }
            name = linked ? "grok" : binary
        } else { name = URL(fileURLWithPath: binary).lastPathComponent }
        let arguments = loginArguments(for: binary)
        return arguments.isEmpty ? name : name + " " + arguments
    }
    var applications: [String] {
        switch self {
        case .codex: ["Codex", "ChatGPT"]
        case .claude: ["Claude"]
        case .grok: ["Grok Bot"]
        case .copilot: ["GitHub Copilot"]
        case .gemini: []
        }
    }
}

enum AuthState: String, Codable, Sendable {
    case signedIn, authRequired, quotaLoginRequired, cliMissing, notASubscription, unsupported, unknown, accountDetected
    var needsLogin: Bool { self == .authRequired || self == .quotaLoginRequired }
}
enum Source: String, Codable, Sendable { case cli, undocumentedAPI, localLogs, estimate }
enum ResetPrecision: String, Codable, Sendable { case exact, derived, estimated }

struct PlanInfo: Codable, Sendable {
    let name: String
    var displayName: String {
        switch name.lowercased() {
        case "promax", "pro_max": "Pro Max"
        default: name.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    init?(_ value: String?) {
        guard let value, value.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9 +._-]{0,35}/) != nil,
              !value.contains("@"), !value.lowercased().hasPrefix("sk-"),
              !value.lowercased().hasPrefix("ghp_") else { return nil }
        name = value
    }
}

struct QuotaWindow: Identifiable, Codable, Sendable {
    let id: String
    let label: String
    var usedPercent: Double?
    var remainingPercent: Double? { usedPercent.map { 100 - $0 } }
    var used: Double?
    var limit: Double?
    var isUnlimited = false
    var resetsAt: Date?
    var resetPrecision: ResetPrecision = .exact

    func expired(at now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }
    func percent(at now: Date) -> Double? {
        guard !isUnlimited, !expired(at: now), let usedPercent, (0 ... 100).contains(usedPercent) else { return nil }
        return usedPercent
    }
}

struct UsageSnapshot: Codable, Sendable {
    let providerId: ProviderID
    var authState: AuthState
    var planInfo: PlanInfo?
    var windows: [QuotaWindow] = []
    var source: Source = .cli
    var observedAt = Date()
    var fetchedAt = Date()
    var changedSchema = false

    func nextReset(after now: Date) -> Date? {
        windows.compactMap(\.resetsAt).filter { $0 > now }.min()
    }

    var isGrokSession: Bool { providerId == .grok && windows.first?.id == "session" }

    func stale(at now: Date, interval: TimeInterval) -> Bool {
        // A session's last turn can be much older than a successful lookup.
        now.timeIntervalSince(isGrokSession ? fetchedAt : observedAt) > max(900, interval + 60)
    }
}

struct ProviderCapabilities: OptionSet, Sendable {
    let rawValue: Int
    static let plan = Self(rawValue: 1)
    static let usedPercent = Self(rawValue: 2)
    static let resetTime = Self(rawValue: 4)
    static let multiWindow = Self(rawValue: 8)
    static let liveRefresh = Self(rawValue: 16)
    static let localFileWatch = Self(rawValue: 32)
}

struct DetectionResult: Sendable {
    var binary: String?
    var apps: [String] = []
    var foreign = false
    var usesLegacyCLI: Bool {
        guard let binary else { return false }
        let name = URL(fileURLWithPath: binary).lastPathComponent
        return name == "gemini" || (name == "grok" && !Grok.isCask(binary))
    }
    var installed: Bool { binary != nil || !apps.isEmpty }
}

protocol UsageProvider: Actor {
    nonisolated var id: ProviderID { get }
    nonisolated var capabilities: ProviderCapabilities { get }
    func detect() async -> DetectionResult
    func fetch() async throws -> UsageSnapshot
}
