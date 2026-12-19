import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Dashboard()
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.start() }
    }
}

@main
struct TokeniniApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            Popover(model: delegate.model)
        } label: {
            Image(nsImage: delegate.model.indicator).accessibilityLabel("Tokenini")
        }
        .menuBarExtraStyle(.window)
        Settings { SettingsView(model: delegate.model) }
    }
}

@MainActor
enum Indicator {
    static func draw(_ preferences: Preferences, value: IndicatorValue) -> NSImage {
        let percent = value.percent
        let amount = percent.map { "\(Int($0.rounded()))%" } ?? (value.unlimited ? "∞" : "–")
        let name = value.provider?.name.replacingOccurrences(of: "GitHub Copilot", with: "Copilot")
        let title = [name, preferences.style == .percent ? amount : nil].compactMap { $0 }.joined(separator: " ")
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let warning = (percent ?? 0) >= Double(preferences.amber)
        let color: NSColor = (percent ?? 0) >= Double(preferences.red) ? .systemRed : warning ? .systemOrange : .black
        let width: CGFloat = preferences.style == .percent ? (name == nil ? 59 : 104) : 20
        let image = NSImage(size: .init(width: width, height: 18))
        image.lockFocus()
        color.set()
        if preferences.style == .bar, let percent {
            let frame = NSRect(x: 1, y: 5, width: 18, height: 8)
            NSBezierPath(roundedRect: frame, xRadius: 2, yRadius: 2).stroke()
            NSBezierPath(rect: NSRect(x: 3, y: 7, width: 14 * percent / 100, height: 4)).fill()
        } else if let id = value.provider, let symbol = NSImage(systemSymbolName: id.symbol, accessibilityDescription: name) {
            let rect = NSRect(x: 1, y: 1, width: 16, height: 16)
            symbol.draw(in: rect)
            rect.fill(using: .sourceAtop)
        } else {
            for i in 0 ..< 3 {
                NSBezierPath(roundedRect: NSRect(x: 2 + i * 6, y: 2, width: 4, height: 6 + i * 4), xRadius: 2, yRadius: 2).fill()
            }
        }
        if preferences.style == .percent {
            (title as NSString).draw(at: .init(x: 22, y: 2), withAttributes: [.font: font, .foregroundColor: color])
        }
        image.unlockFocus()
        image.isTemplate = !warning
        image.accessibilityDescription = title
        return image
    }
}
