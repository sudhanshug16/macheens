import AppKit
import MacheensCore
import SwiftUI

/// CodexBar-inspired rich SwiftUI telemetry card embedded inside a native `NSMenuItem.view`.
/// Adapts automatically to macOS Light Mode, Dark Mode, and Liquid Glass menu vibrancy.
struct MenuTelemetryCardView: View {
    let store: FleetStore
    let selection: MenuSelectionModel
    let onOpenMonitor: (UUID) -> Void
    let onOpenImport: () -> Void
    let onAddManual: () -> Void

    private var selectedMachine: MachineState? {
        if let id = selection.selectedMachineID, let match = store.state(for: id) {
            return match
        }
        return store.machines.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.machines.isEmpty {
                emptyCard
            } else {
                if store.machines.count > 1 {
                    machineSwitcher
                }
                if let machine = selectedMachine {
                    machineCard(machine)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 344, alignment: .leading)
        .transaction { $0.animation = nil }
    }

    // MARK: - Empty State

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("macheens")
                        .font(.system(size: 13, weight: .semibold))
                    Text("No SSH machines added yet")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Button("Import ~/.ssh/config…", action: onOpenImport)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("Add Manually…", action: onAddManual)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - CodexBar-style Machine Switcher Strip

    private var machineSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(store.machines) { machine in
                    let isSelected = machine.id == selectedMachine?.id
                    Button {
                        selection.selectedMachineID = machine.id
                        store.refresh(machineID: machine.id)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(dotColor(for: machine))
                                .frame(width: 6, height: 6)
                            Text(machine.config.name)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(height: 26)
    }

    // MARK: - Selected Machine Card

    private func machineCard(_ machine: MachineState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Machine name + OS + freshness
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor(for: machine))
                        .frame(width: 7, height: 7)
                    Text(machine.config.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text((machine.telemetry?.os ?? .unknown).shortBadge)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 3))
                }

                Spacer()

                if let telemetry = machine.telemetry, machine.status.isOnline {
                    Text("\(RelativeTimeFormatter.shortElapsed(since: telemetry.collectedAt)) · \(telemetry.latencyMs)ms")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text(machine.status == .connecting ? "Connecting…" : "Offline")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }

            if let telemetry = machine.telemetry, machine.status.isOnline {
                // Telemetry Bars (CPU, RAM, Temperature, Battery/AC)
                VStack(spacing: 7) {
                    metricRow(
                        label: "CPU",
                        percent: telemetry.cpuPercent,
                        detail: cpuDetail(telemetry),
                        isAlert: telemetry.cpuPercent >= store.preferences.highCPUThreshold
                    )

                    metricRow(
                        label: "RAM",
                        percent: telemetry.memoryPercent,
                        detail: telemetry.formattedMemorySummary,
                        isAlert: telemetry.memoryPercent >= store.preferences.highRAMThreshold
                    )

                    // Always shown, so the open menu never has to resize between polls
                    metricRow(
                        label: "Temp",
                        percent: telemetry.temperatureCelsius ?? 0,
                        detail: telemetry.temperatureCelsius == nil ? "No sensor" : (telemetry.isHot ? "Hot" : ""),
                        isAlert: telemetry.isHot,
                        value: telemetry.formattedTemperature ?? "—"
                    )

                    powerRow(telemetry.power)
                }

                // Compact Top 4 Grouped Processes preview right in the menu card
                let topGroups = Array(ProcessGroup.group(telemetry.processes).prefix(4))
                if !topGroups.isEmpty {
                    Divider()
                        .opacity(0.5)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("TOP PROCESSES")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Monitor ↗") {
                                onOpenMonitor(machine.id)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        }

                        ForEach(topGroups) { group in
                            HStack(spacing: 6) {
                                HStack(spacing: 4) {
                                    Text(group.name)
                                        .font(.system(size: 11, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    if group.count > 1 {
                                        Text("×\(group.count)")
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(group.formattedCPU)
                                    .font(.system(size: 11, weight: group.totalCPUPercent >= 20 ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(group.totalCPUPercent >= 20 ? Color.orange : Color.primary)
                                    .frame(width: 48, alignment: .trailing)

                                Text(group.formattedMemory)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 54, alignment: .trailing)
                            }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(machine.lastError ?? "Connecting to \(machine.config.sshTarget)…")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    if let seen = machine.lastSeenAt {
                        Text("Last seen \(RelativeTimeFormatter.shortElapsed(since: seen))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func metricRow(label: String, percent: Double, detail: String, isAlert: Bool, value: String? = nil) -> some View {
        let clamped = min(100.0, max(0.0, percent))
        return VStack(spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(value ?? "\(Int(clamped.rounded()))%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isAlert ? Color.orange : Color.primary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 36, alignment: .trailing)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(isAlert ? Color.orange : Color.accentColor)
                        .frame(width: clamped > 0 ? max(3, geo.size.width * CGFloat(clamped / 100.0)) : 0)
                }
            }
            .frame(height: 5)
        }
    }

    private func powerRow(_ power: PowerState) -> some View {
        switch power {
        case .battery(let percent, let isCharging, let remaining):
            let isLow = percent <= 20 && !isCharging
            let detail = remaining ?? (isCharging ? "Charging" : "On battery")
            return AnyView(
                VStack(spacing: 3) {
                    HStack {
                        HStack(spacing: 4) {
                            Text("Battery")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            if isCharging {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.green)
                            }
                        }
                        Spacer()
                        Text(detail)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(isCharging ? Color.green : Color.secondary)
                        Text("\(percent)%")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isLow ? Color.orange : Color.primary)
                            .frame(width: 36, alignment: .trailing)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.12))
                            Capsule()
                                .fill(isLow ? Color.orange : Color.green)
                                .frame(width: max(3, geo.size.width * CGFloat(Double(percent) / 100.0)))
                        }
                    }
                    .frame(height: 5)
                }
            )
        case .acOnly:
            return AnyView(
                HStack {
                    Text("Power")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Label("AC · Desktop / Server", systemImage: "powerplug")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            )
        }
    }

    private func cpuDetail(_ telemetry: MachineTelemetry) -> String {
        var parts: [String] = []
        if let load = telemetry.loadAverage { parts.append("load \(load)") }
        if let cores = telemetry.coreCount { parts.append("\(cores)c") }
        return parts.joined(separator: " · ")
    }

    private func dotColor(for machine: MachineState) -> Color {
        switch machine.status {
        case .online:
            if machine.isElevated(
                cpuThreshold: store.preferences.highCPUThreshold,
                ramThreshold: store.preferences.highRAMThreshold
            ) {
                return .orange
            }
            return .green
        case .connecting:
            return .secondary
        case .reconnecting, .error:
            return .orange
        }
    }
}

@MainActor
@Observable
final class MenuSelectionModel {
    var selectedMachineID: UUID?
}
