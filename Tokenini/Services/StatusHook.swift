import Foundation

struct StatusHook {
    let home: URL
    private var settings: URL { home.appending(path: ".claude/settings.json") }
    private var folder: URL { home.appending(path: "Library/Application Support/Tokenini/Claude") }
    private var file: URL { folder.appending(path: "limits.json") }

    // Keep the user's command in place. Only the numeric fields may leave the pipe.
    private static let prefix = #"""
    payload=$(/bin/cat)
    store="$HOME/Library/Application Support/Tokenini/Claude"
    if [ -d "$store" ]; then
      (
        umask 077
        tmp=$(/usr/bin/mktemp "$store/.limits.XXXXXXXX") || exit
        trap '/bin/rm -f "$tmp"' EXIT
        printf '%s' "$payload" | /usr/bin/jq -ce '
          .rate_limits | select(type=="object") |
          with_entries(select(.key=="five_hour" or .key=="seven_day" or .key=="spend_limit")) |
          map_values({used_percentage: (.used_percentage | numbers), resets_at: (.resets_at | numbers)}) |
          select(length > 0) | {rate_limits: .}' > "$tmp" && /bin/mv -f "$tmp" "$store/limits.json"
      ) 2>/dev/null
    fi
    """# + "\n"
    private static let chain = "printf '%s' \"$payload\" | (\n"

    private func read() throws -> Data {
        guard FileManager.default.fileExists(atPath: settings.path) else { return Data("{}".utf8) }
        guard try settings.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw CLIError.unsupportedVersion }
        return try Data(contentsOf: settings)
    }

    var enabled: Bool {
        guard let json = try? JSON.parse(read()), let command = json.object("statusLine")?["command"] as? String else { return false }
        return command.hasPrefix(Self.prefix)
    }

    func setEnabled(_ enabled: Bool) throws {
        let original = try read()
        var config = try JSON.parse(original)
        var line = config.object("statusLine")
        let command = line?["command"] as? String
        let manager = FileManager.default
        if enabled {
            guard manager.isExecutableFile(atPath: "/usr/bin/jq") else { throw CLIError.binaryNotFound }
            if command?.hasPrefix(Self.prefix) == true { return }
            if config["statusLine"] != nil {
                guard line?["type"] as? String == "command", let command else { throw CLIError.unsupportedVersion }
                line?["command"] = Self.prefix + Self.chain + command + "\n)"
            } else {
                line = ["type": "command", "command": Self.prefix + ":"]
            }
            try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            config["statusLine"] = line
        } else {
            guard let command, command.hasPrefix(Self.prefix) else { throw CLIError.unsupportedVersion }
            let tail = String(command.dropFirst(Self.prefix.count))
            if tail == ":" { config.removeValue(forKey: "statusLine") }
            else {
                guard tail.hasPrefix(Self.chain), tail.hasSuffix("\n)") else { throw CLIError.unsupportedVersion }
                line?["command"] = String(tail.dropFirst(Self.chain.count).dropLast(2))
                config["statusLine"] = line
            }
        }
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try manager.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard try read() == original else { throw CLIError.unsupportedVersion }
        let temporary = settings.deletingLastPathComponent().appending(path: ".tokenini-" + UUID().uuidString)
        let permissions = (try? manager.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int) ?? 0o600
        guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: permissions]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? manager.removeItem(at: temporary) }
        guard try read() == original else { throw CLIError.unsupportedVersion }
        if manager.fileExists(atPath: settings.path) {
            _ = try manager.replaceItemAt(settings, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: settings)
        }
        if !enabled && manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
    }
}
