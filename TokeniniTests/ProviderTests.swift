import XCTest

final class ProviderTests: XCTestCase {
    func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil, subdirectory: "Fixtures")))
    }
    func testCodexRPCAndRolloutKeepActualWindows() throws {
        let live = try Codex.rpc(fixture("codex-0.179.0-rpc.jsonl"))
        XCTAssertEqual(live.planInfo?.name, "plus")
        XCTAssertEqual(live.windows.map(\.label), ["7d"])
        XCTAssertEqual(live.windows.first?.remainingPercent, 77)
        let log = try Codex.rollout(fixture("codex-0.179.0-rollout.jsonl"))
        XCTAssertEqual(log.windows.first?.resetsAt, live.windows.first?.resetsAt)
        XCTAssertEqual(log.observedAt, Date(timeIntervalSince1970: 1796119200))
        XCTAssertEqual(log.source, .localLogs)
        XCTAssertThrowsError(try Codex.rpc(Data("{}".utf8)))
        XCTAssertEqual(try Codex.rpc(Data(#"{"id":2,"result":{"account":null}}"#.utf8)).authState, .authRequired)
        XCTAssertEqual(try Codex.rpc(Data(#"{"id":2,"result":{"account":{"type":"apiKey"}}}"#.utf8)).authState, .notASubscription)
    }

    func testRPCTransientErrorsDoNotBreakProtocol() {
        XCTAssertThrowsError(try Codex.rpc(Data(#"{"id":3,"error":{"code":429}}"#.utf8))) {
            XCTAssertEqual($0 as? CLIError, .rateLimited(60))
        }
        XCTAssertThrowsError(try Codex.rpc(Data(#"{"id":3,"error":{"code":-32601}}"#.utf8))) {
            XCTAssertEqual($0 as? CLIError, .unsupportedVersion)
        }
    }

    func testGrokUnavailableAndTextFallback() throws {
        for mode in ["json", "plain"] {
            let result = try Grok.parse(fixture("grok-1.0.116-\(mode).txt"))
            XCTAssertTrue(result.windows.isEmpty)
            XCTAssertEqual(result.authState, .unknown)
        }
        XCTAssertEqual(try Grok.parse(Data("Not logged in".utf8)).authState, .authRequired)
        let usage = try Grok.parse(Data("Plan: Pro\nUsed: 13.5%\nResets: 2027-01-01T00:00:00Z".utf8))
        XCTAssertEqual(usage.windows.first?.remainingPercent, 86.5)
        XCTAssertNotNil(usage.windows.first?.resetsAt)
        XCTAssertThrowsError(try Grok.parse(Data(#"{"something":"new"}"#.utf8)))
    }

    func testGrokSessionFallbackKeepsQuotaUnknown() throws {
        let listing = Data("SESSION ID                            CREATED     UPDATED     SOURCE      SUMMARY\n12345678-1234-4321-8123-123456789abc  2026-12-19  2026-12-19  stopped     Private\n".utf8)
        let id = try XCTUnwrap(Grok.sessionID(listing))
        XCTAssertEqual(id, "12345678-1234-4321-8123-123456789abc")
        XCTAssertNil(Grok.sessionID(Data("No sessions found".utf8)))
        XCTAssertNil(Grok.sessionID(Data("--debug  2026-12-19".utf8)))
        let usage = try Grok.sessionUsage(fixture("grok-1.0.116-session.json"))
        XCTAssertEqual(usage.authState, .signedIn)
        XCTAssertEqual(usage.windows.first?.used, 1210)
        XCTAssertFalse(usage.stale(at: usage.fetchedAt, interval: 600))
        XCTAssertNil(usage.windows.first?.usedPercent)
        XCTAssertNil(usage.nextReset(after: .distantPast))
        XCTAssertEqual(usage.observedAt.timeIntervalSince1970, 1797674400, accuracy: 1)
        XCTAssertThrowsError(try Grok.sessionUsage(Data(#"{"session":{"totalTokens":-1},"updatedAt":"2026-12-19T10:00:00Z"}"#.utf8)))
    }

    func testGrokSessionLookupCannotOverrideVerifiedLogin() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cli = folder.appending(path: "grok")
        let stub = """
        #!/bin/sh
        case "$1" in
          models) echo 'You are logged in with grok.com.' ;;
          usage) echo "can't show your plan's usage" >&2; exit 1 ;;
          sessions) echo 'unauthorized' >&2; exit 1 ;;
        esac
        """
        try stub.write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        let result = try await Grok.fetch(cli.path)
        XCTAssertEqual(result.authState, .signedIn)
        XCTAssertTrue(result.windows.isEmpty)
    }

    func testLoginIsIndependentOfQuota() throws {
        XCTAssertEqual(Grok.auth(try fixture("grok-1.0.116-models.txt")), .signedIn)
        XCTAssertEqual(Grok.auth(try fixture("grok-1.0.116-signed-out.txt")), .authRequired)
        XCTAssertEqual(Grok.auth(Data("No model list".utf8)), .unknown)
        let account = Data(#"{"active":"example@example.invalid"}"#.utf8)
        XCTAssertEqual(Gemini.auth(try fixture("gemini-auth.json"), accounts: account), .accountDetected)
        XCTAssertEqual(Gemini.auth(try fixture("gemini-auth.json"), accounts: Data(#"{"active":null}"#.utf8)), .authRequired)
        XCTAssertEqual(Codex.login(Data("Logged in using ChatGPT".utf8)), .signedIn)
        XCTAssertEqual(Codex.login(Data("Logged in using an API key".utf8)), .notASubscription)
        XCTAssertEqual(Codex.login(Data("Unknown status".utf8)), .unknown)
        XCTAssertFalse(AuthState.signedIn.needsLogin)
        XCTAssertFalse(AuthState.unknown.needsLogin)
        XCTAssertTrue(AuthState.authRequired.needsLogin)
    }

    func testStatusLineAndConsoleBilling() throws {
        let result = try Claude.parse(fixture("claude-2.1.345-auth.json"), status: fixture("claude-status-example.json"))
        XCTAssertEqual(result.windows.map(\.usedPercent), [25.5, 12])
        XCTAssertEqual(result.windows.last?.resetPrecision, .exact)
        let billing = Data(#"{"loggedIn":true,"authMethod":"api_key"}"#.utf8)
        XCTAssertEqual(try Claude.parse(billing).authState, .notASubscription)
    }

    func testLocalEstimateAppendAndReplacement() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("session.jsonl")
        let data = try fixture("claude-session.jsonl")
        try data.write(to: url)
        var reader = SessionEstimate()
        XCTAssertEqual(try reader.tokens(in: url), 80)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "example-1", with: "example-2").utf8))
        try handle.close()
        XCTAssertEqual(try reader.tokens(in: url), 160)
        try data.write(to: url, options: .atomic)
        XCTAssertEqual(try reader.tokens(in: url), 80)
    }

    func testCreditBillingAndLegacyUnlimited() throws {
        let credits = try Copilot.parse(fixture("gh-2.107.0.json"))
        XCTAssertEqual(credits.windows.first?.usedPercent, 25)
        XCTAssertEqual(credits.windows.first?.used, 250)
        XCTAssertEqual(credits.windows.first?.resetPrecision, .exact)
        let unlimited = try Copilot.parse(Data(#"{"copilot_plan":"business","quota_snapshots":{"premium_interactions":{"unlimited":true}}}"#.utf8))
        XCTAssertEqual(unlimited.windows.first?.isUnlimited, true)
        XCTAssertEqual(unlimited.windows.first?.resetPrecision, .derived)
        XCTAssertThrowsError(try Copilot.parse(Data(#"{"message":"changed"}"#.utf8)))
    }

    func testResetDatesUseProviderZoneAndDerivedUTCMonthBoundary() throws {
        let now = try Date("2026-12-31T23:59:58Z", strategy: .iso8601)
        let plan = try Copilot.parse(Data(#"{"copilot_plan":"business"}"#.utf8), now: now)
        let derived = try XCTUnwrap(plan.windows.first)
        XCTAssertEqual(derived.resetPrecision, .derived)
        XCTAssertEqual(derived.resetsAt, now.addingTimeInterval(2))
        XCTAssertNil(derived.percent(at: now))
        let exact = try Copilot.parse(Data(#"{"copilot_plan":"business","quota_reset_date_utc":"2027-01-01T22:00:00Z"}"#.utf8), now: now)
        XCTAssertEqual(exact.windows.first?.resetsAt, now.addingTimeInterval(79202))
        let expired = QuotaWindow(id: "5h", label: "5h", usedPercent: 99, resetsAt: now)
        let weekly = QuotaWindow(id: "7d", label: "7d", usedPercent: 40, resetsAt: now.addingTimeInterval(300))
        let snapshot = UsageSnapshot(providerId: .codex, authState: .signedIn, windows: [expired, weekly, derived])
        XCTAssertEqual(snapshot.nextReset(after: now), derived.resetsAt)
        XCTAssertNil(snapshot.nextReset(after: now.addingTimeInterval(301)))
    }

    func testGeminiNeverTreatsPromptModeAsUsageCommand() throws {
        XCTAssertFalse(Gemini.hasUsage(try fixture("gemini-0.34.0.txt")))
        XCTAssertTrue(Gemini.hasUsage(Data("  gemini usage   Show usage in JSON".utf8)))
        XCTAssertEqual(Gemini.auth(try fixture("gemini-auth.json")), .unknown)
        XCTAssertEqual(Gemini.auth(Data(#"{"security":{"auth":{"selectedType":"vertex-ai"}}}"#.utf8)), .notASubscription)
    }
}
