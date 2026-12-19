import Foundation

enum Tool: String, Sendable {
    case codex, claude, grok, gh, copilot, gemini, brew
    func matches(version: String, help: String) -> Bool {
        switch self {
        case .codex: version.hasPrefix("codex-cli ")
        case .claude: version.contains("(Claude Code)")
        case .gh: version.hasPrefix("gh version ") && version.contains("github.com/cli/cli/")
        case .grok: version.hasPrefix("grok ") && help.contains("Grok Build") && help.contains("usage")
        case .copilot: version.contains("GitHub Copilot CLI")
        case .gemini: help.contains("Gemini CLI") && help.contains("Usage: gemini")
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
    private var cache = [Tool: (String, Date)]()
    func reset() { cache.removeAll() }
    func resolve(_ tool: Tool, directories: [String] = BinaryResolver.directories) async throws -> String {
        var foreign = false
        var probeError: Error?
        for dir in directories {
            let path = dir + "/" + tool.rawValue
            guard FileManager.default.isExecutableFile(atPath: path) else { continue }
            let modified = (try? FileManager.default.attributesOfItem(atPath: URL(fileURLWithPath: path)
                    .resolvingSymlinksInPath().path)[.modificationDate]) as? Date
            if let cached = cache[tool], cached.0 == path, cached.1 == modified { return path }
            do {
                let version = try await CLIRunner.run(path, ["--version"])
                let help = tool == .grok || tool == .gemini ? try await CLIRunner.run(path, ["--help"]) : Data()
                if tool.matches(version: String(decoding: version, as: UTF8.self),
                                help: String(decoding: help, as: UTF8.self)) {
                    if let modified { cache[tool] = (path, modified) }
                    return path
                }
                foreign = true
            } catch {
                try Task.checkCancellation()
                probeError = error
            }
        }
        cache[tool] = nil
        if let probeError { throw probeError }
        throw foreign ? CLIError.unsupportedVersion : CLIError.binaryNotFound
    }
}
