import AppKit
import Foundation
import MacheensCore
import SwiftUI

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

@MainActor
enum AppWindowActivator {
    static func bringToFront() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.isVisible {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }
}
