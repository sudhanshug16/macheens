import AppKit
import MacheensCore
import SwiftUI

struct MachineDetailWindowView: View {
    let store: FleetStore
    let machineID: UUID

    @Environment(\.openWindow) private var openWindow
    @State private var searchText: String = ""
    @State private var sortOrder: [KeyPathComparator<ProcessSnapshot>] = [
        .init(\.cpuPercent, order: .reverse)
    ]
    @State private var selectedPID: ProcessSnapshot.ID?

    private var machine: MachineState? {
        store.state(for: machineID)
    }

    var body: some View {
        Group {
            if let machine {
                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    VStack(spacing: 0) {
                        if let telemetry = machine.telemetry {
                            telemetryHeader(machine: machine, telemetry: telemetry, now: context.date)
                            Divider()
                            processTable(machine: machine, telemetry: telemetry)
                        } else {
                            ContentUnavailableView {
                                Label(
                                    machine.status == .connecting ? "Connecting via SSH…" : "Machine Offline",
                                    systemImage: machine.status == .connecting ? "network" : "wifi.slash"
                                )
                            } description: {
                                Text(machine.lastError ?? "Waiting for SSH telemetry from \(machine.config.sshTarget)")
                            } actions: {
                                Button("Retry Now") {
                                    store.refresh(machineID: machine.id)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .navigationTitle(machine.config.name)
                .navigationSubtitle(subtitleText(for: machine))
                .searchable(text: $searchText, placement: .toolbar, prompt: "Filter process or PID")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            store.refresh(machineID: machine.id)
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .help("Refresh telemetry now")

                        Button {
                            openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: machine.id))
                            AppWindowActivator.bringToFront()
                        } label: {
                            Label("Edit", systemImage: "slider.horizontal.3")
                        }
                        .help("Edit SSH host settings")

                        Button {
                            TerminalLauncher.openSSH(for: machine.config)
                        } label: {
                            Label("Open SSH", systemImage: "terminal")
                        }
                        .help("Open interactive SSH session in Terminal")
                    }
                }
            } else {
                ContentUnavailableView(
                    "Machine Removed",
                    systemImage: "server.rack",
                    description: Text("This host is no longer in your macheens fleet.")
                )
            }
        }
        .onAppear {
            store.registerDetailWindow(machineID: machineID)
        }
        .onDisappear {
            store.unregisterDetailWindow(machineID: machineID)
        }
    }

    private func subtitleText(for machine: MachineState) -> String {
        guard let telemetry = machine.telemetry else {
            return machine.config.sshTarget
        }
        var parts = [machine.config.sshTarget, telemetry.osVersion, "\(telemetry.latencyMs)ms"]
        if let uptime = telemetry.uptime {
            parts.append("up \(uptime)")
        }
        return parts.joined(separator: " · ")
    }

    private func telemetryHeader(machine: MachineState, telemetry: MachineTelemetry, now: Date) -> some View {
        let cpuHot = telemetry.cpuPercent >= store.preferences.highCPUThreshold
        let ramHot = telemetry.memoryPercent >= store.preferences.highRAMThreshold

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                // CPU Card
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("CPU", systemImage: "cpu")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if cpuHot {
                                Text("HIGH")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Text("\(Int(telemetry.cpuPercent.rounded()))%")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(cpuHot ? .orange : .primary)

                        sparkline(history: machine.cpuHistory, isHot: cpuHot)
                            .frame(height: 18)

                        Text(cpuDetailLine(telemetry))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // RAM Card
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Memory", systemImage: "memorychip")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if ramHot {
                                Text("HIGH")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Text("\(Int(telemetry.memoryPercent.rounded()))%")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ramHot ? .orange : .primary)

                        ProgressView(value: min(100, max(0, telemetry.memoryPercent)), total: 100)
                            .tint(ramHot ? .orange : .accentColor)
                            .frame(height: 18)

                        Text(telemetry.formattedMemorySummary)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Power / Battery Card
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        switch telemetry.power {
                        case .battery(let percent, let isCharging, let remaining):
                            Label("Battery", systemImage: isCharging ? "battery.100percent.bolt" : "battery.75percent")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Text("\(percent)%")
                                .font(.system(size: 26, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(percent <= 20 && !isCharging ? .orange : .primary)

                            ProgressView(value: Double(percent), total: 100)
                                .tint(percent <= 20 && !isCharging ? .orange : .green)
                                .frame(height: 18)

                            Text(remaining ?? (isCharging ? "Charging" : "On battery"))
                                .font(.caption)
                                .foregroundStyle(isCharging ? .green : .secondary)
                                .lineLimit(1)

                        case .acOnly:
                            Label("Power", systemImage: "powerplug")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Text("AC")
                                .font(.system(size: 26, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)

                            ProgressView(value: 100, total: 100)
                                .tint(.secondary.opacity(0.35))
                                .frame(height: 18)

                            Text("Desktop / Server")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            HStack {
                Label(
                    machine.status.isOnline
                        ? "Live · updated \(RelativeTimeFormatter.shortElapsed(since: telemetry.collectedAt, now: now)) · \(telemetry.latencyMs)ms SSH"
                        : "Reconnecting…",
                    systemImage: machine.status.isOnline ? "circle.fill" : "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(machine.status.isOnline ? Color.secondary : Color.orange)
                .symbolRenderingMode(.hierarchical)

                Spacer()

                Text("Top \(filteredProcesses(telemetry).count) processes · polling every \(min(machine.config.pollIntervalSeconds, 3))s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
    }

    private func sparkline(history: [Double], isHot: Bool) -> some View {
        let slots = 20
        let padded: [Double] = {
            if history.count >= slots {
                return Array(history.suffix(slots))
            }
            return Array(repeating: 0, count: slots - history.count) + history
        }()

        return HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(Array(padded.enumerated()), id: \.offset) { _, value in
                let normalized = min(1.0, max(0.12, value / 100.0))
                let color: Color = {
                    if value <= 0 { return .secondary.opacity(0.2) }
                    if value >= store.preferences.highCPUThreshold { return .orange }
                    return isHot ? .orange.opacity(0.65) : .accentColor.opacity(0.75)
                }()
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 18 * CGFloat(normalized)))
            }
        }
    }

    private func cpuDetailLine(_ telemetry: MachineTelemetry) -> String {
        var parts: [String] = []
        if let load = telemetry.loadAverage { parts.append("Load \(load)") }
        if let cores = telemetry.coreCount { parts.append("\(cores) cores") }
        return parts.isEmpty ? "Live SSH" : parts.joined(separator: " · ")
    }

    private func filteredProcesses(_ telemetry: MachineTelemetry) -> [ProcessSnapshot] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [ProcessSnapshot]
        if q.isEmpty {
            filtered = telemetry.processes
        } else {
            filtered = telemetry.processes.filter {
                $0.name.lowercased().contains(q) || "\($0.pid)".contains(q)
            }
        }
        return filtered.sorted(using: sortOrder)
    }

    private func processTable(machine: MachineState, telemetry: MachineTelemetry) -> some View {
        let rows = filteredProcesses(telemetry)
        return Table(rows, selection: $selectedPID, sortOrder: $sortOrder) {
            TableColumn("Process", value: \.name) { proc in
                HStack(spacing: 6) {
                    if proc.cpuPercent >= 20 {
                        Circle()
                            .fill(.orange)
                            .frame(width: 6, height: 6)
                    }
                    Text(proc.name)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(1)
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("PID", value: \.pid) { proc in
                Text("\(proc.pid)")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 76, max: 96)

            TableColumn("CPU", value: \.cpuPercent) { proc in
                Text(proc.formattedCPU)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(proc.cpuPercent >= 20 ? .orange : .primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 86, max: 110)

            TableColumn("Memory", value: \.memoryBytes) { proc in
                Text(proc.formattedMemory)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 96, max: 120)
        }
        .contextMenu(forSelectionType: ProcessSnapshot.ID.self) { selected in
            if let pid = selected.first, let proc = telemetry.processes.first(where: { $0.pid == pid }) {
                Button("Copy PID (\(proc.pid))") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\(proc.pid)", forType: .string)
                }
                Button("Copy Process Name") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(proc.name, forType: .string)
                }
                Divider()
                Button("Open SSH in Terminal") {
                    TerminalLauncher.openSSH(for: machine.config)
                }
            }
        }
    }
}
