import SwiftUI
import WebKit
import Sparkle

struct SettingsView: View {
    @Bindable var model: Dashboard
    @State private var build = false
    @State private var support = false
    @State private var confirmHook = false
    var body: some View {
        TabView {
            Form {
                Toggle("Launch at Login", isOn: Binding(get: { model.preferences.atLogin }, set: model.setLogin))
                Picker("Refresh", selection: $model.preferences.minutes) {
                    Text("Manual").tag(0)
                    ForEach(5 ... 15, id: \.self) { Text(verbatim: "\($0) min").tag($0) }
                }
                Picker("Menu bar", selection: $model.preferences.indicatorChoice) {
                    Text("Rotate every 5 seconds").tag("rotate")
                    Text("Highest usage").tag("highest")
                    ForEach(model.preferences.order.filter(model.preferences.enabled.contains)) { Text($0.name).tag($0.rawValue) }
                }
                Picker("Style", selection: $model.preferences.style) {
                    Text("Icon").tag(Preferences.Style.icon)
                    Text("Icon + %").tag(Preferences.Style.compact)
                    Text("Icon + name + %").tag(Preferences.Style.percent)
                    Text("Mini bar").tag(Preferences.Style.bar)
                }
                Stepper(value: $model.preferences.amber, in: 1 ... (model.preferences.red - 1)) {
                    HStack { Text("Warning"); Spacer(); Text(verbatim: "\(model.preferences.amber)%") }
                }
                Stepper(value: $model.preferences.red, in: (model.preferences.amber + 1) ... 100) {
                    HStack { Text("Critical"); Spacer(); Text(verbatim: "\(model.preferences.red)%") }
                }
                if let notice = model.notice { Text(notice).foregroundStyle(.orange) }
            }.tabItem { Label("General", systemImage: "gear") }
            Form {
                ForEach(Array(model.preferences.order.enumerated()), id: \.element) { index, id in
                    HStack {
                        ProviderIcon(id: id)
                        Toggle(id.name, isOn: Binding(get: { model.preferences.enabled.contains(id) }, set: { value in
                            var ids = model.preferences.enabled
                            if value { ids.insert(id) } else { ids.remove(id) }
                            model.select(ids)
                        }))
                        Spacer()
                        if model.detected[id]?.installed == true { Text("Detected").foregroundStyle(.secondary) }
                        Button("Move up", systemImage: "chevron.up") { model.preferences.order.swapAt(index, index - 1) }.labelStyle(.iconOnly).disabled(index == 0)
                        Button("Move down", systemImage: "chevron.down") { model.preferences.order.swapAt(index, index + 1) }.labelStyle(.iconOnly).disabled(index == model.preferences.order.count - 1)
                    }
                }
                Toggle("Claude status line", isOn: Binding(get: { model.hookEnabled }, set: { value in
                    if value { confirmHook = true } else { model.setHook(false) }
                }))
                if let notice = model.notice { Text(notice).foregroundStyle(.orange) }
                Button("Run setup again") { model.showSetup() }
            }.tabItem { Label("Providers", systemImage: "square.stack") }
            VStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).onTapGesture(count: 2) { build.toggle() }
                Text("Tokenini").font(.title.bold())
                let info = Bundle.main.infoDictionary ?? [:]
                Text(verbatim: "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? "")) · MIT")
                Text(verbatim: "© 2026 DigitalFreedom Global LLC").foregroundStyle(.secondary)
                LegalLinks()
                if build { Text(verbatim: "Build: \(info["BuildBranch"] as? String ?? "local build") \(info["BuildCommit"] as? String ?? "")") }
                HStack(spacing: 16) {
                    Link("GitHub", destination: URL(string: "https://github.com/marcelrgberger/tokenini")!)
                    Link(destination: URL(string: "https://github.com/sponsors/marcelrgberger")!) {
                        Label("GitHub Sponsors", systemImage: "heart")
                    }
                }
                UpdateButton(controller: model.updater)
                Button("Support & Feature Requests") { support = true }
            }.tabItem { Label("About", systemImage: "info.circle") }
        }
        .formStyle(.grouped).frame(width: 540, height: 460)
        .background(SettingsWindowReader(model: model))
        .statusLineConsent($confirmHook, model: model)
        .sheet(isPresented: $support) {
            VStack { SupportView(); Button("Done") { support = false }.padding() }.frame(width: 660, height: 580)
        }
    }
}

private struct UpdateButton: View {
    let controller: SPUStandardUpdaterController?
    @State private var canCheck = true
    @State private var result: ReleaseCheck?

    var body: some View {
        if let controller {
            Button("Check for Updates") { controller.checkForUpdates(nil) }
                .disabled(!canCheck)
                .onReceive(controller.updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
        } else {
            Button {
                canCheck = false
                Task {
                    let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                    result = await ReleaseCheck.latest(installed: installed)
                    canCheck = true
                }
            } label: {
                Text(canCheck ? "Check for Updates" : "Checking…")
            }
            .disabled(!canCheck)
            .alert("Check for Updates", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }),
                   presenting: result) { _ in
                Button("GitHub Releases") { NSWorkspace.shared.open(URL(string: "https://github.com/marcelrgberger/tokenini/releases")!) }
                Button("Done", role: .cancel) {}
            } message: { status in
                switch status {
                case .current: Text("Tokenini is up to date.")
                case .notFound: Text("No public release found on GitHub.")
                case .failed: Text("Could not check for updates. Please try again later.")
                case .available(let version): Text("Tokenini \(version) is available on GitHub.")
                }
            }
        }
    }
}

private struct SupportView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: Dashboard.supportPortalURL))
        return web
    }
    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if !["https", "http"].contains(url.scheme?.lowercased() ?? "") ||
                (url.host != Dashboard.supportPortalURL.host && action.navigationType == .linkActivated) {
                NSWorkspace.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

extension View {
    func statusLineConsent(_ presented: Binding<Bool>, model: Dashboard) -> some View {
        self
            .alert("Claude status line", isPresented: presented) {
                Button("Cancel", role: .cancel) {}
                Button("Enable") { model.setHook(true) }
            } message: { Text("Adds a command to ~/.claude/settings.json. It keeps your current command and saves only usage and reset times. Turn it off here to remove it.") }
    }
}

private struct SettingsWindowReader: NSViewRepresentable {
    let model: Dashboard
    func makeNSView(context: Context) -> Reader { Reader(model: model) }
    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        let model: Dashboard
        init(model: Dashboard) {
            self.model = model
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            guard let window else { return }
            model.settingsWindow = window
            DispatchQueue.main.async { window.bringToFront() }
        }
    }
}

extension NSWindow {
    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
