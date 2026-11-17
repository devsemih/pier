import SwiftUI

struct BarSegment: Equatable {
    let id: String
    /// Share of the bar, e.g. resident memory.
    let weight: Double
    let color: Color
    /// 0...1, how busy it is. Busy servers sparkle faster.
    let activity: Double
}

/// The dot-matrix bar: every server is a glowing segment sized by memory, sparkling with CPU.
struct DotBar: View {
    let segments: [BarSegment]
    let hoveredID: String?
    let isActive: Bool
    var onHover: (String?) -> Void

    @State private var animator = BarAnimator()

    var body: some View {
        TimelineView(.animation(paused: !isActive)) { timeline in
            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let now = timeline.date.timeIntervalSinceReferenceDate
                animator.step(segments: segments, hovered: hoveredID, size: size, now: now)
                animator.draw(in: &context, size: size, now: now)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.pierInk.opacity(0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.pierHairline, lineWidth: 1)
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): onHover(animator.segment(at: point.x))
            case .ended: onHover(nil)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Spring-driven layout and drawing for the bar. Lives outside SwiftUI's diffing so the
/// segments can glide every frame without re-rendering the rest of the panel.
final class BarAnimator {
    static let pitch: CGFloat = 6.5
    static let dot: CGFloat = 2.6
    static let padding: CGFloat = 5

    private struct Segment {
        var x: Double
        var w: Double
        var vx = 0.0
        var vw = 0.0
        var hover = 0.0
        var color: Color
        var activity: Double
        var alive = true
    }

    private var states: [String: Segment] = [:]
    private var order: [String] = []
    private var lastTime: Double?
    private var dim = 0.0

    // MARK: Layout

    /// Target x and width for each segment, filling the bar while keeping tiny servers visible.
    static func layout(weights: [Double], width: Double) -> [(x: Double, w: Double)] {
        guard !weights.isEmpty, width > 0 else { return [] }
        let minWidth = Double(pitch) * 4
        let n = Double(weights.count)
        var widths: [Double]
        if minWidth * n >= width {
            widths = Array(repeating: width / n, count: weights.count)
        } else {
            var fixed = Set<Int>()
            while true {
                let free = width - minWidth * Double(fixed.count)
                let total = weights.indices.filter { !fixed.contains($0) }.reduce(0) { $0 + max(weights[$1], 0.0001) }
                let small = weights.indices.filter { !fixed.contains($0) && max(weights[$0], 0.0001) / total * free < minWidth }
                if small.isEmpty {
                    widths = weights.indices.map { fixed.contains($0) ? minWidth : max(weights[$0], 0.0001) / total * free }
                    break
                }
                fixed.formUnion(small)
            }
        }
        var x = 0.0
        return widths.map { w in
            defer { x += w }
            return (x, w)
        }
    }

    func step(segments: [BarSegment], hovered: String?, size: CGSize, now: Double) {
        let inner = Double(size.width - Self.padding * 2)
        let gap = lastTime.map { now - $0 } ?? 1
        // The panel was closed: replay the sweep-in the next time it opens
        if gap > 0.4 {
            for id in states.keys { states[id]?.w = 0; states[id]?.vw = 0 }
        }
        let dt = min(max(gap, 0), 1 / 30)
        lastTime = now

        let targets = Self.layout(weights: segments.map(\.weight), width: inner)
        var seen = Set<String>()
        for (index, segment) in segments.enumerated() {
            seen.insert(segment.id)
            let target = targets[index]
            if states[segment.id] == nil {
                states[segment.id] = Segment(x: target.x, w: 0, color: segment.color, activity: segment.activity)
            }
            states[segment.id]?.color = segment.color
            states[segment.id]?.activity = segment.activity
            states[segment.id]?.alive = true
            spring(segment.id, x: target.x, w: target.w, hovered: hovered == segment.id, dt: dt)
        }
        order = segments.map(\.id) + order.filter { !seen.contains($0) && states[$0] != nil }

        // Removed servers collapse in place, then disappear
        for id in states.keys where !seen.contains(id) {
            states[id]?.alive = false
            let x = states[id]!.x
            spring(id, x: x, w: 0, hovered: false, dt: dt)
            if states[id]!.w < 0.5 { states[id] = nil }
        }
        order.removeAll { states[$0] == nil }

        let wantDim = hovered != nil && seen.contains(hovered!) ? 1.0 : 0.0
        dim += (wantDim - dim) * min(1, dt * 14)
    }

    private func spring(_ id: String, x: Double, w: Double, hovered: Bool, dt: Double) {
        guard var s = states[id] else { return }
        let k = 210.0
        let c = 2 * k.squareRoot() * 0.92
        s.vx += (k * (x - s.x) - c * s.vx) * dt
        s.x += s.vx * dt
        s.vw += (k * (w - s.w) - c * s.vw) * dt
        s.w = max(0, s.w + s.vw * dt)
        s.hover += ((hovered ? 1 : 0) - s.hover) * min(1, dt * 16)
        states[id] = s
    }

    func segment(at x: CGFloat) -> String? {
        let local = Double(x - Self.padding)
        return order.first { id in
            guard let s = states[id], s.alive else { return false }
            return local >= s.x && local < s.x + s.w
        }
    }

    // MARK: Drawing

    func draw(in context: inout GraphicsContext, size: CGSize, now t: Double) {
        let pitch = Self.pitch
        let dot = Self.dot
        let pad = Self.padding
        let cols = Int((size.width - pad * 2) / pitch)
        let rows = Int((size.height - pad * 2) / pitch)
        guard cols > 0, rows > 0 else { return }
        let originX = (size.width - CGFloat(cols) * pitch) / 2 + (pitch - dot) / 2
        let originY = (size.height - CGFloat(rows) * pitch) / 2 + (pitch - dot) / 2
        let height = Double(size.height - pad * 2)

        // Which segment owns each column (by dot center)
        var owner = [String?](repeating: nil, count: cols)
        for id in order {
            guard let s = states[id], s.w > 0.5 else { continue }
            for col in 0..<cols {
                let center = Double(originX + CGFloat(col) * pitch + dot / 2 - pad)
                if center >= s.x + 1.5 && center < s.x + s.w - 1.5 { owner[col] = id }
            }
        }

        // Empty dots, with a slow shimmer when nothing is running
        let isEmpty = order.isEmpty
        var neutral = [Path](repeating: Path(), count: 4)
        for col in 0..<cols where owner[col] == nil {
            for row in 0..<rows {
                let rect = CGRect(x: originX + CGFloat(col) * pitch, y: originY + CGFloat(row) * pitch, width: dot, height: dot)
                var level = 0
                if isEmpty {
                    let wave = pow(max(0, sin(Double(col) * 0.2 - t * 1.4 + Double(row) * 0.12)), 6)
                    level = min(3, Int(wave * 3.99))
                }
                neutral[level].addEllipse(in: rect)
            }
        }
        let neutralAlpha = [0.075, 0.12, 0.18, 0.26]
        for (level, path) in neutral.enumerated() {
            context.fill(path, with: .color(Color.pierInk.opacity(neutralAlpha[level])))
        }

        // Segments
        for id in order {
            guard let s = states[id], s.w > 0.5 else { continue }
            let fade = s.alive ? 1.0 : min(1, s.w / 20)
            let emphasis = (1 - 0.6 * dim * (1 - s.hover)) * fade
            let rect = CGRect(x: pad + s.x + 1, y: pad, width: max(0, s.w - 2), height: height)
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous).path(in: rect)

            context.fill(shape, with: .color(s.color.opacity((0.05 + 0.07 * s.hover) * emphasis)))

            if s.hover > 0.01 {
                var wash = context
                wash.addFilter(.blur(radius: 16))
                wash.fill(shape, with: .color(s.color.opacity(0.22 * s.hover)))
                var glow = context
                glow.addFilter(.shadow(color: s.color.opacity(0.9 * s.hover), radius: 8))
                glow.stroke(shape, with: .color(s.color.opacity(0.9 * s.hover)), lineWidth: 1.4)
            }
            context.stroke(shape, with: .color(s.color.opacity((0.5 + 0.4 * s.hover) * emphasis)), lineWidth: 1)

            // Dots: a calm base with sparkles; the busier the server, the livelier it gets
            var levels = [Path](repeating: Path(), count: 4)
            let speed = 0.5 + s.activity * 3
            let density = 0.22 + s.activity * 0.5
            for col in 0..<cols where owner[col] == id {
                for row in 0..<rows {
                    let h1 = hash(col, row)
                    var level = 0
                    if h1 < density {
                        let h2 = hash(row &+ 31, col &+ 17)
                        let wave = sin(t * speed * (0.6 + h2) + h1 * 40)
                        let lit = pow(max(0, wave), 6)
                        level = min(3, Int(lit * 3.99))
                    }
                    let rect = CGRect(x: originX + CGFloat(col) * pitch, y: originY + CGFloat(row) * pitch, width: dot, height: dot)
                    levels[level].addEllipse(in: rect)
                }
            }
            let alphas = [0.3, 0.55, 0.8, 1.0]
            for (level, path) in levels.enumerated() {
                let a = min(1, alphas[level] * (1 + 0.35 * s.hover)) * emphasis
                context.fill(path, with: .color(s.color.opacity(a)))
            }
        }
    }

    private func hash(_ a: Int, _ b: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: a &* 374_761_393 &+ b &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h) / Double(UInt32.max)
    }
}
