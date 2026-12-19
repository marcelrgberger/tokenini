import SwiftUI
import Network
import ServiceManagement
import Sparkle

@Observable @MainActor
final class Dashboard {
    static let supportPortalURL = URL(string: "https://support.apps.digitalfreedom.co.za")!
    private let coordinator = RefreshCoordinator()
    private let cache = SnapshotStore()
    private let monitor = FileMonitor()
    private let network = NWPathMonitor()
    private var providers = ProviderID.allCases.map(LocalProvider.init)
    private var periodic: Task<Void, Never>?
    private var resets = [ProviderID: Task<Void, Never>]()
    private var installTask: Task<Void, Never>?
    private var setupWindow: NSWindow?
    @ObservationIgnored weak var settingsWindow: NSWindow?
    private var expiry: Task<Void, Never>?
    private var rotation: Task<Void, Never>?
    private var step = 0
    private(set) var indicator = Indicator.draw(Preferences(), value: .init(provider: nil, percent: nil))
    private var online = false
    private var started = false
    private var checkedLogin = false
    private let hook = StatusHook(home: Locations.home)
    private(set) var hookEnabled = false
    private(set) var updater: SPUStandardUpdaterController?
    private(set) var snapshots: [ProviderID: UsageSnapshot] = [:] { didSet { updateIndicator() } }
    private(set) var logins = [ProviderID: AuthState]()
    private(set) var detected: [ProviderID: DetectionResult] = [:]
    private(set) var refreshing = Set<ProviderID>()
    private(set) var failed = Set<ProviderID>()
    var setup = Setup()
    var notice: String?
    var preferences = Preferences() {
        didSet {
            if oldValue.enabled != preferences.enabled || oldValue.indicatorChoice != preferences.indicatorChoice {
                restartRotation()
            }
            updateIndicator()
            if let data = try? JSONEncoder().encode(preferences) { UserDefaults.standard.set(data, forKey: "preferences") }
            if preferences.minutes != oldValue.minutes || preferences.enabled != oldValue.enabled { schedule() }
        }
    }

    private func restartRotation() {
        rotation?.cancel()
        step = 0
        guard preferences.cycles, preferences.enabled.count > 1 else { return }
        rotation = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(250)) }
                catch { break }
                guard let self else { break }
                self.step = (self.step + 1) % max(1, self.preferences.enabled.count)
                self.updateIndicator()
            }
        }
    }

    private func updateIndicator() {
        expiry?.cancel()
        let now = Date()
        indicator = Indicator.draw(preferences, value: preferences.indicator(snapshots, at: now, step: step))
        guard let next = snapshots.values.compactMap({ $0.nextReset(after: now) }).min() else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0.1, next.timeIntervalSinceNow))) }
            catch { return }
            self?.updateIndicator()
        }
    }

    func start() async {
        guard !started else { return }
        started = true
        if let data = UserDefaults.standard.data(forKey: "preferences"),
           var value = try? JSONDecoder().decode(Preferences.self, from: data) { value.normalize(); preferences = value }
        if let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty {
            updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        }
        hookEnabled = hook.enabled
        if preferences.atLogin && SMAppService.mainApp.status == .notRegistered { setLogin(true) }
        snapshots = await cache.load().filter { preferences.enabled.contains($0.key) }
        await coordinator.pause(.offline, true)
        await coordinator.pause(.lowPower, ProcessInfo.processInfo.isLowPowerModeEnabled)
        network.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.online != available else { return }
                self.online = available
                await self.setPause(.offline, !available)
            }
        }
        network.start(queue: .global(qos: .utility))
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification, .sleep, true)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification, .sleep, false)
        observe(.default, .NSProcessInfoPowerStateDidChange, .lowPower, nil)
        if !preferences.completed { showSetup() }
        else { scan(onboarding: false) }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ reason: Pause, _ value: Bool?) {
        Task { [weak self] in
            for await _ in center.notifications(named: name).map({ _ in true }) {
                await self?.setPause(reason, value ?? ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
        }
    }
    private func setPause(_ reason: Pause, _ enabled: Bool) async {
        await coordinator.pause(reason, enabled)
        if !enabled && preferences.completed && preferences.minutes > 0 {
            if reason == .sleep { try? await Task.sleep(for: .seconds(2)) }
            if online { refresh(.menu) }
        }
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            preferences.atLogin = enabled
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { notice = String(localized: "Check Login Items in System Settings.") }
    }

    func setHook(_ enabled: Bool) {
        do {
            try hook.setEnabled(enabled)
            hookEnabled = hook.enabled
            refresh(.manual, only: .claude)
        } catch { notice = String(localized: "Could not change the status line. Check Claude settings and jq.") }
    }

    func scan(onboarding: Bool) {
        if onboarding { setup.phase = .scanning }
        Task {
            await BinaryResolver.shared.reset()
            await coordinator.reset()
            providers = ProviderID.allCases.map(LocalProvider.init)
            if onboarding { logins.removeAll() }
            await withTaskGroup(of: (ProviderID, DetectionResult).self) { group in
                for provider in providers { group.addTask { (provider.id, await provider.detect()) } }
                for await (id, result) in group {
                    detected[id] = result
                    guard onboarding, let binary = result.binary, let provider = providers.first(where: { $0.id == id })
                    else { continue }
                    refreshing.insert(id)
                    Task {
                        logins[id] = await provider.loginState(binary)
                        refreshing.remove(id)
                    }
                }
            }
            if onboarding { setup.apply(detected) }
            else if preferences.minutes > 0 { refresh(.poll) }
        }
    }

    func refresh(_ reason: RefreshReason, only: ProviderID? = nil) {
        if !preferences.completed || (preferences.minutes == 0 && reason != .manual) { return }
        for provider in providers {
            let id = provider.id
            guard only == nil || id == only, !refreshing.contains(id),
                  preferences.enabled.contains(id) else { continue }
            if reason == .menu, let last = snapshots[id], Date().timeIntervalSince(last.fetchedAt) < 60 { continue }
            refreshing.insert(id)
            Task {
                defer { refreshing.remove(id) }
                let result = await coordinator.refresh(provider, reason: reason)
                guard preferences.enabled.contains(id) else { return }
                if let result {
                    snapshots[id] = result
                    failed.remove(id)
                    scheduleReset(result)
                    await saveCache()
                } else { failed.insert(id) }
                if preferences.enabled.contains(id), preferences.minutes > 0, provider.capabilities.contains(.localFileWatch) {
                    let files = await FileMonitor.targets(id)
                    monitor.observe(id, files: files, lastFetch: snapshots[id]?.fetchedAt) { [weak model = self] in model?.refresh(.file, only: id) }
                }
            }
        }
    }

    private func saveCache() async {
        do { try await cache.save(snapshots.filter { preferences.enabled.contains($0.key) }) }
        catch { notice = String(localized: "Could not save the local cache.") }
    }

    private func scheduleReset(_ snapshot: UsageSnapshot) {
        let id = snapshot.providerId
        resets[id]?.cancel()
        guard preferences.minutes > 0, preferences.enabled.contains(id),
              let date = snapshot.nextReset(after: Date()) else { return }
        resets[id] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(1, date.timeIntervalSinceNow + 3)), tolerance: .seconds(1)) }
            catch { return }
            self?.refresh(.reset, only: id)
        }
    }

    private func schedule() {
        periodic?.cancel()
        for task in resets.values { task.cancel() }
        monitor.clear()
        guard preferences.minutes > 0 else { return }
        snapshots.values.forEach(scheduleReset)
        let minutes = preferences.minutes
        periodic = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(RefreshCoordinator.delay(minutes: minutes)), tolerance: .seconds(10)) }
                catch { break }
                self?.refresh(.poll)
            }
        }
    }

    func select(_ ids: Set<ProviderID>) {
        preferences.enabled = ids
        snapshots = snapshots.filter { ids.contains($0.key) }
        if let pinned = preferences.pinned, !ids.contains(pinned) { preferences.pinned = nil }
        Task { await saveCache(); refresh(.manual) }
    }

    func showSetup() {
        if setupWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: self)))
            window.title = "Tokenini"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            setupWindow = window
        }
        if setupWindow?.isVisible != true && installTask == nil {
            setup = Setup()
            if preferences.completed { setup.restore(preferences.enabled) }
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    func finishSetup() {
        preferences.completed = true
        select(setup.selected)
        setupWindow?.close()
    }

    func install(_ id: ProviderID) {
        guard getuid() != 0, geteuid() != 0, installTask == nil else { return }
        let args = Setup.installArguments(id, alongsideExisting: detected[id]?.binary != nil)
        setup.phase = .installing(id)
        setup.progress = ["brew " + args.joined(separator: " ")]
        installTask = Task {
            defer { installTask = nil }
            do {
                let brew = try await BinaryResolver.shared.resolve(.brew)
                _ = try await CLIRunner.run(brew, args, timeout: 900) { [weak model = self] chunk in
                    guard let stage = Setup.safeProgress(chunk) else { return }
                    Task { @MainActor in
                        if model?.setup.progress.last != stage { model?.setup.progress.append(stage) }
                    }
                }
                setup.progress.append(String(localized: "Installation complete"))
                scan(onboarding: true)
            } catch CLIError.binaryNotFound { setup.phase = .homebrew }
            catch {
                setup.phase = .choosing
                setup.progress.append(Task.isCancelled ? String(localized: "Cancelled") : String(localized: "Install failed. Retry in Terminal."))
            }
        }
    }

    func cancelInstall() { installTask?.cancel() }

    func login(_ id: ProviderID) {
        guard let path = detected[id]?.binary, path.hasPrefix("/") else { return }
        do {
            let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let script = dir.appending(path: "Tokenini.command")
            let executable = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let args = id.loginArguments(for: path)
            let command = "#!/bin/zsh -f\n/bin/rm -f -- \"$0\"\n/bin/rmdir -- \"$0:h\"\nexec \(executable) \(args)\n"
            try command.write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            setup.phase = .login(id)
            checkedLogin = false
            NSWorkspace.shared.open([script], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                    configuration: .init()) { _, error in
                if error != nil { Task { @MainActor in self.setup.phase = .choosing; self.notice = String(localized: "Open Terminal to sign in.") } }
            }
        } catch { notice = String(localized: "Open Terminal to sign in.") }
    }

    func returned() {
        if case .login(let id) = setup.phase, !checkedLogin {
            checkedLogin = true
            if setupWindow?.isVisible == true { scan(onboarding: true) }
            else { refresh(.manual, only: id) }
        }
        if setup.phase == .homebrew { scan(onboarding: true) }
    }
}
