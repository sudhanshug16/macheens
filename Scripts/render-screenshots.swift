#!/usr/bin/env swift
import AppKit
import SwiftUI

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: render-screenshots.swift <output-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

// MARK: - Screenshot 1: Menu Bar + Native NSMenu with Embedded Telemetry Card

struct MenuBarShowcaseView: View {
    var body: some View {
        ZStack(alignment: .top) {
            // Subtle macOS dark desktop wallpaper gradient
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.11, blue: 0.17),
                    Color(red: 0.12, green: 0.15, blue: 0.22),
                    Color(red: 0.07, green: 0.09, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                // Realistic macOS Dark Menu Bar
                HStack(spacing: 14) {
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 12, weight: .medium))
                        Text("3/4")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.18), in: Capsule())

                    Image(systemName: "wifi")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Image(systemName: "battery.75percent")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Tue 12:15")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .padding(.horizontal, 18)
                .frame(height: 30)
                .background(Color.black.opacity(0.45))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
                }

                // Native macOS Dark NSMenu surface anchored under the status item
                HStack {
                    Spacer()
                    nativeMenuCard
                        .padding(.top, 8)
                        .padding(.trailing, 54)
                }

                Spacer()
            }
        }
        .frame(width: 520, height: 632)
        .preferredColorScheme(.dark)
    }

    private var nativeMenuCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Embedded SwiftUI Telemetry Card
            VStack(alignment: .leading, spacing: 10) {
                // Machine Switcher Pills
                HStack(spacing: 5) {
                    pill("macbook-pro", color: .orange, selected: true)
                    pill("studio-box", color: .green, selected: false)
                    pill("homelab-01", color: .green, selected: false)
                }

                // Header
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 6) {
                        Circle().fill(.orange).frame(width: 7, height: 7)
                        Text("macbook-pro")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("MAC")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 3))
                    }
                    Spacer()
                    Text("2s ago · 9ms")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                }

                // Gauges
                VStack(spacing: 8) {
                    gaugeRow(label: "CPU", detail: "load 5.8 · 14c", percent: 78, tint: .orange, valueColor: .orange)
                    gaugeRow(label: "RAM", detail: "24.5 / 36 GB", percent: 68, tint: .blue, valueColor: .white)
                    gaugeRow(label: "Battery", detail: "2h 40m left", percent: 62, tint: .green, valueColor: .white)
                }

                Divider().overlay(Color.white.opacity(0.12))

                // Top Grouped Processes
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("TOP PROCESSES")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text("Open Monitor ↗")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(red: 0.35, green: 0.65, blue: 1.0))
                    }

                    procRow("swift-frontend", count: 3, cpu: "44.2%", mem: "2.8 GB", hot: true)
                    procRow("ollama", count: 1, cpu: "24.6%", mem: "11.8 GB", hot: true)
                    procRow("node", count: 4, cpu: "6.4%", mem: "910 MB", hot: false)
                    procRow("Docker", count: 1, cpu: "1.8%", mem: "3.1 GB", hot: false)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            menuDivider

            // Native Menu Actions
            VStack(spacing: 1) {
                menuItem("Open macbook-pro Monitor…", icon: "macwindow", shortcut: "⌘O", highlighted: true)
                menuItem("Open SSH in Terminal", icon: "terminal", shortcut: "⌘T")
                menuItem("Edit macbook-pro…", icon: "pencil", shortcut: "")
            }
            .padding(.vertical, 4)

            menuDivider

            VStack(spacing: 1) {
                menuItem("All Machines (3/4 online)", icon: "square.stack.3d.up", shortcut: "›")
                menuItem("Refresh All", icon: "arrow.clockwise", shortcut: "⌘R")
                menuItem("Import from ~/.ssh/config…", icon: "square.and.arrow.down", shortcut: "⌘I")
                menuItem("Add Machine…", icon: "plus", shortcut: "⌘N")
            }
            .padding(.vertical, 4)

            menuDivider

            VStack(spacing: 1) {
                menuItem("Settings…", icon: "gearshape", shortcut: "⌘,")
                menuItem("Check for Updates…", icon: "arrow.triangle.2.circlepath", shortcut: "")
            }
            .padding(.vertical, 4)

            menuDivider

            VStack(spacing: 1) {
                menuItem("Quit macheens", icon: nil, shortcut: "⌘Q")
            }
            .padding(.vertical, 4)
        }
        .frame(width: 344)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 28, y: 14)
    }

    private func pill(_ title: String, color: Color, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .white : .white.opacity(0.68))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? Color.blue.opacity(0.28) : Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(selected ? Color.blue.opacity(0.65) : Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func gaugeRow(label: String, detail: String, percent: Double, tint: Color, valueColor: Color) -> some View {
        VStack(spacing: 3.5) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                Text(detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
                Text("\(Int(percent))%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(valueColor)
                    .frame(width: 36, alignment: .trailing)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 5)
                Capsule().fill(tint).frame(width: 316 * CGFloat(percent / 100.0), height: 5)
            }
        }
    }

    private func procRow(_ name: String, count: Int, cpu: String, mem: String, hot: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(name)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.92))
                if count > 1 {
                    Text("×\(count)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(cpu)
                .font(.system(size: 11, weight: hot ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(hot ? .orange : .white.opacity(0.85))
                .frame(width: 48, alignment: .trailing)
            Text(mem)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 54, alignment: .trailing)
        }
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.11))
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private func menuItem(_ title: String, icon: String?, shortcut: String, highlighted: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .foregroundStyle(highlighted ? .white : .white.opacity(0.85))
            }
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(highlighted ? 1.0 : 0.92))
            Spacer()
            if !shortcut.isEmpty {
                Text(shortcut)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(highlighted ? 0.9 : 0.45))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(highlighted ? Color.blue : Color.clear)
        )
        .padding(.horizontal, 5)
    }
}

// MARK: - Screenshot 2: Pop-Out Native Machine Monitor Window

struct MachineMonitorShowcaseView: View {
    private let sparklineValues: [Double] = [18, 22, 19, 25, 30, 28, 34, 42, 46, 51, 58, 64, 61, 69, 73, 76, 72, 79, 81, 78]

    private struct Row: Identifiable {
        let id = UUID()
        let name: String
        let count: Int
        let pidSummary: String
        let cpu: String
        let mem: String
        let hot: Bool
        let selected: Bool
    }

    private let rows: [Row] = [
        Row(name: "swift-frontend", count: 3, pidSummary: "3 procs", cpu: "44.2%", mem: "2.8 GB", hot: true, selected: true),
        Row(name: "ollama", count: 1, pidSummary: "12044", cpu: "24.6%", mem: "11.8 GB", hot: true, selected: false),
        Row(name: "node", count: 4, pidSummary: "4 procs", cpu: "6.4%", mem: "910 MB", hot: false, selected: false),
        Row(name: "WindowServer", count: 1, pidSummary: "381", cpu: "4.1%", mem: "640 MB", hot: false, selected: false),
        Row(name: "Docker", count: 1, pidSummary: "2910", cpu: "1.8%", mem: "3.1 GB", hot: false, selected: false),
        Row(name: "Code Helper", count: 5, pidSummary: "5 procs", cpu: "1.2%", mem: "1.4 GB", hot: false, selected: false),
        Row(name: "sshd", count: 2, pidSummary: "2 procs", cpu: "0.3%", mem: "24 MB", hot: false, selected: false)
    ]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.11, blue: 0.17),
                    Color(red: 0.11, green: 0.14, blue: 0.21),
                    Color(red: 0.07, green: 0.09, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                // Native macOS Titlebar & Toolbar
                HStack(spacing: 12) {
                    HStack(spacing: 7) {
                        Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
                        Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
                        Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 11, height: 11)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("macbook-pro")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(verbatim: "dev@m3-max.local · macOS 15.3 · 9ms · up 6d 14h")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .fixedSize()
                    }

                    Spacer()

                    // Segmented Grouped | All PIDs
                    HStack(spacing: 2) {
                        Text("Grouped")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                        Text("All PIDs")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                    }
                    .padding(2)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

                    // Toolbar actions
                    HStack(spacing: 8) {
                        toolbarButton("xmark.octagon", tint: .orange)
                        toolbarButton("arrow.clockwise")
                        toolbarButton("slider.horizontal.3")
                        toolbarButton("terminal")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(red: 0.16, green: 0.17, blue: 0.20))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
                }

                // 3-Column Telemetry Strip
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        // CPU Card
                        telemetryCard {
                            HStack {
                                Label("CPU", systemImage: "cpu")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.65))
                                Spacer()
                                Text("HIGH")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.orange)
                            }
                            Text("78%")
                                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.orange)
                            HStack(alignment: .bottom, spacing: 2.5) {
                                ForEach(Array(sparklineValues.enumerated()), id: \.offset) { idx, val in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(val >= 75 ? Color.orange : (idx >= 14 ? Color.orange.opacity(0.65) : Color.blue.opacity(0.7)))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: max(2, 18 * CGFloat(val / 100.0)))
                                }
                            }
                            .frame(height: 18)
                            Text("Load 5.8 · 14 cores")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        }

                        // Memory Card
                        telemetryCard {
                            Label("Memory", systemImage: "memorychip")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.65))
                            Text("68%")
                                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12)).frame(height: 5)
                                Capsule().fill(Color.blue).frame(width: 120, height: 5)
                            }
                            .frame(height: 18)
                            Text("24.5 / 36 GB")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                        }

                        // Battery Card
                        telemetryCard {
                            Label("Battery", systemImage: "battery.75percent")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.65))
                            Text("62%")
                                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12)).frame(height: 5)
                                Capsule().fill(Color.green).frame(width: 108, height: 5)
                            }
                            .frame(height: 18)
                            Text("2h 40m left")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }

                    HStack {
                        HStack(spacing: 5) {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Text("Live · updated 2s ago · 9ms SSH")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer()
                        Text("7 groups (17 processes) · polling every 3s")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                .padding(14)
                .background(Color(red: 0.13, green: 0.14, blue: 0.17))

                Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

                // Process Table Header
                HStack(spacing: 12) {
                    Text("Process").frame(maxWidth: .infinity, alignment: .leading)
                    Text("PIDs").frame(width: 78, alignment: .trailing)
                    Text("CPU ↓").foregroundStyle(.white).frame(width: 74, alignment: .trailing)
                    Text("Memory").frame(width: 82, alignment: .trailing)
                    Spacer().frame(width: 22)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(red: 0.15, green: 0.16, blue: 0.19))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                }

                // Process Table Rows
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                if row.hot {
                                    Circle().fill(.orange).frame(width: 6, height: 6)
                                }
                                Text(row.name)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.white)
                                if row.count > 1 {
                                    Text("×\(row.count)")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.white.opacity(row.selected ? 0.9 : 0.6))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(row.selected ? 0.22 : 0.10), in: Capsule())
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(row.pidSummary)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(row.selected ? 0.85 : 0.55))
                                .frame(width: 78, alignment: .trailing)

                            Text(row.cpu)
                                .font(.system(size: 12, weight: row.hot ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(row.hot && !row.selected ? .orange : .white)
                                .frame(width: 74, alignment: .trailing)

                            Text(row.mem)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(row.selected ? 0.95 : 0.8))
                                .frame(width: 82, alignment: .trailing)

                            Image(systemName: "xmark.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(row.selected ? 0.9 : 0.45))
                                .frame(width: 22)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            row.selected
                                ? Color.blue.opacity(0.68)
                                : (idx.isMultiple(of: 2) ? Color(red: 0.12, green: 0.13, blue: 0.16) : Color(red: 0.14, green: 0.15, blue: 0.18))
                        )
                    }
                }
            }
            .frame(width: 680)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 32, y: 16)
            .padding(28)
        }
        .frame(width: 736, height: 540)
        .preferredColorScheme(.dark)
    }

    private func telemetryCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func toolbarButton(_ symbol: String, tint: Color = .white.opacity(0.82)) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 26, height: 24)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Render Helper

@MainActor
func savePNG<V: View>(_ view: V, to url: URL, scale: CGFloat = 2.0) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let nsImage = renderer.nsImage,
          let tiff = nsImage.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to render \(url.lastPathComponent)\n", stderr)
        exit(1)
    }
    do {
        try png.write(to: url)
        print("Saved \(url.path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    } catch {
        fputs("Write error: \(error)\n", stderr)
        exit(1)
    }
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    savePNG(MenuBarShowcaseView(), to: outputDir.appendingPathComponent("menubar-menu.png"))
    savePNG(MachineMonitorShowcaseView(), to: outputDir.appendingPathComponent("machine-monitor.png"))
}
