import AppKit
import SwiftUI

extension Color {
    /// Adaptive color from two hex values.
    static func adaptive(light: UInt32, dark: UInt32, lightOpacity: Double = 1, darkOpacity: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? darkOpacity : lightOpacity
            )
        })
    }

    static let pierCard = adaptive(light: 0xFCFCFD, dark: 0x161618)
    static let pierInk = adaptive(light: 0x111113, dark: 0xF2F2F4)
    static let pierSecondary = adaptive(light: 0x6B6B73, dark: 0x9A9AA3)
    static let pierTertiary = adaptive(light: 0x9E9EA6, dark: 0x64646C)
    static let pierHairline = adaptive(light: 0x000000, dark: 0xFFFFFF, lightOpacity: 0.07, darkOpacity: 0.08)
    static let pierHover = adaptive(light: 0x000000, dark: 0xFFFFFF, lightOpacity: 0.045, darkOpacity: 0.06)
    static let pierPressed = adaptive(light: 0x000000, dark: 0xFFFFFF, lightOpacity: 0.08, darkOpacity: 0.1)
    static let pierDanger = Color(hex: 0xFF5A5F)
}

enum Metrics {
    static let cardWidth: CGFloat = 452
    static let cardRadius: CGFloat = 24
    static let inset: CGFloat = 22
    /// Room around the card inside the panel window so its shadow is not clipped.
    static let shadowMargin: CGFloat = 36
}

extension View {
    /// Hand cursor on anything clickable; arrow while disabled.
    func handCursor() -> some View { modifier(HandCursor()) }
}

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        content.pointerStyle(isEnabled ? .link : nil)
    }
}

enum Format {
    static func memory(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb >= 1000 { return String(format: "%.2f GB", mb / 1024) }
        if mb >= 100 { return String(format: "%.0f MB", mb) }
        return String(format: "%.0f MB", max(mb, 1))
    }

    static func uptime(since date: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 {
            let m = (s % 3600) / 60
            return m == 0 ? "\(s / 3600)h" : "\(s / 3600)h \(m)m"
        }
        return "\(s / 86400)d \((s % 86400) / 3600)h"
    }

    static func path(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
