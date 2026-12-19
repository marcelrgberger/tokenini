import Foundation

@MainActor
final class FileMonitor {
    private var watches: [ProviderID: [DispatchSourceFileSystemObject]] = [:]
    private var pending: [ProviderID: Task<Void, Never>] = [:]

    func clear() {
        for watch in watches.values.joined() { watch.cancel() }
        for task in pending.values { task.cancel() }
        watches.removeAll()
        pending.removeAll()
    }

    func observe(_ id: ProviderID, files: [URL], lastFetch: Date?, changed: @escaping @MainActor () -> Void) {
        watches[id]?.forEach { $0.cancel() }
        watches[id] = files.compactMap { file in
            let fd = open(file.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { return nil }
            let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                                  eventMask: [.write, .rename, .delete], queue: .main)
            watch.setCancelHandler { close(fd) }
            watch.setEventHandler { [weak self] in
                guard let self else { return }
                self.pending[id]?.cancel()
                self.pending[id] = Task {
                    let delay = max(3, 60 + (lastFetch?.timeIntervalSinceNow ?? -60))
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    changed()
                }
            }
            watch.resume()
            return watch
        }
    }

    nonisolated static func targets(_ id: ProviderID) async -> [URL] {
        switch id {
        case .codex:
            var files = [Locations.sessions]
            if let file = Locations.latest(in: Locations.sessions, prefix: "rollout-") {
                files += [file, file.deletingLastPathComponent()]
            }
            return files
        case .claude:
            var files = [Locations.claude]
            if let file = Locations.latest(in: Locations.claude.appending(path: "projects")) { files += [file, file.deletingLastPathComponent()] }
            files.append(Locations.status.deletingLastPathComponent())
            return files
        case .gemini: return [Locations.gemini]
        default: return []
        }
    }
}

actor SnapshotStore {
    private let file = Locations.support.appending(path: "snapshots.json")
    func load() -> [ProviderID: UsageSnapshot] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([ProviderID: UsageSnapshot].self, from: data)) ?? [:]
    }
    func save(_ values: [ProviderID: UsageSnapshot]) throws {
        try FileManager.default.createDirectory(at: Locations.support, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(values)
        if (try? Data(contentsOf: file)) != data { try data.write(to: file, options: .atomic) }
    }
}
