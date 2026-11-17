import AppKit
import ServiceManagement
import SwiftUI

@main
struct PierApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var store: PortStore!
    private var panel: PanelController!
    private var tour: DemoTour?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        if let appearance = defaults.string(forKey: "appearance") {
            NSApp.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)
        }

        // `-dump YES` prints what Pier sees and exits; handy for debugging the classifier
        if defaults.bool(forKey: "dump") {
            for p in PortScanner.scan() {
                let s = Classifier.server(from: p, cpu: 0)
                print("\(s.ports.map(String.init).joined(separator: ",")) \(s.section == .dev ? "DEV " : "    ") \(s.kind.label) | \(s.name) | \(s.command) | \(s.directory ?? "-") | \(Format.memory(s.memory))")
            }
            exit(0)
        }

        let demo = defaults.bool(forKey: "demo") ? DemoSource() : nil
        store = PortStore(demo: demo)
        panel = PanelController(store: store)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = StatusIcon.image(lit: 0)
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Pier")
        }
        observeCount()
        store.start()

        if demo == nil && defaults.bool(forKey: "open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.panel.open(from: self.statusItem.button) }
        }
        if let demo {
            tour = DemoTour(store: store, panel: panel, demo: demo, button: statusItem.button)
            tour?.begin(record: defaults.string(forKey: "record"), tourEnabled: defaults.bool(forKey: "tour"))
        }
    }

    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Quit Pier", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        panel.toggle(from: statusItem.button)
    }

    /// The menu bar icon lights one dot per running dev server.
    private func observeCount() {
        withObservationTracking {
            _ = store.servers.count
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                let count = self.store.servers.count
                self.statusItem.button?.image = StatusIcon.image(lit: count)
                self.statusItem.button?.setAccessibilityValue("\(count) servers running")
                self.observeCount()
            }
        }
    }
}

enum StatusIcon {
    /// A 3×3 dot grid; lit dots are running dev servers.
    static func image(lit: Int) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: true) { _ in
            let dot: CGFloat = 3.4
            let gap: CGFloat = 1.9
            let span = dot * 3 + gap * 2
            let origin = (16 - span) / 2
            for i in 0..<9 {
                let row = CGFloat(i / 3), col = CGFloat(i % 3)
                NSColor.black.withAlphaComponent(i < lit ? 1 : 0.3).setFill()
                NSBezierPath(ovalIn: NSRect(x: origin + col * (dot + gap), y: origin + row * (dot + gap), width: dot, height: dot)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Pier: launch at login failed: \(error.localizedDescription)")
        }
    }
}
