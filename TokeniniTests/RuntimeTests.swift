import XCTest

final class RuntimeTests: XCTestCase {
    func testDrainsBothPipesAndCapsCapture() async throws {
        let data = try await CLIRunner.run("/bin/sh", ["-c", "dd if=/dev/zero bs=1024 count=500 >&2 2>/dev/null; dd if=/dev/zero bs=1024 count=500 2>/dev/null; echo done"], cap: 8192)
        XCTAssertEqual(data.count, 8192)
    }

    func testTimeoutKillsGrandchild() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("escaped")
        do {
            _ = try await CLIRunner.run("/bin/sh", ["-c", "(sleep 0.6; touch \"$1\") & wait", "test", marker.path], timeout: 0.2)
            XCTFail("Expected timeout")
        } catch CLIError.timeout {}
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testMissingUnlimitedAndExpiredNeverBecomePercentages() {
        let now = Date()
        XCTAssertNil(QuotaWindow(id: "a", label: "a").percent(at: now))
        XCTAssertNil(QuotaWindow(id: "b", label: "b", usedPercent: 82, resetsAt: now).percent(at: now))
        XCTAssertNil(QuotaWindow(id: "c", label: "c", usedPercent: 0, isUnlimited: true).percent(at: now))
        XCTAssertEqual(QuotaWindow(id: "d", label: "d", usedPercent: 28).remainingPercent, 72)
    }

    func testParentExitDoesNotWaitForInheritedPipe() async throws {
        let data = try await CLIRunner.run("/bin/sh", ["-c", "echo done; sleep 2 &"], timeout: 0.6)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "done\n")
    }

    func testBrokenProbeRemainsRetryable() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "grok")
        try Data("#!/bin/sh\nexit 2\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        do {
            _ = try await BinaryResolver().resolve(.grok, directories: [dir.path])
            XCTFail("Broken CLI")
        } catch CLIError.nonZeroExit {}
    }

    func testForeignAgyCannotHideWorkingGeminiOrReceiveLoginCommands() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, help) in [("agy", "Unrelated tool"), ("gemini", "Usage: gemini - Gemini CLI")] {
            let cli = dir.appending(path: name)
            try "#!/bin/sh\necho '\(help)'\n".write(to: cli, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        }
        let found = try await BinaryResolver().resolve(.gemini, directories: [dir.path])
        XCTAssertEqual(found, dir.appending(path: "gemini").path)
    }

    func testRejectsForeignGrok() {
        XCTAssertFalse(Tool.grok.matches(version: "grok 1.0.116", help: "regular expression parser"))
        XCTAssertTrue(Tool.grok.matches(version: "grok 1.0.116 (hash) [stable]", help: "Grok Build TUI\nUsage: grok [OPTIONS]\n  usage   Print your plan's usage"))
    }
}
