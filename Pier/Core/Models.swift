import Foundation
import SwiftUI

/// What is behind a port. Drives the icon, the color in the dot bar and which actions make sense.
nonisolated enum Kind: String, Sendable, CaseIterable {
    case next, vite, astro, nuxt, remix, expo, storybook, remotion, wrangler, webpack
    case node, bun, deno
    case python, django, flask, fastAPI, jupyter
    case rails, ruby, php, java, go
    case postgres, mysql, mongo, redis
    case docker, ollama
    case server
    case app, system

    var label: String {
        switch self {
        case .next: "Next.js"
        case .vite: "Vite"
        case .astro: "Astro"
        case .nuxt: "Nuxt"
        case .remix: "Remix"
        case .expo: "Expo"
        case .storybook: "Storybook"
        case .remotion: "Remotion"
        case .wrangler: "Wrangler"
        case .webpack: "Webpack"
        case .node: "Node.js"
        case .bun: "Bun"
        case .deno: "Deno"
        case .python: "Python"
        case .django: "Django"
        case .flask: "Flask"
        case .fastAPI: "Uvicorn"
        case .jupyter: "Jupyter"
        case .rails: "Rails"
        case .ruby: "Ruby"
        case .php: "PHP"
        case .java: "Java"
        case .go: "Go"
        case .postgres: "PostgreSQL"
        case .mysql: "MySQL"
        case .mongo: "MongoDB"
        case .redis: "Redis"
        case .docker: "Docker"
        case .ollama: "Ollama"
        case .server: "Server"
        case .app: "App"
        case .system: "macOS"
        }
    }

    var symbol: String {
        switch self {
        case .next: "triangle.fill"
        case .vite: "bolt.fill"
        case .astro: "sparkle"
        case .nuxt: "mountain.2.fill"
        case .remix: "r.circle.fill"
        case .expo: "iphone"
        case .storybook: "book.closed.fill"
        case .remotion: "play.fill"
        case .wrangler: "cloud.fill"
        case .webpack: "cube.transparent.fill"
        case .node: "hexagon.fill"
        case .bun: "circle.hexagongrid.fill"
        case .deno: "d.circle.fill"
        case .python, .django, .flask, .fastAPI: "curlybraces"
        case .jupyter: "book.pages.fill"
        case .rails, .ruby: "diamond.fill"
        case .php: "p.circle.fill"
        case .java: "cup.and.saucer.fill"
        case .go: "g.circle.fill"
        case .postgres, .mysql, .mongo: "cylinder.split.1x2.fill"
        case .redis: "square.stack.3d.up.fill"
        case .docker: "shippingbox.fill"
        case .ollama: "brain.fill"
        case .server: "terminal.fill"
        case .app: "app.fill"
        case .system: "gearshape.fill"
        }
    }

    /// Whether `http://localhost:<port>` is likely to show something in a browser.
    var isWeb: Bool {
        switch self {
        case .postgres, .mysql, .mongo, .redis, .docker, .app, .system: false
        default: true
        }
    }

    var isService: Bool {
        switch self {
        case .postgres, .mysql, .mongo, .redis, .docker, .ollama: true
        default: false
        }
    }
}

/// A process listening on one or more ports, ready to show.
nonisolated struct Server: Identifiable, Equatable, Sendable {
    enum Section: Sendable { case dev, other }

    var id: String { "\(pid)" }
    let pid: pid_t
    var ports: [UInt16]
    var name: String
    var kind: Kind
    var section: Section
    /// Short description of what it runs, e.g. "next dev" or "uvicorn main:app".
    var command: String
    var directory: String?
    var startedAt: Date
    var memory: UInt64
    /// Percent of one core, 0...100+.
    var cpu: Double
    var exposed: Bool
    /// The .app bundle this process belongs to, for its real icon.
    var bundlePath: String? = nil

    var port: UInt16 { ports.first ?? 0 }
    var url: URL? { URL(string: "http://localhost:\(port)") }
    var canStop: Bool { kind != .system && kind != .docker }

    var portLabel: String {
        ports.count > 1 ? ":\(port) +\(ports.count - 1)" : ":\(port)"
    }

    /// "Running for over a day and doing nothing" — worth a gentle hint.
    var isIdle: Bool {
        section == .dev && !kind.isService && kind != .server && memory > 30 * 1_048_576 && Date().timeIntervalSince(startedAt) > 24 * 3600 && cpu < 1
    }
}

extension Kind {
    /// Bright on dark, deeper on light so the dots stay readable on white.
    private func tone(_ dark: UInt32, light: UInt32) -> Color { .adaptive(light: light, dark: dark) }

    var color: Color {
        switch self {
        case .next, .ollama: .pierInk
        case .vite: tone(0xA78BFA, light: 0x7C3AED)
        case .astro, .java: tone(0xFB923C, light: 0xEA580C)
        case .nuxt: tone(0x34D399, light: 0x059669)
        case .remix, .postgres: tone(0x60A5FA, light: 0x2563EB)
        case .expo, .docker: tone(0x38BDF8, light: 0x0284C7)
        case .storybook: tone(0xF472B6, light: 0xDB2777)
        case .remotion: tone(0x3B82F6, light: 0x1D4ED8)
        case .wrangler: tone(0xF97316, light: 0xEA580C)
        case .webpack: tone(0x7DD3FC, light: 0x0369A1)
        case .node: tone(0x4ADE80, light: 0x16A34A)
        case .bun: tone(0xE8C9A0, light: 0xB45309)
        case .deno: tone(0xA3E635, light: 0x65A30D)
        case .python, .django, .flask, .fastAPI, .jupyter: tone(0xFACC15, light: 0xCA8A04)
        case .rails, .ruby, .redis: tone(0xF87171, light: 0xDC2626)
        case .php: tone(0x818CF8, light: 0x4F46E5)
        case .go: tone(0x22D3EE, light: 0x0891B2)
        case .mysql: tone(0xF59E0B, light: 0xD97706)
        case .mongo: tone(0x22C55E, light: 0x15803D)
        case .server: tone(0x94A3B8, light: 0x475569)
        case .app: tone(0xA1A1AA, light: 0x52525B)
        case .system: tone(0x8E8E93, light: 0x636366)
        }
    }
}

extension Color {
    nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
