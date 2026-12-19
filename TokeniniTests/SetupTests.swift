import XCTest

final class SetupTests: XCTestCase {
    func testPreselectionDoesNotOverrideExplicitChoiceOnRescan() {
        var setup = Setup()
        setup.apply([.claude: .init(binary: "claude"), .codex: .init(apps: ["ChatGPT"]), .grok: .init(foreign: true)])
        XCTAssertEqual(setup.selected, [.claude, .codex])
        setup.selected = [.codex, .gemini]
        setup.apply([.claude: .init(binary: "claude"), .gemini: .init(binary: "gemini")])
        XCTAssertEqual(setup.selected, [.codex, .gemini])
        XCTAssertEqual(Setup.installArguments(.gemini), ["install", "--cask", "antigravity-cli"])
        XCTAssertEqual(Setup.installArguments(.grok), ["install", "--cask", "grok-build"])
        XCTAssertNil(Setup.safeProgress("Password: private"))
    }

    func testRotationRespectsOrderAndDoesNotCarryOverFullQuotas() {
        var settings = Preferences()
        settings.order = [.copilot, .grok, .claude, .codex, .gemini]
        settings.enabled = [.copilot, .claude, .codex]
        let snapshots: [ProviderID: UsageSnapshot] = [
            .copilot: .init(providerId: .copilot, authState: .signedIn, windows: [.init(id: "c", label: "c", usedPercent: 100)]),
            .codex: .init(providerId: .codex, authState: .signedIn, windows: [.init(id: "a", label: "a", usedPercent: 42)])]
        XCTAssertEqual(settings.indicator(snapshots, at: Date(), step: 0).percent, 100)
        let missing = settings.indicator(snapshots, at: Date(), step: 1)
        XCTAssertEqual(missing.provider, .claude)
        XCTAssertNil(missing.percent)
        XCTAssertEqual(settings.indicator(snapshots, at: Date(), step: 2).percent, 42)
        XCTAssertEqual(settings.indicator(snapshots, at: Date(), step: 3).provider, .copilot)
        settings.enabled = []
        XCTAssertNil(settings.indicator(snapshots, at: Date(), step: 2).provider)
    }

    func testIndicatorFiltersUnselectedAndExpiredWindows() {
        var settings = Preferences()
        settings.enabled = [.codex, .claude]
        let now = Date()
        let snapshots: [ProviderID: UsageSnapshot] = [
            .codex: .init(providerId: .codex, authState: .signedIn, windows: [
                .init(id: "old", label: "old", usedPercent: 99, resetsAt: now),
                .init(id: "live", label: "live", usedPercent: 23)]),
            .claude: .init(providerId: .claude, authState: .signedIn, windows: [.init(id: "b", label: "b", usedPercent: 88)]),
            .grok: .init(providerId: .grok, authState: .signedIn, windows: [.init(id: "c", label: "c", usedPercent: 90)])]
        settings.indicatorChoice = "highest"
        let highest = settings.indicator(snapshots, at: now, step: 0)
        XCTAssertEqual(highest.provider, .claude)
        XCTAssertEqual(highest.percent, 88)
        settings.pinned = .codex
        XCTAssertEqual(settings.indicator(snapshots, at: now, step: 0).percent, 23)
        settings.enabled.remove(.codex)
        XCTAssertNil(settings.indicator(snapshots, at: now, step: 0).percent)
    }
}
