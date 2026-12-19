import SwiftUI

struct SetupView: View {
    @Bindable var model: Dashboard
    private var busy: Bool {
        switch model.setup.phase {
        case .scanning, .installing: true
        default: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tokenini").font(.title.bold())
                    Text("Choose your subscriptions").foregroundStyle(.secondary)
                }
                Spacer()
                if busy || !model.refreshing.isEmpty { ProgressView().controlSize(.small) }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Credentials Policy", systemImage: "lock.shield").font(.headline)
                    Text("No API keys or prompts. Tokenini never reads or refreshes OAuth tokens and never stores secrets.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Optional Claude status line for usage and reset times. Disable it in Settings.")
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.secondary)
                    LegalLinks().font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            if model.setup.phase == .welcome {
                Text("Check your existing logins. Nothing is installed without a click.").fixedSize(horizontal: false, vertical: true)
                Button("Scan Installed Tools") { model.scan(onboarding: true) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                ForEach(ProviderID.allCases) { id in
                    HStack {
                        ProviderIcon(id: id)
                        Toggle(id.name, isOn: Binding(get: { model.setup.selected.contains(id) }, set: { value in
                            if value { model.setup.selected.insert(id) } else { model.setup.selected.remove(id) }
                        })).frame(width: 124, alignment: .leading)
                        VStack(alignment: .leading) {
                            if let detection = model.detected[id] {
                                if detection.foreign { Text(id == .grok ? "Not the Grok CLI" : "Unsupported CLI version").foregroundStyle(.orange) }
                                else if let binary = detection.binary {
                                    if id == .gemini { Text(verbatim: Gemini.isAntigravity(binary) ? "Antigravity" : "Gemini CLI") }
                                    else if id == .grok { Text(verbatim: Grok.isCask(binary) ? "Grok Build" : "Grok CLI") }
                                    else { Text("Installed").foregroundStyle(.green) }
                                }
                                else { Text("CLI missing") }
                                if !detection.apps.isEmpty { Text(detection.apps.joined(separator: ", ")).font(.caption) }
                            }
                        }.frame(width: 135, alignment: .leading)
                        if let detection = model.detected[id], let binary = detection.binary {
                            if model.refreshing.contains(id) {
                                ProgressView().controlSize(.small)
                                Text("Checking…").foregroundStyle(.secondary)
                            } else {
                                let auth = model.logins[id] ?? .unknown
                                Label(auth.title, systemImage: auth == .signedIn ? "checkmark.circle.fill" : "info.circle")
                                    .foregroundStyle(auth == .signedIn ? Color.green : Color.secondary)
                                Spacer()
                                if detection.usesLegacyCLI {
                                    installButton(id, alongsideExisting: true)
                                } else if auth.needsLogin {
                                    Button("Sign in") { model.login(id) }.help(id.loginCommand(for: binary))
                                }
                            }
                        } else if model.detected[id]?.foreign == false {
                            Spacer()
                            installButton(id, alongsideExisting: false)
                        }
                    }.frame(height: 32).disabled(busy)
                }
                if !model.setup.progress.isEmpty {
                    Text(model.setup.progress.suffix(4).joined(separator: " · ")).font(.caption.monospaced()).textSelection(.enabled)
                }
                switch model.setup.phase {
                case .installing: Button("Cancel") { model.cancelInstall() }
                case .homebrew:
                    Link("Get the Homebrew .pkg", destination: URL(string: "https://github.com/Homebrew/brew/releases/latest")!)
                case .login(let id):
                    if let binary = model.detected[id]?.binary {
                        Text(id.loginCommand(for: binary)).font(.body.monospaced()).textSelection(.enabled)
                    }
                default: EmptyView()
                }
                if let notice = model.notice { Text(notice).foregroundStyle(.orange) }
                Divider()
                HStack {
                    Button("Rescan Installed Tools") { model.scan(onboarding: true) }
                    Spacer()
                    Button("Done") { model.finishSetup() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }.disabled(busy || !model.refreshing.isEmpty)
            }
        }
        .padding(24).frame(width: 680).fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.returned() }
    }

    private func installButton(_ id: ProviderID, alongsideExisting: Bool) -> some View {
        let arguments = Setup.installArguments(id, alongsideExisting: alongsideExisting)
        return Button {
            model.install(id)
        } label: {
            Text("Install")
            if id == .gemini { Text(verbatim: "Antigravity") }
            if id == .grok { Text(verbatim: "Grok Build") }
        }.help("brew " + arguments.joined(separator: " "))
    }
}

extension AuthState {
    var title: LocalizedStringKey {
        switch self {
        case .signedIn: "Signed in"
        case .accountDetected: "Account detected"
        case .authRequired: "Sign in required"
        case .quotaLoginRequired: "Sign in for limits"
        case .cliMissing: "CLI missing"
        case .unsupported: "Unsupported CLI version"
        case .notASubscription: "Not a subscription"
        case .unknown: "Login unknown"
        }
    }
}
