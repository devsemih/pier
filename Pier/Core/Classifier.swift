import Foundation

/// Turns a raw process into something a person recognizes: "storefront · Next.js" instead of "node 48211".
nonisolated enum Classifier {
    static func server(from p: ProcessSnapshot, cpu: Double) -> Server {
        let kind = kind(of: p)
        let section: Server.Section = (kind == .app || kind == .system) ? .other : .dev
        return Server(
            pid: p.pid,
            ports: p.ports,
            name: displayName(of: p, kind: kind),
            kind: kind,
            section: section,
            command: command(of: p, kind: kind),
            directory: section == .dev ? projectRoot(from: p.workingDirectory) : nil,
            startedAt: p.startedAt,
            memory: p.residentBytes,
            cpu: cpu,
            exposed: p.exposed,
            bundlePath: section == .other ? bundlePath(of: p.executable) : nil
        )
    }

    // MARK: Kind

    static func kind(of p: ProcessSnapshot) -> Kind {
        let exe = (p.executable as NSString).lastPathComponent.lowercased()
        let name = p.name.lowercased()
        let args = p.arguments.joined(separator: " ").lowercased()
        let path = p.executable

        // Containers first: their forwarded ports belong to the Docker/OrbStack backend
        if exe.hasPrefix("com.docker") || exe == "vpnkit-bridge" || path.contains("OrbStack") || exe == "limactl" {
            return .docker
        }
        if path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") || path.hasPrefix("/usr/sbin/")
            || path.hasPrefix("/sbin/") || path.hasPrefix("/Library/Apple/") {
            return .system
        }

        // Databases and services
        if exe.hasPrefix("postgres") || name == "postgres" { return .postgres }
        if exe.hasPrefix("mysqld") || exe.hasPrefix("mariadbd") { return .mysql }
        if exe == "mongod" { return .mongo }
        if exe.hasPrefix("redis-server") || exe == "valkey-server" { return .redis }
        if exe == "ollama" || path.contains("Ollama.app") { return .ollama }

        // JavaScript tooling, recognized by what they run
        let jsRuntimes: Set<String> = ["node", "bun", "deno"]
        if jsRuntimes.contains(exe) || args.contains("node_modules") {
            if args.contains("next-server") || args.contains("next dev") || args.contains("/next/") || args.contains("next start") { return .next }
            if args.contains("storybook") { return .storybook }
            if args.contains("remotion") { return .remotion }
            if args.contains("astro") { return .astro }
            if args.contains("nuxt") || args.contains("nuxi") { return .nuxt }
            if args.contains("remix") || args.contains("react-router") { return .remix }
            if args.contains("expo") || args.contains("metro") { return .expo }
            if args.contains("wrangler") || args.contains("workerd") { return .wrangler }
            if args.contains("vite") || args.contains("vitest") { return .vite }
            if args.contains("webpack") { return .webpack }
            if exe == "bun" { return .bun }
            if exe == "deno" { return .deno }
            return .node
        }
        if exe == "workerd" { return .wrangler }

        // Python
        if exe.hasPrefix("python") || args.contains("python") {
            if args.contains("uvicorn") || args.contains("fastapi") || args.contains("hypercorn") { return .fastAPI }
            if args.contains("manage.py") || args.contains("django") { return .django }
            if args.contains("flask") { return .flask }
            if args.contains("jupyter") { return .jupyter }
            return .python
        }
        if exe == "uvicorn" || exe == "fastapi" { return .fastAPI }

        if args.contains("rails") || args.contains("puma") { return .rails }
        if exe.hasPrefix("ruby") { return .ruby }
        if exe.hasPrefix("php") || exe == "frankenphp" { return .php }
        if exe == "java" { return .java }

        if path.contains(".app/Contents/") { return .app }
        if p.workingDirectory.map(isUnderHome) == true { return .server }
        return .app
    }

    // MARK: Names

    static func displayName(of p: ProcessSnapshot, kind: Kind) -> String {
        switch kind {
        case .system:
            return systemNames[p.name] ?? p.name
        case .app:
            return appName(from: p.executable) ?? p.name
        case .postgres, .mysql, .mongo, .redis, .docker, .ollama:
            return kind.label
        case .server:
            // Unknown tools are best known by their own name ("adb"), not the folder they started in
            return p.name
        default:
            if let root = projectRoot(from: p.workingDirectory) {
                return (root as NSString).lastPathComponent
            }
            return kind.label
        }
    }

    private static let systemNames = [
        "ControlCenter": "AirPlay",
        "rapportd": "Rapport",
        "sharingd": "Sharing",
        "remoted": "Remote Pairing",
        "identityservicesd": "Identity Services",
        "launchd": "launchd",
    ]

    /// The outermost .app, so helpers resolve to "Figma", not "Figma Helper".
    static func bundlePath(of executable: String) -> String? {
        guard let range = executable.range(of: ".app/") else { return nil }
        return String(executable[..<range.lowerBound]) + ".app"
    }

    private static func appName(from executable: String) -> String? {
        guard let bundlePath = bundlePath(of: executable) else { return nil }
        if let bundle = Bundle(path: bundlePath),
           let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String {
            return name
        }
        return ((bundlePath as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    static func command(of p: ProcessSnapshot, kind: Kind) -> String {
        let interesting = p.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        // Prefer the script name over the full node_modules path
        let pieces = interesting.prefix(3).map { arg -> String in
            if arg.contains("/") { return (arg as NSString).lastPathComponent }
            return arg
        }
        if kind == .next, let first = p.arguments.first, first.hasPrefix("next-server") { return first }
        let base = (p.arguments.first.map { ($0 as NSString).lastPathComponent }) ?? p.name
        return ([base] + pieces).joined(separator: " ")
    }

    // MARK: Project

    private static let markers = ["package.json", "pyproject.toml", "requirements.txt", "Gemfile", "go.mod", "Cargo.toml", "composer.json", "manage.py", ".git"]

    /// Walks up from the working directory to the folder that looks like a project.
    static func projectRoot(from directory: String?) -> String? {
        guard let directory, isUnderHome(directory) else { return nil }
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var current = directory
        var best: String?
        while current.count > home.count {
            if markers.contains(where: { fm.fileExists(atPath: (current as NSString).appendingPathComponent($0)) }) {
                best = current
                // A monorepo package inside a git repo: keep the nearest package
                break
            }
            current = (current as NSString).deletingLastPathComponent
        }
        return best ?? directory
    }

    private static func isUnderHome(_ path: String) -> Bool {
        let home = NSHomeDirectory()
        return path.hasPrefix(home + "/") && path != home
    }
}
