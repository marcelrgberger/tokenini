import XCTest

private actor Probe: UsageProvider {
    nonisolated let id = ProviderID.codex
    nonisolated let capabilities: ProviderCapabilities = .liveRefresh
    var calls = 0
    var failure: CLIError?
    func fail(with value: CLIError?) { failure = value }
    func detect() async -> DetectionResult { .init(binary: "probe") }
    func fetch() async throws -> UsageSnapshot {
        calls += 1
        try await Task.sleep(for: .milliseconds(50))
        if let failure { throw failure }
        return UsageSnapshot(providerId: id, authState: .signedIn)
    }
}

final class RefreshTests: XCTestCase {
    func testSingleFlightMenuAgeAndPause() async {
        let p = Probe()
        let c = RefreshCoordinator()
        async let a = c.refresh(p)
        async let b = c.refresh(p)
        _ = await (a, b)
        _ = await c.refresh(p, reason: .menu)
        _ = await c.refresh(p, reason: .file)
        for pause in [Pause.sleep, .offline, .lowPower] {
            await c.pause(pause, true)
            _ = await c.refresh(p)
            await c.pause(pause, false)
        }
        let count = await p.calls
        XCTAssertEqual(count, 1)
    }

    func testRetryAfterAndSchemaBreaker() async {
        let p = Probe()
        let c = RefreshCoordinator()
        await p.fail(with: .rateLimited(3600))
        _ = await c.refresh(p)
        _ = await c.refresh(p)
        let count = await p.calls
        XCTAssertEqual(count, 1)
        await c.reset()
        await p.fail(with: .schemaMismatch)
        let result = await c.refresh(p)
        XCTAssertEqual(result?.authState, .unsupported)
        _ = await c.refresh(p)
        let after = await p.calls
        XCTAssertEqual(after, 2)
        XCTAssertTrue((300 ... 900).contains(RefreshCoordinator.delay(minutes: 15)))
        XCTAssertGreaterThan(RefreshCoordinator.backoff(4), RefreshCoordinator.backoff(1))
    }
}
