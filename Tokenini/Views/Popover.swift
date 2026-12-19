import SwiftUI

struct Popover: View {
    let model: Dashboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings
    @State private var expanded = Set<ProviderID>()
    @State private var confirmHook = false

    private var ids: [ProviderID] { model.preferences.order.filter(model.preferences.enabled.contains) }
    private var allOpen: Bool { model.preferences.enabled.isSubset(of: expanded) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tokenini").font(.headline)
                    if let date = model.snapshots.values.map(\.fetchedAt).max() {
                        HStack(spacing: 4) { Text("Updated"); Text(date, style: .time) }
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                ZStack {
                    if model.refreshing.isEmpty {
                        Button("Refresh", systemImage: "arrow.clockwise") { model.refresh(.manual) }
                    } else { ProgressView().controlSize(.small) }
                }
                .frame(width: 18, height: 18)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: model.refreshing.isEmpty)
                Button("Settings", systemImage: "gearshape") {
                    DispatchQueue.main.async {
                        if let window = model.settingsWindow { window.bringToFront() }
                        else { openSettings() }
                    }
                }.keyboardShortcut(",")
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 11)
            Divider()
            if !model.preferences.completed || ids.isEmpty {
                ContentUnavailableView {
                    Label("Choose your subscriptions", systemImage: "chart.bar")
                } actions: {
                    Button("Rescan Installed Tools") { model.showSetup() }
                }.frame(height: 180)
            } else {
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(ids) { id in
                            UsageCard(id: id, model: model, expanded: Binding(
                                get: { expanded.contains(id) },
                                set: { value in
                                    if value { expanded.insert(id) } else { expanded.remove(id) }
                                }
                            )) { confirmHook = true }
                        }
                    }.padding(10)
                }.frame(maxHeight: max(180, min(595, (NSScreen.main?.visibleFrame.height ?? 800) - 145)))
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                HStack {
                    Label(model.preferences.cycles ? "Rotate every 5 seconds" : "Menu bar", systemImage: "menubar.rectangle")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { expanded = allOpen ? [] : model.preferences.enabled }
                    } label: {
                        Label {
                            Text(allOpen ? "Collapse all" : "Expand all")
                        } icon: {
                            Image(systemName: "chevron.down").rotationEffect(.degrees(allOpen ? 180 : 0))
                        }
                    }.buttonStyle(.borderless)
                }.font(.caption).padding(.horizontal, 16).padding(.vertical, 9)
            }
            if let notice = model.notice { Text(notice).font(.caption).foregroundStyle(.orange).padding(8) }
        }.frame(width: 410).background(.regularMaterial)
            .onAppear { model.returned(); model.refresh(.menu) }
            .statusLineConsent($confirmHook, model: model)
    }
}

private struct UsageCard: View {
    let id: ProviderID
    let model: Dashboard
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barsVisible = false
    var requestHook: () -> Void
    private var snapshot: UsageSnapshot? { model.snapshots[id] }
    private var tint: Color {
        switch id {
        case .codex: .blue
        case .claude: .orange
        case .grok: .primary
        case .copilot: .purple
        case .gemini: .indigo
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 7) {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { expanded.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 7) {
                            ProviderIcon(id: id)
                            Text(id.name).font(.headline)
                            if let plan = snapshot?.planInfo { Text(plan.displayName).badgeStyle() }
                            Spacer(minLength: 2)
                            if let login = snapshot?.authState ?? model.logins[id] {
                                HStack(spacing: 4) {
                                    Circle().fill(login == .signedIn ? Color.green : login.needsLogin ? .orange : .secondary)
                                        .frame(width: 6, height: 6)
                                    Text(login.title).foregroundStyle(.secondary)
                                }.font(.caption).fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(model.refreshing.contains(id) ? "Checking…" : "Login unknown").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        if let s = snapshot {
                            if model.failed.contains(id) || s.stale(at: now, interval: Double(model.preferences.minutes * 60)) {
                                HStack { Text("Stale"); Text(s.observedAt, style: .relative) }.foregroundStyle(.orange).font(.caption)
                            }
                            if s.changedSchema { Text("Unsupported CLI version").foregroundStyle(.orange) }
                            if s.windows.isEmpty {
                                if [.signedIn, .accountDetected, .unknown].contains(s.authState) {
                                    HStack {
                                        Text("Quota unavailable")
                                        Spacer()
                                        Text("No reset time")
                                    }.foregroundStyle(.secondary).font(.caption)
                                }
                            } else {
                                ForEach(s.windows) { quota in
                                    quotaView(quota, now: now)
                                }
                            }
                        } else { Text("Quota unavailable").foregroundStyle(.secondary) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if let detection = model.detected[id], let s = snapshot {
                    accessHelp(s, detection: detection)
                }
                if expanded {
                    VStack(alignment: .leading, spacing: 7) {
                        Divider()
                        if let s = snapshot { details(s, now: now) }
                        if let detection = model.detected[id] {
                            if let binary = detection.binary {
                                LabeledContent("CLI") { Text(verbatim: (binary as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle) }
                            }
                            if !detection.apps.isEmpty { LabeledContent("Detected", value: detection.apps.joined(separator: ", ")) }
                        }
                        HStack {
                            if id == .claude {
                                if model.hookEnabled { Text("Claude status line").foregroundStyle(.secondary) }
                                else { Button("Enable Claude limits", action: requestHook) }
                            }
                            Spacer()
                            Button("Refresh", systemImage: "arrow.clockwise") { model.refresh(.manual, only: id) }
                                .disabled(model.refreshing.contains(id))
                        }.controlSize(.small)
                    }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
                }
            }
            .font(.callout)
            .onAppear { barsVisible = true }
            .onDisappear { barsVisible = false }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(.background.opacity(0.78), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(expanded ? tint.opacity(0.35) : Color.secondary.opacity(0.14)))
        }
    }

    @ViewBuilder private func accessHelp(_ snapshot: UsageSnapshot, detection: DetectionResult) -> some View {
        let empty = snapshot.windows.isEmpty || snapshot.isGrokSession
        if detection.foreign || snapshot.authState == .unsupported {
            if id == .gemini || id == .grok {
                let cask = id == .gemini ? "antigravity-cli" : "grok-build"
                Text(verbatim: "brew upgrade --cask " + cask).font(.caption.monospaced()).textSelection(.enabled)
            }
        } else if snapshot.authState == .cliMissing || (detection.usesLegacyCLI && empty && snapshot.authState != .notASubscription) {
            let args = Setup.installArguments(id, alongsideExisting: detection.binary != nil)
            HStack {
                Text(verbatim: "brew " + args.joined(separator: " ")).font(.caption.monospaced()).textSelection(.enabled)
                Spacer()
                Button("Run setup again") { model.showSetup(); model.scan(onboarding: true) }
            }.controlSize(.small)
        } else if snapshot.authState.needsLogin, let binary = detection.binary {
            let command = id.loginCommand(for: binary)
            HStack {
                if command.hasPrefix("/") { Text(verbatim: "Grok Build") }
                else { Text(verbatim: command).font(.callout.monospaced()).textSelection(.enabled) }
                Spacer()
                Button("Sign in") { model.login(id) }.help(command)
            }.controlSize(.small)
            if expanded && command.hasPrefix("/") {
                Text(verbatim: command).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private func quotaView(_ quota: QuotaWindow, now: Date) -> some View {
        if quota.expired(at: now) {
            HStack { Text(LocalizedStringKey(quota.label)); Spacer(); Text("Window reset, refreshing…").foregroundStyle(.orange) }
        } else if quota.isUnlimited {
            HStack { Text(LocalizedStringKey(quota.label)); Spacer(); Text("∞").font(.title2) }
        } else if let value = quota.percent(at: now) {
            let color: Color = value >= Double(model.preferences.red) ? .red : value >= Double(model.preferences.amber) ? .orange : .accentColor
            HStack(spacing: 5) {
                Text(LocalizedStringKey(quota.label)).foregroundStyle(.secondary)
                Spacer()
                Text(value / 100, format: .percent.precision(.fractionLength(0 ... 1))).bold()
                    .contentTransition(reduceMotion ? .identity : .numericText(value: value))
                Text("used")
                Text("·").foregroundStyle(.tertiary)
                Text((100 - value) / 100, format: .percent.precision(.fractionLength(0 ... 1)))
                    .contentTransition(reduceMotion ? .identity : .numericText(value: 100 - value))
                Text("left")
            }
            .monospacedDigit()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: value)
            ProgressView(value: value, total: 100)
                .progressViewStyle(QuotaBar(color: color, visible: barsVisible || reduceMotion))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: barsVisible)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: value)
        } else if let count = quota.used {
            HStack {
                Text(LocalizedStringKey(quota.label))
                Text(count, format: .number.notation(.compactName).precision(.significantDigits(1 ... 3))).bold()
                Spacer()
                if snapshot?.source == .estimate { Text("Local Estimate").badgeStyle() }
                if snapshot?.isGrokSession == true { Text(verbatim: "Grok → /usage").foregroundStyle(.secondary) }
                else if quota.resetsAt == nil { Text("No reset time").foregroundStyle(.secondary) }
            }.font(.caption)
        } else { Text("Quota unavailable").foregroundStyle(.secondary) }
        if !quota.expired(at: now), let reset = quota.resetsAt {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                Text("Reset")
                Text(reset.formatted(.dateTime.day().month(.abbreviated).hour().minute())).fontWeight(.medium)
                if quota.resetPrecision != .exact { Text(quota.resetPrecision == .derived ? "Derived" : "Estimated").badgeStyle() }
                Spacer(minLength: 1)
                Text(Duration.seconds(reset.timeIntervalSince(now)).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 3)))
            }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    @ViewBuilder private func details(_ s: UsageSnapshot, now: Date) -> some View {
        Group {
            LabeledContent("Source") { Text(s.source.title) }
            LabeledContent("Observed") { Text(s.observedAt.formatted(date: .abbreviated, time: .standard)) }
            LabeledContent("Updated") { Text(s.fetchedAt.formatted(date: .abbreviated, time: .standard)) }
            ForEach(s.windows) { quota in
                if !quota.expired(at: now), !quota.isUnlimited, let used = quota.used {
                    LabeledContent(LocalizedStringKey(quota.label)) {
                        Text(used, format: .number.precision(.fractionLength(0 ... 2)))
                        if let limit = quota.limit { Text("/"); Text(limit, format: .number) }
                    }
                }
                if let date = quota.resetsAt, !quota.expired(at: now) {
                    LabeledContent("Reset") {
                        Text(date.formatted(.dateTime.year().month().day().hour().minute().second().timeZone()))
                    }
                }
            }
            if id == .grok, s.authState == .signedIn, s.windows.isEmpty || s.isGrokSession {
                LabeledContent("Quota unavailable") { Text(verbatim: "Grok → /usage").textSelection(.enabled) }
            }
        }.font(.caption).monospacedDigit()
    }
}

private struct QuotaBar: ProgressViewStyle {
    let color: Color
    let visible: Bool

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geometry in
            Capsule().fill(.quaternary)
                .overlay(alignment: .leading) {
                    if let fraction = configuration.fractionCompleted {
                        Capsule().fill(color)
                            .frame(width: visible ? geometry.size.width * fraction : 0)
                    }
                }
        }
        .frame(height: 6)
    }
}

private extension Source {
    var title: LocalizedStringKey {
        switch self {
        case .cli: "CLI"
        case .undocumentedAPI: "Internal API"
        case .localLogs: "Local logs"
        case .estimate: "Local Estimate"
        }
    }
}

private extension Text {
    func badgeStyle() -> some View {
        font(.caption.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }
}
