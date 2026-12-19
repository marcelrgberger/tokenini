import XCTest

final class HookTests: XCTestCase {
    func testChainsOriginalHookAndRefusesToOverwriteLaterEdits() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = home.appending(path: ".claude")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let settings = dir.appending(path: "settings.json")
        let initial = Data(#"{"other":42,"statusLine":{"type":"command","command":"wc -c","padding":2}}"#.utf8)
        try initial.write(to: settings)
        let hook = StatusHook(home: home)
        try hook.setEnabled(true)
        let command = try XCTUnwrap(try JSON.parse(Data(contentsOf: settings)).object("statusLine")?["command"] as? String)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let data = Data(#"{"session_id":"private","rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1780000000,"other":"private"}}}"#.utf8)
        try input.fileHandleForWriting.write(contentsOf: data)
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(Int(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), data.count)
        let saved = try Data(contentsOf: home.appending(path: "Library/Application Support/Tokenini/Claude/limits.json"))
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("private"))
        try hook.setEnabled(false)
        XCTAssertEqual(try JSON.parse(Data(contentsOf: settings)) as NSDictionary, try JSON.parse(initial) as NSDictionary)
        try hook.setEnabled(true)
        try initial.write(to: settings)
        XCTAssertThrowsError(try hook.setEnabled(false))
        XCTAssertEqual(try Data(contentsOf: settings), initial)
    }
}
