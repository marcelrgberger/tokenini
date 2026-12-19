import Foundation

struct Preferences: Codable {
    enum Style: String, Codable, CaseIterable { case icon, compact, percent, bar }
    var order = ProviderID.allCases
    var enabled = Set<ProviderID>()
    var pinned: ProviderID?
    var rotate: Bool?
    var cycles: Bool { pinned == nil && rotate != false }
    var indicatorChoice: String {
        get { pinned?.rawValue ?? (cycles ? "rotate" : "highest") }
        set {
            pinned = ProviderID(rawValue: newValue)
            rotate = newValue == "rotate"
        }
    }
    var style = Style.percent
    var minutes = 10
    var amber = 80
    var red = 95
    var atLogin = false
    var completed = false

    mutating func normalize() {
        if Set(order) != Set(ProviderID.allCases) || order.count != ProviderID.allCases.count { order = ProviderID.allCases }
        if minutes != 0 && !(5 ... 15).contains(minutes) { minutes = 10 }
        red = min(100, max(2, red))
        amber = min(red - 1, max(1, amber))
    }

    func indicator(_ snapshots: [ProviderID: UsageSnapshot], at now: Date, step: Int) -> IndicatorValue {
        let active = order.filter(enabled.contains)
        func value(for provider: ProviderID) -> IndicatorValue {
            let windows = enabled.contains(provider) ? snapshots[provider]?.windows ?? [] : []
            return IndicatorValue(provider: provider, percent: windows.compactMap { $0.percent(at: now) }.max(),
                                  unlimited: windows.contains { $0.isUnlimited && !$0.expired(at: now) })
        }
        if let pinned { return value(for: pinned) }
        if cycles, !active.isEmpty { return value(for: active[step % active.count]) }
        return active.map(value).filter { $0.percent != nil }.max { ($0.percent ?? 0) < ($1.percent ?? 0) }
            ?? IndicatorValue(provider: nil, percent: nil)
    }
}

struct IndicatorValue {
    let provider: ProviderID?
    let percent: Double?
    var unlimited = false
}

struct Setup {
    enum Phase: Equatable { case welcome, scanning, choosing, installing(ProviderID), homebrew, login(ProviderID) }
    var phase = Phase.welcome
    var selected = Set<ProviderID>()
    var progress: [String] = []
    private var scanned = false
    mutating func restore(_ previous: Set<ProviderID>) {
        selected = previous
        scanned = true
    }

    mutating func apply(_ detections: [ProviderID: DetectionResult]) {
        if !scanned { selected = Set(detections.filter { $0.value.installed }.keys) }
        scanned = true
        phase = .choosing
    }

    static func installArguments(_ id: ProviderID, alongsideExisting: Bool = false) -> [String] {
        switch id {
        case .codex: ["install", "--cask", "codex"]
        case .claude: ["install", "--cask", "claude-code"]
        case .grok: ["install", "--cask"] + (alongsideExisting ? ["--no-binaries"] : []) + ["grok-build"]
        case .copilot: ["install", "gh"]
        case .gemini: ["install", "--cask", "antigravity-cli"]
        }
    }

    // Only display known stages. Raw output may contain private paths or URLs.
    static func safeProgress(_ chunk: String) -> String? {
        for phase in ["Downloading", "Fetching", "Installing", "Pouring", "Linking", "Verifying", "Finishing"] {
            if chunk.contains(phase) { return phase }
        }
        return nil
    }
}
