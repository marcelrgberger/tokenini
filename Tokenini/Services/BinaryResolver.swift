import Foundation

enum Tool: String, Sendable {
    case codex, claude, grok, gh, copilot, gemini, agy, brew
    func matches(version: String, help: String) -> Bool {
        switch self {
        case .codex: version.hasPrefix("codex-cli ")
        case .claude: version.contains("(Claude Code)")
        case .gh: version.hasPrefix("gh version ") && version.contains("github.com/cli/cli/")
        case .grok: version.hasPrefix("grok ") && help.contains("Grok Build") && help.contains("usage")
        case .copilot: version.contains("GitHub Copilot CLI")
        case .gemini: help.contains("Gemini CLI") && help.contains("Usage: gemini")
        case .agy:
            version.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /\d+\.\d+\.\d+/) != nil
                && help.contains("Usage of antigravity:") && help.contains("Sign in to your account")
                && help.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("usage ") }
        case .brew: version.hasPrefix("Homebrew ")
        }
    }
}

actor BinaryResolver {
    static let shared = BinaryResolver()
    static var directories: [String] {
        let home = NSHomeDirectory()
        let nvm = home + "/.nvm/versions/node"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []
        return ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.grok/bin",
                home + "/.volta/bin", home + "/.local/share/mise/shims", home + "/.nix-profile/bin",
                "/run/current-system/sw/bin", "/opt/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            + versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { nvm + "/" + $0 + "/bin" }
    }
    private var cache = [String: Date]()
    func reset() { cache.removeAll() }
    private static func grokCasks(in directories: [String]) -> [String] {
        // With an npm install already on PATH, Homebrew can install the cask without linking its binaries.
        directories.flatMap { dir -> [String] in
            guard dir == "/opt/homebrew/bin" || dir == "/usr/local/bin" else { return [] }
            let root = URL(fileURLWithPath: dir).deletingLastPathComponent().appending(path: "Caskroom/grok-build")
            let versions = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            return versions.filter { $0.wholeMatch(of: /\d+\.\d+\.\d+/) != nil }
                .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
                .flatMap { version in
                    ["aarch64", "x86_64"].map { root.appending(path: "\(version)/agent-host-\(version)-macos-\($0)").path }
                }
        }
    }

    func resolve(_ tool: Tool, directories: [String] = BinaryResolver.directories, preferCask: Bool = true) async throws -> String {
        let tools: [Tool] = tool == .gemini ? [.agy, .gemini] : [tool]
        var foreign = false
        var probeError: Error?
        for candidate in tools {
            let casks = candidate == .grok && preferCask ? Self.grokCasks(in: directories) : []
            let paths = casks + directories.map { $0 + "/" + candidate.rawValue }
            for path in paths {
                guard FileManager.default.isExecutableFile(atPath: path) else { continue }
                let modified = (try? FileManager.default.attributesOfItem(atPath: URL(fileURLWithPath: path)
                        .resolvingSymlinksInPath().path)[.modificationDate]) as? Date
                if let modified, cache[path] == modified { return path }
                do {
                    let version = try await CLIRunner.run(path, ["--version"])
                    let help = [.grok, .gemini, .agy].contains(candidate) ? try await CLIRunner.run(path, ["--help"]) : Data()
                    if candidate.matches(version: String(decoding: version, as: UTF8.self),
                                    help: String(decoding: help, as: UTF8.self)) {
                        if let modified { cache[path] = modified }
                        return path
                    }
                    foreign = true
                } catch {
                    try Task.checkCancellation()
                    probeError = error
                }
            }
        }
        if let probeError { throw probeError }
        throw foreign ? CLIError.unsupportedVersion : CLIError.binaryNotFound
    }
}
