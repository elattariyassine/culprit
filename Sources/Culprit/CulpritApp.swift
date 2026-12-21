import AppKit
import SwiftUI

@main
@MainActor
enum Main {
    static let delegate = AppDelegate()
    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }
}

/// A plain status item and popover rather than SwiftUI's MenuBarExtra, which can't be opened from code
/// and whose window never shrinks with its content.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Snapshot.runIfRequested() { return }
        // Quitting any normal way must never leave an app frozen.
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.willPowerOffNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [model] _ in MainActor.assumeIsolated { model.suspend() } }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item
        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        showIcon()

        // A menu bar app shows nothing when opened, and a notch can hide its icon: show the panel the first time.
        if !UserDefaults.standard.bool(forKey: "opened") {
            UserDefaults.standard.set(true, forKey: "opened")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.openPanel() }
        }
    }

    /// Opening Culprit again from Finder or Spotlight shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.resume() }

    @objc private func toggle() { popover.isShown ? popover.performClose(nil) : openPanel() }

    private func openPanel() {
        guard let button = item?.button, !popover.isShown else { return }
        NSApp.activate()  // so a click elsewhere closes it and the keyboard works
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        Task { await model.checkIfStale() }
    }

    /// Shows the pause sign for as long as an app is paused.
    private func showIcon() {
        let paused = withObservationTracking { model.pausedApp } onChange: { [weak self] in
            Task { @MainActor in self?.showIcon() }
        }
        item?.button?.image = paused == nil ? Glyph.menuBar : NSImage(systemSymbolName: "pause.circle.fill", accessibilityDescription: nil)
        item?.button?.setAccessibilityLabel(paused.map { "Culprit: \($0) is paused" } ?? "Culprit")
        item?.button?.toolTip = paused.map { "\($0) is paused" } ?? "Culprit"
    }
}

enum Glyph {
    /// The line-up from brand/logo.svg, as a template so it follows the menu bar's tint.
    @MainActor static let menuBar: NSImage = {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="18" height="18">
          <g fill="#000"><rect x="2" y="13" width="3.4" height="8.5" rx="1.7"/><rect x="7.5" y="10" width="3.4" height="11.5" rx="1.7"/>
          <rect x="13" y="8.5" width="3.4" height="13" rx="1.7"/><circle cx="14.7" cy="4.4" r="2.3"/><rect x="18.5" y="11.5" width="3.4" height="10" rx="1.7"/></g>
        </svg>
        """
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage(systemSymbolName: "network", accessibilityDescription: nil)!
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()
}

extension Color {
    // Deeper in light mode so text keeps contrast.
    static let good = adaptive(dark: (0.35, 0.82, 0.60), light: (0.04, 0.50, 0.34))
    static let bad = adaptive(dark: (1.00, 0.50, 0.42), light: (0.80, 0.20, 0.16))

    private static func adaptive(dark: (CGFloat, CGFloat, CGFloat), light: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}
