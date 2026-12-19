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

struct ProviderIcon: View {
    let id: ProviderID

    var body: some View {
        Image(id.rawValue).renderingMode(.original).resizable().scaledToFit()
            .padding(id == .copilot ? 3 : 0)
            .background {
                if id == .copilot { RoundedRectangle(cornerRadius: 6).fill(.white) }
            }
            .frame(width: 24, height: 24).accessibilityHidden(true)
    }
}

@MainActor
enum Indicator {
    static func draw(_ preferences: Preferences, value: IndicatorValue) -> NSImage {
        let percent = value.percent
        let amount = percent.map { "\(Int($0.rounded()))%" } ?? (value.unlimited ? "∞" : "–")
        let name = value.provider?.name.replacingOccurrences(of: "GitHub Copilot", with: "Copilot")
        let full = [name, amount].compactMap { $0 }.joined(separator: " ")
        let warning = (percent ?? 0) >= Double(preferences.amber)
        let accent: NSColor = (percent ?? 0) >= Double(preferences.red) ? .systemRed : warning ? .systemOrange : .labelColor
        let width: CGFloat = switch preferences.style {
        case .icon: 18
        case .bar: 44
        case .compact: 62
        case .percent: 108
        }
        let icon = value.provider.flatMap { NSImage(named: $0.rawValue) } ?? NSApp.applicationIconImage
        let image = NSImage(size: .init(width: width, height: 18), flipped: false) { bounds in
            var frame = NSRect(x: 0, y: 0, width: 18, height: 18)
            if value.provider == .copilot {
                NSColor.white.setFill()
                NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5).fill()
                frame = frame.insetBy(dx: 2, dy: 2)
            }
            icon?.draw(in: frame)
            if preferences.style == .icon {
                if warning {
                    accent.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 12, y: 0, width: 6, height: 6)).fill()
                }
            } else if preferences.style == .bar, let percent {
                let bar = NSRect(x: 23, y: 5, width: 18, height: 8)
                accent.set()
                NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).stroke()
                NSBezierPath(rect: NSRect(x: bar.minX + 2, y: 7, width: (bar.width - 4) * percent / 100, height: 4)).fill()
            } else {
                let text = (preferences.style == .percent ? full : amount) as NSString
                let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: accent]
                let size = text.size(withAttributes: attributes)
                text.draw(at: .init(x: 22, y: bounds.midY - size.height / 2), withAttributes: attributes)
            }
            return true
        }
        image.accessibilityDescription = full
        return image
    }
}
