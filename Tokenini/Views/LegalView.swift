import SwiftUI
import WebKit

struct LegalLinks: View {
    @State private var document: Document?

    private enum Document: Int, Identifiable {
        case imprint, privacy, licenses
        var id: Int { rawValue }
    }

    var body: some View {
        HStack(spacing: 14) {
            Button("Imprint") { document = .imprint }
            Button("Privacy & terms") { document = .privacy }
            Button("Open Source Licenses") { document = .licenses }
        }
        .buttonStyle(.link)
        .sheet(item: $document) { selection in
            if selection == .licenses {
                LicenseView()
            } else {
                VStack(spacing: 14) {
                    if selection == .imprint {
                        ImprintView()
                    } else {
                        PrivacyView()
                    }
                    Divider()
                    HStack {
                        Text(verbatim: selection == .imprint ? "Impressum 1.5.2 · 2026-11-30" : "Tokenini 1.0.0 · 2026-12-19")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Done") { document = nil }.keyboardShortcut(.defaultAction)
                    }.padding(.horizontal, 20)
                }.padding(.bottom, 16).frame(width: 640, height: 550)
            }
        }
    }
}

private struct ImprintView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        guard let url = Bundle.main.url(forResource: "Imprint", withExtension: "html"),
              let body = try? String(contentsOf: url, encoding: .utf8) else {
            web.loadHTMLString("<a href='https://digitalfreedom.co.za/imprint/'>DigitalFreedom Global LLC · Impressum</a>", baseURL: nil)
            return web
        }
        web.loadHTMLString("""
        <!doctype html><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <style>
        body { font: 14px/1.5 -apple-system, sans-serif; margin: 24px; overflow-wrap: anywhere }
        h1 { font-size: 24px } h2 { font-size: 18px; margin-top: 24px } h3 { font-size: 15px }
        a { color: -apple-system-blue }
        </style>
        \(body)
        """, baseURL: nil)
        return web
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if url.absoluteString == "about:blank" { return .allow }
            if action.navigationType == .linkActivated, ["https", "mailto"].contains(url.scheme) {
                NSWorkspace.shared.open(url)
            }
            return .cancel
        }
    }
}

private struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Privacy & terms").font(.title.bold())
                Text(verbatim: "DigitalFreedom Global LLC\n30 N Gould St #71930\nSheridan, WY 82801\nUnited States")
                Text("Tokenini checks existing CLI logins and reads local usage records. It saves preferences and the latest usage on this Mac. The optional Claude status line saves limits and reset times. Turn it off under Providers to remove it.")
                Text("CLIs can contact their providers. Updates, source code and sponsorship use GitHub. Support opens the publisher’s portal. Tokenini sends no prompts and has no analytics or account of its own.")
                Text(verbatim: "~/Library/Application Support/Tokenini").font(.callout.monospaced())
                Text("Contact us for access, correction, deletion, restriction, portability, objections or withdrawal of consent. You can also complain to a supervisory authority. A person handles requests through any channel.")
                Link("data-protection@digitalfreedom.co.za", destination: URL(string: "mailto:data-protection@digitalfreedom.co.za")!)
                Link("https://data-protection.digitalfreedom.co.za", destination: URL(string: "https://data-protection.digitalfreedom.co.za")!)
                Text(verbatim: "Privacy 2.8.0").font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("License").font(.headline)
                Text("Tokenini is free. The MIT license governs its code. Third-party licenses and mandatory consumer rights remain in force. Provider names and logos belong to their owners and imply no endorsement. Sponsorship is optional.")
                Text(verbatim: "MIT · EULA 1.4.2 · Terms 2.3.2 · Framework 1.3.1 · Trademarks 1.0.2").font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Support & Feature Requests").font(.headline)
                Text("Each released version receives necessary security and conformity updates for at least five years from release.")
                Link("https://support.apps.digitalfreedom.co.za", destination: Dashboard.supportPortalURL)
                Link("security@digitalfreedom.co.za", destination: URL(string: "mailto:security@digitalfreedom.co.za")!)
                Link("https://security.digitalfreedom.co.za", destination: URL(string: "https://security.digitalfreedom.co.za")!)
                Text(verbatim: "Support 2.1.0").font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(24)
        }
    }
}
