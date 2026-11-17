import SwiftUI

/// Shared between the AppKit panel controller and the SwiftUI content.
@Observable
final class PanelPresenter {
    var isShown = false
    var cardHeight: CGFloat = 0
    /// Rotates the rescan icon a full turn per press.
    var rescanTurns = 0
    /// Demo tour only: a fake cursor and the frames it aims at.
    var cursor: CGPoint?
    var cursorPressed = false
    @ObservationIgnored var frames: [String: CGRect] = [:]
}

struct PanelView: View {
    @Environment(PortStore.self) private var store
    @Environment(PanelPresenter.self) private var presenter

    var body: some View {
        VStack(spacing: 0) {
            PanelCard()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { presenter.cardHeight = $0 }
                .scaleEffect(presenter.isShown ? 1 : 0.965, anchor: .top)
                .offset(y: presenter.isShown ? 0 : -10)
                .opacity(presenter.isShown ? 1 : 0)
                .blur(radius: presenter.isShown ? 0 : 2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.shadowMargin)
        .padding(.top, 6)
        .overlay(alignment: .topLeading) { FakeCursor() }
        .coordinateSpace(.named("panel"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct PanelCard: View {
    @Environment(PortStore.self) private var store
    @Environment(PanelPresenter.self) private var presenter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header()
                .padding(.horizontal, Metrics.inset)
                .padding(.top, 20)

            DetailLine()
                .padding(.horizontal, Metrics.inset)
                .padding(.top, 6)

            DotBar(
                segments: store.servers.map {
                    BarSegment(id: $0.id, weight: Double($0.memory), color: $0.kind.color, activity: min(1, $0.cpu / 25))
                },
                hoveredID: store.hoveredID,
                isActive: presenter.isShown
            ) { id in
                if store.hoveredID != id {
                    withAnimation(.smooth(duration: 0.22)) { store.hoveredID = id }
                }
            }
            .frame(height: 84)
            .padding(.horizontal, Metrics.inset)
            .padding(.top, 18)
            .reportFrame("bar")

            if store.servers.isEmpty {
                EmptyHint()
                    .padding(.horizontal, Metrics.inset)
                    .padding(.vertical, 22)
                    .transition(.opacity)
            } else {
                ServerGrid(servers: store.servers, muted: false)
                    .padding(.horizontal, 12)
                    .padding(.top, 14)
            }

            if !store.others.isEmpty {
                OthersSection()
                    .padding(.horizontal, 12)
                    .padding(.top, store.servers.isEmpty ? 0 : 6)
            }

            Color.clear.frame(height: 12)

            if !store.idle.isEmpty {
                IdleFooter(idle: store.idle)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(width: Metrics.cardWidth)
        .background(
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .fill(Color.pierCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(Color.pierHairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
    }
}

// MARK: Header

private struct Header: View {
    @Environment(PortStore.self) private var store
    @Environment(PanelPresenter.self) private var presenter

    var body: some View {
        let count = store.servers.count
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(count)")
                .font(.system(size: 40, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .foregroundStyle(Color.pierInk)
            Text(count == 1 ? "server running" : "servers running")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.pierSecondary)
            Spacer()
            HStack(spacing: 2) {
                CircleButton(symbol: "arrow.clockwise", help: "Rescan  ⌘R") {
                    withAnimation(.smooth(duration: 0.6)) { presenter.rescanTurns += 1 }
                    store.refreshNow()
                }
                .rotationEffect(.degrees(Double(presenter.rescanTurns) * 360))
                MoreMenu()
            }
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
        }
        .animation(.smooth(duration: 0.35), value: count)
    }
}

private struct MoreMenu: View {
    @Environment(PortStore.self) private var store
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        @Bindable var store = store
        Menu {
            Toggle("Show apps & system", isOn: $store.showOthers.animation(.smooth))
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in LoginItem.set(on) }
            Divider()
            Button("Pier on GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/devsemih/pier")!) }
            Button("Quit Pier") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.pierSecondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(CircleButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .handCursor()
        .help("More")
    }
}

// MARK: Detail line

/// One quiet sentence under the headline. Describes whatever you point at.
private struct DetailLine: View {
    @Environment(PortStore.self) private var store

    var body: some View {
        ZStack(alignment: .leading) {
            if let server = store.hovered {
                HStack(spacing: 7) {
                    KindIcon(kind: server.kind, size: 17, muted: server.section == .other, bundlePath: server.bundlePath)
                    Text(server.name)
                        .foregroundStyle(Color.pierInk)
                        .fontWeight(.semibold)
                    Text(Format.memory(server.memory))
                        .foregroundStyle(Color.pierSecondary)
                        .monospacedDigit()
                    Text(description(server))
                        .foregroundStyle(Color.pierTertiary)
                        .truncationMode(.tail)
                }
                .id(server.id)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 5)).animation(.smooth(duration: 0.24).delay(0.07)),
                    removal: .opacity.combined(with: .offset(y: -5)).animation(.easeOut(duration: 0.1))
                ))
            } else {
                summary
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.smooth(duration: 0.24).delay(0.07)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))
                    ))
            }
        }
        .font(.system(size: 13.5, weight: .medium))
        .lineLimit(1)
        .frame(height: 20, alignment: .leading)
        .animation(.smooth(duration: 0.22), value: store.hoveredID)
    }

    private var summary: some View {
        HStack(spacing: 6) {
            if store.servers.isEmpty {
                Text("Nothing is docked right now.")
                    .foregroundStyle(Color.pierSecondary)
            } else {
                Image(systemName: "memorychip")
                    .foregroundStyle(Color.pierTertiary)
                Text(Format.memory(store.totalMemory))
                    .foregroundStyle(Color.pierInk)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("in memory")
                    .foregroundStyle(Color.pierSecondary)
                if let busiest = store.servers.max(by: { $0.cpu < $1.cpu }), busiest.cpu >= 1 {
                    Text("·  busiest is \(busiest.name)")
                        .foregroundStyle(Color.pierTertiary)
                }
            }
        }
    }

    private func description(_ s: Server) -> String {
        var parts = [s.section == .other ? (s.kind == .system ? "macOS" : "App") : s.kind.label, "up \(Format.uptime(since: s.startedAt))"]
        if let dir = s.directory { parts.append(Format.path(dir)) }
        if s.exposed { parts.append("on your network") }
        return parts.joined(separator: " · ")
    }
}

// MARK: Grid

private struct ServerGrid: View {
    let servers: [Server]
    let muted: Bool
    @Namespace private var highlight

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 2) {
            ForEach(servers) { server in
                ServerCell(server: server, muted: muted, highlight: highlight)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92)),
                        removal: .opacity.combined(with: .scale(scale: 0.9))
                    ))
            }
        }
    }
}

private struct ServerCell: View {
    @Environment(PortStore.self) private var store
    let server: Server
    let muted: Bool
    let highlight: Namespace.ID

    @State private var hoverToken = 0

    private var isHovered: Bool { store.hoveredID == server.id }
    private var isConfirming: Bool { store.confirmingStopID == server.id }

    var body: some View {
        HStack(spacing: 10) {
            KindIcon(kind: server.kind, size: 22, muted: muted, bundlePath: server.bundlePath)
            Text(server.name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(muted ? Color.pierSecondary : Color.pierInk)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            ZStack(alignment: .trailing) {
                Text(server.portLabel)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.pierTertiary)
                    .opacity(isHovered || isConfirming ? 0 : 1)
                if isHovered || isConfirming {
                    CellActions(server: server)
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .trailing)))
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 38)
        .background {
            if isHovered {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.pierHover)
                    .matchedGeometryEffect(id: "highlight", in: highlight)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onTapGesture { store.open(server) }
        .onHover { inside in
            hoverToken += 1
            if inside {
                withAnimation(.smooth(duration: 0.22)) { store.hoveredID = server.id }
            } else {
                // Wait a beat so moving to a neighbor slides the highlight instead of blinking it
                let token = hoverToken
                Task {
                    try? await Task.sleep(for: .milliseconds(70))
                    if token == hoverToken, store.hoveredID == server.id {
                        withAnimation(.smooth(duration: 0.22)) { store.hoveredID = nil }
                    }
                }
            }
        }
        .contextMenu { ServerMenu(server: server) }
        .handCursor()
        .reportFrame(server.id)
        .help(server.kind.isWeb ? "Open localhost:\(server.port)" : "Copy localhost:\(server.port)")
    }
}

private struct CellActions: View {
    @Environment(PortStore.self) private var store
    let server: Server

    var body: some View {
        let confirming = store.confirmingStopID == server.id
        HStack(spacing: 2) {
            if !confirming {
                if server.kind.isWeb {
                    SmallAction(symbol: "arrow.up.right", help: "Open in browser") { store.open(server) }
                }
                SmallAction(symbol: store.copiedID == server.id ? "checkmark" : "doc.on.doc", help: "Copy address") { store.copy(server) }
                    .contentTransition(.symbolEffect(.replace))
            }
            if server.canStop {
                Button { store.requestStop(server) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: confirming ? "stop.fill" : "xmark")
                            .font(.system(size: confirming ? 9 : 11, weight: .bold))
                        if confirming {
                            Text("Stop")
                                .font(.system(size: 12.5, weight: .semibold))
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(confirming ? Color.white : Color.pierSecondary)
                    .padding(.horizontal, confirming ? 11 : 0)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(
                        Capsule().fill(confirming ? Color.pierDanger : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(HoverFillStyle(shape: Capsule(), enabled: !confirming))
                .handCursor()
                .help(confirming ? "Click again to stop" : "Stop")
                .reportFrame("stop-\(server.id)")
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: confirming)
    }
}

private struct ServerMenu: View {
    @Environment(PortStore.self) private var store
    let server: Server

    var body: some View {
        if server.kind.isWeb {
            Button("Open in Browser") { store.open(server) }
        }
        Button("Copy Address") { store.copy(server) }
        Button("Copy PID \(server.pid)") { store.copyPID(server) }
        if server.directory != nil {
            Button("Reveal in Finder") { store.reveal(server) }
        }
        if server.canStop {
            Divider()
            Button("Stop") { store.stop([server]) }
            Button("Force Stop") { store.stop([server], force: true) }
        }
    }
}

// MARK: Others, empty, footer

private struct OthersSection: View {
    @Environment(PortStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.smooth(duration: 0.35)) { store.showOthers.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Text("Apps & system")
                        .foregroundStyle(Color.pierSecondary)
                    Text("\(store.others.count)")
                        .foregroundStyle(Color.pierTertiary)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.pierTertiary)
                        .rotationEffect(.degrees(store.showOthers ? 90 : 0))
                    Spacer()
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(HoverFillStyle(shape: RoundedRectangle(cornerRadius: 9, style: .continuous)))
            .handCursor()
            .reportFrame("others")

            if store.showOthers {
                ServerGrid(servers: store.others, muted: true)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
    }
}

private struct EmptyHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No dev servers yet")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.pierInk)
            Text("Start one and it docks here within seconds.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.pierSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct IdleFooter: View {
    @Environment(PortStore.self) private var store
    let idle: [Server]

    var body: some View {
        let memory = Format.memory(idle.reduce(0) { $0 + $1.memory })
        VStack(spacing: 0) {
            Rectangle().fill(Color.pierHairline).frame(height: 1)
            HStack(spacing: 10) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xFBBF24))
                Text(idle.count == 1
                     ? "\(idle[0].name) has been idle for over a day, holding \(memory)."
                     : "\(idle.count) servers have been idle for over a day, holding \(memory).")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.pierSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(idle.count == 1 ? "Stop it" : "Stop them") { store.stop(idle) }
                    .buttonStyle(PillButtonStyle())
                    .handCursor()
                    .reportFrame("idle")
            }
            .padding(.horizontal, Metrics.inset)
            .padding(.vertical, 14)
        }
        .background(Color.pierInk.opacity(0.018))
    }
}

// MARK: Pieces

struct KindIcon: View {
    let kind: Kind
    var size: CGFloat = 22
    var muted = false
    var bundlePath: String? = nil

    var body: some View {
        if let bundlePath, FileManager.default.fileExists(atPath: bundlePath) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: size * 1.18, height: size * 1.18)
                .frame(width: size, height: size)
                .saturation(muted ? 0.85 : 1)
        } else {
            symbolIcon
        }
    }

    private var symbolIcon: some View {
        let color = muted ? Color.pierSecondary : kind.color
        return RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(color.opacity(muted ? 0.12 : 0.16))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .strokeBorder(color.opacity(0.22), lineWidth: 0.5)
            )
            .overlay(
                Image(systemName: kind.symbol)
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(color)
            )
            .frame(width: size, height: size)
    }
}

private struct CircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.pierSecondary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(CircleButtonStyle())
        .handCursor()
        .help(help)
    }
}

private struct SmallAction: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Color.pierSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(HoverFillStyle(shape: Circle()))
        .handCursor()
        .help(help)
    }
}

struct CircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverFillStyle(shape: Circle()).makeBody(configuration: configuration)
    }
}

struct HoverFillStyle<S: Shape>: ButtonStyle {
    let shape: S
    var enabled = true

    func makeBody(configuration: Configuration) -> some View {
        HoverFillBody(configuration: configuration, shape: shape, enabled: enabled)
    }

    private struct HoverFillBody: View {
        let configuration: Configuration
        let shape: S
        let enabled: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(
                    shape.fill(configuration.isPressed ? Color.pierPressed : (hovering ? Color.pierHover : Color.clear))
                        .opacity(enabled ? 1 : 0)
                )
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.smooth(duration: 0.15), value: hovering)
                .animation(.smooth(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration)
    }

    private struct PillBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.pierInk)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.pierInk.opacity(configuration.isPressed ? 0.14 : (hovering ? 0.1 : 0.07)))
                )
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.smooth(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: Demo tour support

extension View {
    /// Records the view's frame in panel coordinates (used by the demo tour's fake cursor).
    func reportFrame(_ id: String) -> some View { modifier(FrameReporter(id: id)) }
}

private struct FrameReporter: ViewModifier {
    @Environment(PanelPresenter.self) private var presenter
    let id: String

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: { presenter.frames[id] = $0 }
    }
}

private struct FakeCursor: View {
    @Environment(PanelPresenter.self) private var presenter

    var body: some View {
        if let point = presenter.cursor {
            Image(nsImage: NSCursor.arrow.image)
                .scaleEffect(presenter.cursorPressed ? 0.88 : 1, anchor: .topLeading)
                .offset(x: point.x - NSCursor.arrow.hotSpot.x, y: point.y - NSCursor.arrow.hotSpot.y)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }
}
