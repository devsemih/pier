import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Scripted walkthrough used to record the README GIF:
///
///     Pier.app/Contents/MacOS/Pier -demo YES -tour YES -record /tmp/frames -appearance dark
///
/// A fake cursor moves through the panel while the app captures its own window to PNG frames.
final class DemoTour {
    private let store: PortStore
    private let panel: PanelController
    private let demo: DemoSource
    private weak var button: NSStatusBarButton?
    private var recorder: FrameRecorder?

    init(store: PortStore, panel: PanelController, demo: DemoSource, button: NSStatusBarButton?) {
        self.store = store
        self.panel = panel
        self.demo = demo
        self.button = button
    }

    private var presenter: PanelPresenter { panel.presenter }

    func begin(record directory: String?, tourEnabled: Bool) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            if let directory {
                let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                recorder = FrameRecorder(view: panel.host, directory: URL(fileURLWithPath: directory),
                                         background: dark ? NSColor(srgbRed: 0.05, green: 0.05, blue: 0.055, alpha: 1)
                                                          : NSColor(srgbRed: 0.93, green: 0.93, blue: 0.945, alpha: 1))
            }
            if tourEnabled {
                if directory != nil { panel.fixedHeight = 760 }
                panel.open(from: button)
                // Let the panel settle at its final size before the camera rolls
                presenter.isShown = false
                try? await Task.sleep(for: .seconds(0.8))
                recorder?.start()
                await play()
                recorder?.stop { NSApp.terminate(nil) }
            } else {
                panel.open(from: button)
            }
        }
    }

    private func play() async {
        await wait(0.3)
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { presenter.isShown = true }
        await wait(1.0)

        presenter.cursor = CGPoint(x: Metrics.shadowMargin + Metrics.cardWidth - 40, y: 300)
        await hover("40101", hold: 1.0)          // storefront
        await hover("40104", hold: 1.0)          // api
        await sweepBar(Array(store.servers.prefix(4).map(\.id)))

        // Stop the idle Storybook: first click asks, second click stops
        await hover("40103", hold: 0.5)
        await click("stop-40103")
        await wait(0.8)
        await click("stop-40103")
        await wait(1.1)

        // A new server docks
        demo.launch(40108)
        await store.refresh()
        await wait(0.7)
        await hover("40108", hold: 1.0)

        // Peek at apps & system
        await click("others")
        await wait(1.4)
        await click("others")
        await wait(0.6)

        await move(to: CGPoint(x: Metrics.shadowMargin + Metrics.cardWidth + 20, y: 200))
        withAnimation(.smooth(duration: 0.22)) { store.hoveredID = nil }
        await wait(0.6)
        withAnimation(.smooth(duration: 0.2)) { presenter.cursor = nil }
        withAnimation(.easeIn(duration: 0.16)) { presenter.isShown = false }
        await wait(0.6)
    }

    // MARK: Steps

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func move(to point: CGPoint) async {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.92)) { presenter.cursor = point }
        await wait(0.45)
    }

    private func center(of id: String, dx: CGFloat = 0) -> CGPoint? {
        guard let frame = presenter.frames[id] else { return nil }
        return CGPoint(x: frame.midX + dx, y: frame.midY)
    }

    private func hover(_ id: String, hold: Double) async {
        guard let point = center(of: id, dx: -40) else { return }
        await move(to: point)
        withAnimation(.smooth(duration: 0.22)) { store.hoveredID = id }
        await wait(hold)
    }

    private func click(_ id: String) async {
        guard let point = center(of: id) else { return }
        await move(to: point)
        withAnimation(.easeOut(duration: 0.08)) { presenter.cursorPressed = true }
        await wait(0.1)
        withAnimation(.easeOut(duration: 0.12)) { presenter.cursorPressed = false }
        switch id {
        case "others":
            withAnimation(.smooth(duration: 0.35)) { store.showOthers.toggle() }
        case let stop where stop.hasPrefix("stop-"):
            let pid = String(stop.dropFirst(5))
            if let server = store.servers.first(where: { $0.id == pid }) { store.requestStop(server) }
        default:
            break
        }
        await wait(0.15)
    }

    private func sweepBar(_ ids: [String]) async {
        guard let bar = presenter.frames["bar"] else { return }
        let inner = bar.width - BarAnimator.padding * 2
        let layout = BarAnimator.layout(weights: store.servers.map { Double($0.memory) }, width: inner)
        for id in ids {
            guard let index = store.servers.firstIndex(where: { $0.id == id }), index < layout.count else { continue }
            let x = bar.minX + BarAnimator.padding + layout[index].x + layout[index].w / 2
            withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { presenter.cursor = CGPoint(x: x, y: bar.midY + 8) }
            await wait(0.14)
            withAnimation(.smooth(duration: 0.22)) { store.hoveredID = id }
            await wait(0.45)
        }
    }
}

/// Captures a view to numbered PNGs at ~30 fps, composited on a solid backdrop.
final class FrameRecorder {
    private let view: NSView
    private let directory: URL
    private let background: NSColor
    private var timer: Timer?
    private var index = 0
    private var stamps: [Double] = []
    private let queue = DispatchQueue(label: "pier.recorder", qos: .userInitiated)

    init(view: NSView, directory: URL, background: NSColor) {
        self.view = view
        self.directory = directory
        self.background = background
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func start() {
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.capture() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop(then done: @escaping () -> Void) {
        timer?.invalidate()
        // ffconcat list with each frame's real duration, so the GIF plays at true speed
        var list = "ffconcat version 1.0\n"
        for (i, t) in stamps.enumerated() {
            let next = i + 1 < stamps.count ? stamps[i + 1] : t + 1 / 30
            list += "file frame_\(String(format: "%05d", i)).png\nduration \(String(format: "%.4f", next - t))\n"
        }
        try? list.write(to: directory.appendingPathComponent("frames.ffconcat"), atomically: true, encoding: .utf8)
        queue.async { DispatchQueue.main.async(execute: done) }
    }

    /// Only the card plus a little shadow, at just enough resolution for a 640 px GIF. Keeps capture fast.
    var scale: CGFloat = 1.4
    var height: CGFloat = 700

    private func capture() {
        let bounds = view.bounds
        let margin = Metrics.shadowMargin - 12
        let h = min(height, bounds.height)
        let rect = NSRect(x: margin, y: view.isFlipped ? 0 : bounds.height - h, width: bounds.width - margin * 2, height: h)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.width * scale), pixelsHigh: Int(rect.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = rect.size
        view.cacheDisplay(in: rect, to: rep)
        guard let image = rep.cgImage else { return }
        stamps.append(CACurrentMediaTime())
        let url = directory.appendingPathComponent(String(format: "frame_%05d.png", index))
        index += 1
        let backdrop = background.cgColor
        queue.async {
            let width = image.width, height = image.height
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.setFillColor(backdrop)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let composed = context.makeImage(),
                  let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(destination, composed, nil)
            CGImageDestinationFinalize(destination)
        }
    }
}
