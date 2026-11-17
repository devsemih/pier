import AppKit
import SwiftUI

/// A borderless panel that can take key focus (for Esc and shortcuts) without activating Pier.
final class KeyPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey?(event) == true || super.performKeyEquivalent(with: event)
    }
}

/// Owns the floating panel under the menu bar icon: positioning, sizing and the open/close motion.
final class PanelController {
    let store: PortStore
    let presenter = PanelPresenter()
    private(set) var panel: KeyPanel!
    private(set) var host: NSHostingView<AnyView>!
    private var clickMonitor: Any?
    private var shrinkTask: Task<Void, Never>?
    private var heightObservation: Task<Void, Never>?
    private var closing: Task<Void, Never>?

    var isOpen: Bool { presenter.isShown }
    /// Recording only: keep the window one size so every frame matches.
    var fixedHeight: CGFloat?

    init(store: PortStore) {
        self.store = store
        build()
    }

    private var panelWidth: CGFloat { Metrics.cardWidth + Metrics.shadowMargin * 2 }

    private func build() {
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 600),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }

        let root = PanelView()
            .environment(store)
            .environment(presenter)
        let host = NSHostingView(rootView: AnyView(root))
        // A hosting view as the panel's contentView fights the window over sizing; keep it in a plain container
        host.sizingOptions = []
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container

        self.panel = panel
        self.host = host
        observeHeight()
    }

    // MARK: Open & close

    func toggle(from button: NSStatusBarButton?) {
        isOpen ? close() : open(from: button)
    }

    func open(from button: NSStatusBarButton?) {
        closing?.cancel()
        position(below: button)
        panel.orderFrontRegardless()
        panel.makeKey()
        store.isPanelVisible = true
        button?.highlight(true)
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { self.presenter.isShown = true }
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        self.button = button
    }

    private weak var button: NSStatusBarButton?

    func close() {
        guard presenter.isShown else { return }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        button?.highlight(false)
        withAnimation(.easeIn(duration: 0.14)) { presenter.isShown = false }
        store.isPanelVisible = false
        closing = Task {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            store.hoveredID = nil
            store.confirmingStopID = nil
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let command = event.modifierFlags.contains(.command)
        switch (event.keyCode, command, event.charactersIgnoringModifiers) {
        case (53, _, _):
            close(); return true
        case (_, true, "q"):
            NSApp.terminate(nil); return true
        case (_, true, "r"):
            withAnimation(.smooth(duration: 0.6)) { presenter.rescanTurns += 1 }
            store.refreshNow(); return true
        case (_, true, "w"):
            close(); return true
        default:
            return false
        }
    }

    // MARK: Geometry

    private func position(below button: NSStatusBarButton?) {
        let screen = button?.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let top: CGFloat
        let centerX: CGFloat
        if let button, let window = button.window {
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            top = frame.minY - 2
            centerX = frame.midX
        } else {
            top = visible.maxY
            centerX = visible.maxX - panelWidth / 2
        }
        let height = max(panel.frame.height, targetHeight)
        var x = centerX - panelWidth / 2
        // Keep the card (not its shadow margin) at least 8 pt from the screen edges
        x = min(max(x, visible.minX + 8 - Metrics.shadowMargin), visible.maxX - 8 - panelWidth + Metrics.shadowMargin)
        panel.setFrame(NSRect(x: x, y: top - height, width: panelWidth, height: height), display: true)
    }

    private var targetHeight: CGFloat {
        if let fixedHeight { return fixedHeight }
        let card = presenter.cardHeight > 0 ? presenter.cardHeight : 420
        return card + 6 + Metrics.shadowMargin + 10
    }

    /// Grow the window right away; shrink it only after SwiftUI's own animation has finished.
    private func observeHeight() {
        heightObservation = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await withCheckedContinuation { continuation in
                    withObservationTracking { _ = self.presenter.cardHeight } onChange: { continuation.resume() }
                }
                await MainActor.run { self.resize() }
            }
        }
    }

    private func resize() {
        let target = targetHeight
        let frame = panel.frame
        shrinkTask?.cancel()
        if target > frame.height {
            setHeight(target)
        } else if target < frame.height - 1 {
            shrinkTask = Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                setHeight(targetHeight)
            }
        }
    }

    private func setHeight(_ height: CGFloat) {
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
    }
}
