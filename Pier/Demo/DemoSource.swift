import Foundation

/// Made-up servers for screenshots and the README GIF, so no real project names leak.
/// Launch with `-demo YES`.
final class DemoSource {
    private struct Item {
        let pid: pid_t
        let ports: [UInt16]
        let name: String
        let exe: String
        let args: [String]
        let dir: String?
        let age: TimeInterval
        let memory: UInt64
        let cpu: Double
        var exposed = false
    }

    private let home = NSHomeDirectory()
    private var items: [Item]
    private var removed: Set<pid_t> = []
    private let start = Date()

    init() {
        let mb: UInt64 = 1_048_576
        let code = NSHomeDirectory() + "/Code"
        items = [
            Item(pid: 40101, ports: [3000], name: "node", exe: "/opt/homebrew/bin/node", args: ["next-server (v16.0.2)"], dir: code + "/storefront", age: 2 * 3600 + 840, memory: 312 * mb, cpu: 6),
            Item(pid: 40102, ports: [5173], name: "node", exe: "/opt/homebrew/bin/node", args: ["node", code + "/dashboard/node_modules/.bin/vite"], dir: code + "/dashboard", age: 18 * 60, memory: 148 * mb, cpu: 3),
            Item(pid: 40103, ports: [6006], name: "node", exe: "/opt/homebrew/bin/node", args: ["node", code + "/design-system/node_modules/.bin/storybook", "dev"], dir: code + "/design-system", age: 30 * 3600, memory: 236 * mb, cpu: 0.2),
            Item(pid: 40104, ports: [8000], name: "python3.13", exe: "/opt/homebrew/bin/python3.13", args: ["python3", "-m", "uvicorn", "main:app", "--reload"], dir: code + "/api", age: 47 * 60, memory: 96 * mb, cpu: 9, exposed: true),
            Item(pid: 40105, ports: [5432], name: "postgres", exe: "/opt/homebrew/opt/postgresql@17/bin/postgres", args: ["postgres", "-D", "/opt/homebrew/var/postgresql@17"], dir: nil, age: 3 * 86400, memory: 64 * mb, cpu: 1),
            Item(pid: 40106, ports: [6379], name: "redis-server", exe: "/opt/homebrew/bin/redis-server", args: ["redis-server", "127.0.0.1:6379"], dir: nil, age: 3 * 86400, memory: 22 * mb, cpu: 0.6),
            Item(pid: 40107, ports: [8081], name: "node", exe: "/opt/homebrew/bin/node", args: ["node", code + "/mobile/node_modules/.bin/expo", "start"], dir: code + "/mobile", age: 25 * 60, memory: 188 * mb, cpu: 12, exposed: true),
            // Apps & system
            Item(pid: 501, ports: [5000, 7000], name: "ControlCenter", exe: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", args: [], dir: nil, age: 5 * 86400, memory: 80 * mb, cpu: 0.1, exposed: true),
            Item(pid: 502, ports: [49152], name: "rapportd", exe: "/usr/libexec/rapportd", args: [], dir: nil, age: 5 * 86400, memory: 12 * mb, cpu: 0, exposed: true),
            Item(pid: 503, ports: [6463], name: "Discord", exe: "/Applications/Discord.app/Contents/MacOS/Discord", args: [], dir: nil, age: 6 * 3600, memory: 210 * mb, cpu: 0.4),
            Item(pid: 504, ports: [44950], name: "figma_agent", exe: "/Applications/Figma.app/Contents/Resources/figma_agent", args: [], dir: nil, age: 6 * 3600, memory: 18 * mb, cpu: 0),
        ]
        // The docs site starts later in the tour
        removed.insert(40108)
        items.append(Item(pid: 40108, ports: [4321], name: "node", exe: "/opt/homebrew/bin/node", args: ["node", code + "/docs/node_modules/.bin/astro", "dev"], dir: code + "/docs", age: 0, memory: 120 * mb, cpu: 14))
    }

    func remove(_ pids: [pid_t]) { removed.formUnion(pids) }
    func launch(_ pid: pid_t) { removed.remove(pid) }
    func restoreAll() {
        removed = [40108]
    }

    /// Breathing CPU values so the sparkles move.
    func cpu(for pid: pid_t) -> Double? {
        guard let item = items.first(where: { $0.pid == pid }) else { return nil }
        let t = Date().timeIntervalSince(start)
        let wobble = (sin(t * 0.9 + Double(pid % 7)) + 1) / 2
        return max(0, item.cpu * (0.6 + 0.8 * wobble))
    }

    func snapshots() -> [ProcessSnapshot] {
        let now = Date()
        return items.filter { !removed.contains($0.pid) }.map { item in
            ProcessSnapshot(
                pid: item.pid,
                ports: item.ports,
                exposed: item.exposed,
                name: item.name,
                executable: item.exe,
                arguments: item.args,
                workingDirectory: item.dir,
                startedAt: now.addingTimeInterval(-item.age),
                residentBytes: item.memory,
                cpuNanoseconds: 0
            )
        }
    }
}
