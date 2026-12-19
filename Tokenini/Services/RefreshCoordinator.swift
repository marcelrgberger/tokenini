import Foundation

enum Pause: Sendable { case sleep, offline, lowPower }
enum RefreshReason: Sendable { case menu, poll, manual, file, reset }

actor RefreshCoordinator {
    private var active = [ProviderID: Task<UsageSnapshot, Error>]()
    private var cache = [ProviderID: UsageSnapshot]()
    private var failures = [ProviderID: Int]()
    private var retry = [ProviderID: Date]()
    private var blocked = Set<ProviderID>()
    private var pauses = Set<Pause>()
    private var generation = 0

    nonisolated static func delay(minutes: Int) -> Double {
        min(900, max(300, Double(minutes * 60) + Double.random(in: -25 ... 25)))
    }
    nonisolated static func backoff(_ failures: Int) -> Double {
        min(3600, 30 * pow(2, Double(min(7, failures - 1)))) + Double.random(in: 0 ... 15)
    }
    func pause(_ reason: Pause, _ enabled: Bool) {
        if enabled {
            pauses.insert(reason)
            cancel()
        } else { pauses.remove(reason) }
    }
    private func cancel() {
        generation += 1
        for task in active.values { task.cancel() }
        active.removeAll()
    }
    func reset() {
        cancel()
        failures.removeAll()
        blocked.removeAll()
        retry.removeAll()
        cache.removeAll()
    }

    func refresh(_ provider: any UsageProvider, reason: RefreshReason = .poll) async -> UsageSnapshot? {
        let id = provider.id
        guard pauses.isEmpty, !blocked.contains(id), retry[id] ?? .distantPast <= Date() else { return cache[id] }
        if reason == .menu || reason == .file, let last = cache[id], Date().timeIntervalSince(last.fetchedAt) < 60 { return last }
        if let existing = active[id] { return try? await existing.value }
        let current = generation
        let task = Task {
            let process = ProcessInfo.processInfo
            let activity = process.beginActivity(options: .background, reason: "Refresh quota")
            defer { process.endActivity(activity) }
            return try await provider.fetch()
        }
        active[id] = task
        let result = await task.result
        guard current == generation else { return nil }
        active[id] = nil
        switch result {
        case .success(let value):
            if value.changedSchema, id != .codex { blocked.insert(id) }
            cache[id] = value
            retry[id] = nil
            failures[id] = nil
        case .failure(let error):
            switch error as? CLIError {
            case .schemaMismatch, .unsupportedVersion:
                blocked.insert(id)
                cache[id] = UsageSnapshot(providerId: id, authState: .unsupported)
            case .notLoggedIn: cache[id] = UsageSnapshot(providerId: id, authState: .authRequired)
            case .binaryNotFound: cache[id] = UsageSnapshot(providerId: id, authState: .cliMissing)
            default:
                failures[id, default: 0] += 1
                var wait = Self.backoff(failures[id, default: 1])
                if case CLIError.rateLimited(let seconds) = error { wait = max(wait, seconds) }
                retry[id] = Date().addingTimeInterval(wait)
                await BinaryResolver.shared.reset()
                return nil
            }
        }
        return cache[id]
    }
}
