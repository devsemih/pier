import AppKit
import Observation
import SwiftUI

/// Keeps the list of listening servers fresh and performs the actions on them.
@Observable
final class PortStore {
    private(set) var servers: [Server] = []
    private(set) var others: [Server] = []
    /// Bumped on every scan so the menu bar icon and views can react.
    private(set) var generation = 0

    var hoveredID: Server.ID?
    var confirmingStopID: Server.ID?
    var copiedID: Server.ID?

    var showOthers: Bool = UserDefaults.standard.bool(forKey: "showOthers") {
        didSet { UserDefaults.standard.set(showOthers, forKey: "showOthers") }
    }

    /// When the panel is open we scan more often so the bar feels alive.
    var isPanelVisible = false {
        didSet { if isPanelVisible && !oldValue { refreshNow() } }
    }

    @ObservationIgnored private var cpuSamples: [pid_t: (nanos: UInt64, at: TimeInterval)] = [:]
    @ObservationIgnored private var stopping: Set<pid_t> = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored let demo: DemoSource?

    init(demo: DemoSource? = nil) {
        self.demo = demo
    }

    var hovered: Server? {
        guard let hoveredID else { return nil }
        return servers.first { $0.id == hoveredID } ?? others.first { $0.id == hoveredID }
    }

    var idle: [Server] { servers.filter(\.isIdle) }
    var totalMemory: UInt64 { servers.reduce(0) { $0 + $1.memory } }

    // MARK: Scanning

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let interval: Double = (self?.isPanelVisible ?? false) ? 1.5 : 5
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func refreshNow() {
        Task { await refresh() }
    }

    func refresh() async {
        let snapshots: [ProcessSnapshot]
        if let demo {
            snapshots = demo.snapshots()
        } else {
            snapshots = await Task.detached(priority: .utility) { PortScanner.scan() }.value
        }
        apply(snapshots)
    }

    private func apply(_ snapshots: [ProcessSnapshot]) {
        let now = ProcessInfo.processInfo.systemUptime
        var samples: [pid_t: (UInt64, TimeInterval)] = [:]
        var all: [Server] = []

        for snapshot in snapshots where !stopping.contains(snapshot.pid) {
            var cpu = 0.0
            if let previous = cpuSamples[snapshot.pid], now > previous.at, snapshot.cpuNanoseconds >= previous.nanos {
                cpu = Double(snapshot.cpuNanoseconds - previous.nanos) / 1e9 / (now - previous.at) * 100
            }
            samples[snapshot.pid] = (snapshot.cpuNanoseconds, now)
            all.append(Classifier.server(from: snapshot, cpu: demo?.cpu(for: snapshot.pid) ?? cpu))
        }
        cpuSamples = samples.mapValues { (nanos: $0.0, at: $0.1) }

        let sorted = all.sorted { $0.port < $1.port }
        let dev = sorted.filter { $0.section == .dev }
        let other = sorted.filter { $0.section == .other }

        // Only animate when the set of servers changes; metric updates should not restart transitions
        let changed = dev.map(\.id) != servers.map(\.id) || other.map(\.id) != others.map(\.id)
        if changed {
            withAnimation(.smooth(duration: 0.4)) {
                servers = dev
                others = other
            }
        } else {
            servers = dev
            others = other
        }
        if hoveredID != nil, hovered == nil { self.hoveredID = nil }
        generation += 1
    }

    // MARK: Actions

    func open(_ server: Server) {
        guard server.kind.isWeb, let url = server.url else { return copy(server) }
        NSWorkspace.shared.open(url)
    }

    func copy(_ server: Server) {
        let text = server.kind.isWeb ? (server.url?.absoluteString ?? "") : "localhost:\(server.port)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(.smooth(duration: 0.2)) { copiedID = server.id }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if copiedID == server.id { withAnimation(.smooth(duration: 0.2)) { copiedID = nil } }
        }
    }

    func copyPID(_ server: Server) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(server.pid)", forType: .string)
    }

    func reveal(_ server: Server) {
        guard let directory = server.directory else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: directory)
    }

    /// First press asks, second press stops. The ask expires on its own.
    func requestStop(_ server: Server) {
        if confirmingStopID == server.id {
            stop([server])
            return
        }
        withAnimation(.smooth(duration: 0.25)) { confirmingStopID = server.id }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if confirmingStopID == server.id { withAnimation(.smooth(duration: 0.25)) { confirmingStopID = nil } }
        }
    }

    func stop(_ targets: [Server], force: Bool = false) {
        let pids = targets.filter(\.canStop).map(\.pid)
        guard !pids.isEmpty else { return }
        stopping.formUnion(pids)
        withAnimation(.smooth(duration: 0.45)) {
            confirmingStopID = nil
            if let hoveredID, pids.contains(where: { "\($0)" == hoveredID }) { self.hoveredID = nil }
            servers.removeAll { pids.contains($0.pid) }
            others.removeAll { pids.contains($0.pid) }
        }

        if let demo {
            demo.remove(pids)
            stopping.subtract(pids)
            return
        }

        for pid in pids { kill(pid, force ? SIGKILL : SIGTERM) }
        Task {
            // Give servers a moment to shut down cleanly, then insist
            try? await Task.sleep(for: .seconds(2))
            for pid in pids where kill(pid, 0) == 0 { kill(pid, SIGKILL) }
            try? await Task.sleep(for: .milliseconds(300))
            stopping.subtract(pids)
            await refresh()
        }
    }
}
