import AppKit
import MacheensCore
import SwiftUI

enum Theme {
    // Machined-aluminum / industrial concrete palette from Paper design
    static let surface = Color(hex: 0xF7F8FA)
    static let surfaceElevated = Color(hex: 0xFFFFFF)
    static let surfaceSubbar = Color(hex: 0xF2F4F7)
    static let surfaceMutedRow = Color(hex: 0xF4F5F7)
    static let surfacePill = Color(hex: 0xECEFF3)
    static let surfaceSegment = Color(hex: 0xE4E8ED)

    static let border = Color(hex: 0xDFE3E8)
    static let borderSubtle = Color(hex: 0xE6E9EE)
    static let borderInput = Color(hex: 0xCFD5DD)

    static let inkPrimary = Color(hex: 0x121518)
    static let inkSecondary = Color(hex: 0x3E4650)
    static let inkLabel = Color(hex: 0x5C6570)
    static let inkMuted = Color(hex: 0x6E7782)
    static let inkChevron = Color(hex: 0x8C95A0)

    static let barTrack = Color(hex: 0xE4E8ED)
    static let barFillNeutral = Color(hex: 0x3D4650)

    // Safety Orange primary accent
    static let accent = Color(hex: 0xD94612)
    static let accentText = Color(hex: 0xC94110)
    static let accentSoft = Color(hex: 0xE2744D)

    // Semantic Gauge Green (online / charging / ready)
    static let green = Color(hex: 0x1E7F54)
    static let greenText = Color(hex: 0x176643)
    static let greenBg = Color(hex: 0xEFF7F2)
    static let greenBorder = Color(hex: 0xCDE7D8)

    // Semantic Amber (reconnecting / offline)
    static let amber = Color(hex: 0xB86B0A)
    static let amberText = Color(hex: 0x9E5A06)
    static let amberBg = Color(hex: 0xFDF3E5)
    static let amberBorder = Color(hex: 0xF0D6B2)

    static let popoverWidth: CGFloat = 376

    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
            .monospacedDigit()
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum RelativeTimeFormatter {
    static func shortElapsed(since date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 2 { return "just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins)m ago" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h ago" }
        return "\(hours / 24)d ago"
    }

    static func compactAge(since date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(max(1, seconds))s" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins)m" }
        return "\(mins / 60)h"
    }
}

/// Crisp dual-rack glyph matching the Paper status bar icon.
struct ServerGlyphView: View {
    var size: CGFloat = 14
    var strokeColor: Color = Theme.inkPrimary
    var bottomDotColor: Color = Theme.green

    var body: some View {
        Canvas { ctx, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 14.0
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(
                    roundedRect: CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale),
                    cornerRadius: r * scale
                )
            }
            let topBox = rect(1.5, 2.0, 11.0, 4.0, 1.2)
            let bottomBox = rect(1.5, 8.0, 11.0, 4.0, 1.2)
            ctx.stroke(topBox, with: .color(strokeColor), lineWidth: 1.3 * scale)
            ctx.stroke(bottomBox, with: .color(strokeColor), lineWidth: 1.3 * scale)

            let topDot = Path(ellipseIn: CGRect(x: 3.1 * scale, y: 3.1 * scale, width: 1.8 * scale, height: 1.8 * scale))
            let bottomDot = Path(ellipseIn: CGRect(x: 3.1 * scale, y: 9.1 * scale, width: 1.8 * scale, height: 1.8 * scale))
            ctx.fill(topDot, with: .color(strokeColor))
            ctx.fill(bottomDot, with: .color(bottomDotColor))
        }
        .frame(width: size, height: size)
    }
}

struct HeaderIconButton: View {
    let systemName: String
    let help: String
    var isSpinning: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovering ? Theme.inkPrimary : Theme.inkSecondary)
                .frame(width: 24, height: 24)
                .background(isHovering ? Theme.surfacePill : Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Theme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
    }
}

enum TerminalLauncher {
    static func openSSH(for config: MachineConfig) {
        var sshParts = ["ssh"]
        if let port = config.port {
            sshParts.append("-p \(port)")
        }
        let escapedTarget = config.sshTarget.replacingOccurrences(of: "'", with: "'\\''")
        sshParts.append("'\(escapedTarget)'")
        let command = sshParts.joined(separator: " ")

        let appleScript = """
        tell application "Terminal"
            activate
            do script "\(command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))"
        end tell
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]
        try? process.run()
    }
}
