import Foundation
import os

enum CLIError: Error, Equatable {
    case binaryNotFound, notLoggedIn, timeout, nonZeroExit(Int32, String)
    case schemaMismatch, unsupportedVersion, rateLimited(TimeInterval)
}

enum CLIRunner {
    typealias Stream = @Sendable (String) -> Void
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 15,
                    cap: Int = 1_048_576, rpc: Bool = false, stream: Stream? = nil) async throws -> Data {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try execute(path, arguments, timeout, cap, rpc, stream, cancelled)
                    })
                }
            }
        } onCancel: { cancelled.withLock { $0 = true } }
    }

    private static func changeDirectory(_ actions: inout posix_spawn_file_actions_t?) -> Int32 {
        if #available(macOS 26, *) { return posix_spawn_file_actions_addchdir(&actions, NSHomeDirectory()) }
        else { return posix_spawn_file_actions_addchdir_np(&actions, NSHomeDirectory()) }
    }

    private static func execute(_ path: String, _ arguments: [String], _ timeout: TimeInterval,
                                _ cap: Int, _ rpc: Bool, _ stream: Stream?,
                                _ cancelled: OSAllocatedUnfairLock<Bool>) throws -> Data {
        if cancelled.withLock({ $0 }) { throw CancellationError() }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw CLIError.binaryNotFound }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { throw CLIError.binaryNotFound }
        defer { posix_spawnattr_destroy(&attributes) }

        let out = Pipe(), err = Pipe(), input = Pipe()
        let flags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)
        guard posix_spawnattr_setflags(&attributes, flags) == 0,
              posix_spawnattr_setpgroup(&attributes, 0) == 0,
              posix_spawn_file_actions_adddup2(&actions, out.fileHandleForWriting.fileDescriptor, 1) == 0,
              posix_spawn_file_actions_adddup2(&actions, err.fileHandleForWriting.fileDescriptor, 2) == 0,
              changeDirectory(&actions) == 0 else { throw CLIError.binaryNotFound }
        if rpc {
            guard posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, 0) == 0,
                  fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw CLIError.binaryNotFound }
        } else if posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) != 0 {
            throw CLIError.binaryNotFound
        }
        let dirs = BinaryResolver.directories
        let node = dirs.first { FileManager.default.isExecutableFile(atPath: $0 + "/node") }
        let search = ([node].compactMap { $0 } + dirs).joined(separator: ":")
        var environment = ["HOME=" + NSHomeDirectory(), "PATH=" + search, "TERM=dumb", "NO_COLOR=1",
                           "LANG=en_US.UTF-8", "USER=" + NSUserName(), "GH_PROMPT_DISABLED=1",
                           "NONINTERACTIVE=1", "HOMEBREW_NO_AUTO_UPDATE=1", "HOMEBREW_NO_ANALYTICS=1",
                           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1", "TMPDIR=" + NSTemporaryDirectory()]
        if let root = ProcessInfo.processInfo.environment["CODEX_HOME"], root.hasPrefix("/") {
            environment.append("CODEX_HOME=" + root)
        }
        let argv = ([path] + arguments).map { strdup($0) } + [nil]
        let env = environment.map { strdup($0) } + [nil]
        defer { (argv + env).forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &actions, &attributes, argv, env) == 0 else { throw CLIError.binaryNotFound }
        var status: Int32 = 0
        var reaped = false
        defer {
            if !reaped {
                if stream != nil || rpc {
                    kill(-pid, SIGTERM)
                    for _ in 0 ..< 10 {
                        if waitpid(pid, &status, WNOHANG) == pid { reaped = true; break }
                        usleep(20000)
                    }
                }
                if !reaped || kill(-pid, 0) == 0 { kill(-pid, SIGKILL) }
                while !reaped && waitpid(pid, &status, 0) == -1 && errno == EINTR {}
            }
        }
        try out.fileHandleForWriting.close()
        try err.fileHandleForWriting.close()
        try input.fileHandleForReading.close()
        let handles = [out.fileHandleForReading, err.fileHandleForReading]
        defer { handles.forEach { try? $0.close() } }
        var fds = handles.map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        var bytes = [UInt8](repeating: 0, count: 16384)
        var output = [Data(), Data()]
        var session = CodexSession()
        if rpc { try session.start(input.fileHandleForWriting) }
        var drainUntil: ContinuousClock.Instant?
        while true {
            if cancelled.withLock({ $0 }) { throw CancellationError() }
            guard ContinuousClock.now < deadline else { throw CLIError.timeout }
            let ready = poll(&fds, 2, 60)
            if ready < 0 && errno != EINTR { throw CLIError.nonZeroExit(-1, "I/O") }
            for i in fds.indices where fds[i].revents != 0 {
                let count = read(fds[i].fd, &bytes, bytes.count)
                if count < 0 && errno == EINTR { continue }
                if count <= 0 { fds[i].fd = -1; continue }
                let chunk = bytes.prefix(count)
                output[i].append(contentsOf: chunk.prefix(max(0, cap - output[i].count)))
                if rpc, i == 0, try session.receive(Data(chunk), input.fileHandleForWriting) {
                    return output[0]
                }
                if let stream { stream(String(decoding: chunk, as: UTF8.self)) }
            }
            if !reaped, waitpid(pid, &status, WNOHANG) == pid {
                reaped = true
                drainUntil = ContinuousClock.now.advanced(by: .milliseconds(150))
            }
            if reaped, fds.allSatisfy({ $0.fd == -1 }) || drainUntil.map({ ContinuousClock.now >= $0 }) == true {
                break
            }
        }
        guard status == 0 else {
            if arguments == ["auth", "status", "--json"],
               let auth = try? JSON.parse(output[0]), auth["loggedIn"] as? Bool == false { throw CLIError.notLoggedIn }
            let message = String(decoding: output[1], as: UTF8.self).lowercased()
            if ["not logged in", "not signed in", "not authenticated", "auth login", "please log in", "sign in to", "unauthorized", "http 401"]
                .contains(where: message.contains) { throw CLIError.notLoggedIn }
            if message.contains("429") || message.contains("rate limit exceeded") {
                let seconds = message.firstMatch(of: /retry-after:\s*(\d+)/).flatMap { Double($0.1) }
                throw CLIError.rateLimited(seconds ?? 60)
            }
            let reason = message.contains("can't show your plan's usage") ? "unavailable" : "command failed"
            throw CLIError.nonZeroExit(status & 127 == 0 ? status >> 8 : -(status & 127), reason)
        }
        if arguments == ["login", "status"] || arguments == ["--help"] { return output[1] + output[0] }
        return output[0]
    }
}

private struct CodexSession {
    private var pending = Data()
    mutating func start(_ input: FileHandle) throws {
        try send(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"tokenini","version":"1.0.0"}}}"#, input)
    }
    private func send(_ line: String, _ input: FileHandle) throws {
        try input.write(contentsOf: Data((line + "\n").utf8))
    }
    mutating func receive(_ chunk: Data, _ input: FileHandle) throws -> Bool {
        pending.append(chunk)
        guard pending.count <= 1_048_576 else { throw CLIError.schemaMismatch }
        while let end = pending.firstIndex(of: 10) {
            let line = pending[..<end]
            pending.removeSubrange(...end)
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            switch message["id"] as? Int {
            case 1:
                guard message["result"] != nil else { throw CLIError.unsupportedVersion }
                try send(#"{"method":"initialized","params":{}}"#, input)
                try send(#"{"method":"account/read","id":2,"params":{"refreshToken":false}}"#, input)
            case 2:
                let account = (message["result"] as? [String: Any])?["account"] as? [String: Any]
                guard account?["type"] as? String == "chatgpt" else { return true }
                try send(#"{"method":"account/rateLimits/read","id":3,"params":{}}"#, input)
            case 3: return true
            default: continue
            }
        }
        return false
    }
}
