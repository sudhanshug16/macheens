import MacheensCore
import SwiftUI

struct MachineDetailView: View {
    let store: FleetStore
    let machine: MachineState
    let onBack: () -> Void
    let onEdit: () -> Void

    @State private var sortMode: ProcessSortMode = .cpu

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            VStack(spacing: 0) {
                header(now: context.date)
                hostMetaBar
                if let telemetry = machine.telemetry {
                    telemetryStrip(telemetry)
                    processesControlsBar(totalShown: min(10, telemetry.processes.count))
                    processColumnHeader
                    processList(telemetry)
                } else {
                    disconnectedBody
                }
                footer
            }
        }
    }

    private func header(now: Date) -> some View {
        HStack(spacing: 8) {
            HeaderIconButton(systemName: "chevron.left", help: "Back to Fleet", action: onBack)

            HStack(spacing: 6) {
                Text(machine.config.name)
                    .font(Theme.sans(14, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)

                Text((machine.telemetry?.os ?? .unknown).shortBadge)
                    .font(Theme.mono(9, weight: .medium))
                    .foregroundStyle(Theme.inkLabel)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Theme.surfacePill)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }

            Spacer()

            HStack(spacing: 8) {
                if let telemetry = machine.telemetry, machine.status.isOnline {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.green)
                            .frame(width: 6, height: 6)
                        Text("\(RelativeTimeFormatter.compactAge(since: telemetry.collectedAt, now: now)) · \(telemetry.latencyMs)ms")
                            .font(Theme.mono(10, weight: .medium))
                            .foregroundStyle(Theme.inkLabel)
                    }
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .stroke(Theme.amber, lineWidth: 1.5)
                            .frame(width: 6, height: 6)
                        Text("offline")
                            .font(Theme.mono(10, weight: .medium))
                            .foregroundStyle(Theme.amberText)
                    }
                }

                HeaderIconButton(systemName: "arrow.clockwise", help: "Refresh machine now") {
                    store.refresh(machineID: machine.id)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var hostMetaBar: some View {
        HStack {
            Text(machine.config.sshTarget)
                .font(Theme.mono(10))
                .foregroundStyle(Theme.inkLabel)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if let telemetry = machine.telemetry {
                let metaRight: String = {
                    if let uptime = telemetry.uptime {
                        return "\(telemetry.osVersion) · up \(uptime)"
                    }
                    return telemetry.osVersion
                }()
                Text(metaRight)
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Button("Edit") { onEdit() }
                    .buttonStyle(.plain)
                    .font(Theme.mono(10, weight: .medium))
                    .foregroundStyle(Theme.inkLabel)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func telemetryStrip(_ telemetry: MachineTelemetry) -> some View {
        let cpuHot = telemetry.cpuPercent >= store.preferences.highCPUThreshold
        let ramHot = telemetry.memoryPercent >= store.preferences.highRAMThreshold

        return HStack(spacing: 0) {
            // CPU Column
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("CPU")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    if cpuHot {
                        Text("HIGH")
                            .font(Theme.mono(9, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Text("\(Int(telemetry.cpuPercent.rounded()))%")
                    .font(Theme.mono(23, weight: .semibold))
                    .foregroundStyle(cpuHot ? Theme.accent : Theme.inkPrimary)

                cpuSparkline(history: machine.cpuHistory, isHot: cpuHot)
                    .frame(height: 16)

                Text(cpuFooterText(telemetry))
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            .padding(.leading, 14)
            .padding(.trailing, 11)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Theme.borderSubtle).frame(width: 1)
            }

            // RAM Column
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("RAM")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    if ramHot {
                        Text("HIGH")
                            .font(Theme.mono(9, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Text("\(Int(telemetry.memoryPercent.rounded()))%")
                    .font(Theme.mono(23, weight: .semibold))
                    .foregroundStyle(ramHot ? Theme.accent : Theme.inkPrimary)

                VStack {
                    Spacer(minLength: 0)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.barTrack)
                            Capsule()
                                .fill(ramHot ? Theme.accent : Theme.barFillNeutral)
                                .frame(width: max(3, geo.size.width * CGFloat(min(100, telemetry.memoryPercent) / 100.0)))
                        }
                    }
                    .frame(height: 5)
                    Spacer(minLength: 0)
                }
                .frame(height: 16)

                Text(telemetry.formattedMemorySummary)
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Theme.borderSubtle).frame(width: 1)
            }

            // Battery / Power Column
            VStack(alignment: .leading, spacing: 6) {
                Text(telemetry.power.isBattery ? "BATTERY" : "POWER")
                    .font(Theme.mono(10, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(Theme.inkLabel)

                switch telemetry.power {
                case .battery(let percent, let isCharging, let remaining):
                    Text("\(percent)%")
                        .font(Theme.mono(23, weight: .semibold))
                        .foregroundStyle(percent <= 20 && !isCharging ? Theme.accent : Theme.inkPrimary)

                    VStack {
                        Spacer(minLength: 0)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.barTrack)
                                Capsule()
                                    .fill(percent <= 20 && !isCharging ? Theme.accent : Theme.green)
                                    .frame(width: max(3, geo.size.width * CGFloat(Double(percent) / 100.0)))
                            }
                        }
                        .frame(height: 5)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 16)

                    Text(remaining ?? (isCharging ? "charging" : "on battery"))
                        .font(Theme.mono(10))
                        .foregroundStyle(isCharging ? Theme.greenText : Theme.inkMuted)
                        .lineLimit(1)

                case .acOnly:
                    Text("AC")
                        .font(Theme.mono(23, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary)

                    VStack {
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(Theme.barTrack)
                            .frame(height: 5)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 16)

                    Text("desktop / server")
                        .font(Theme.mono(10))
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 11)
            .padding(.trailing, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func cpuSparkline(history: [Double], isHot: Bool) -> some View {
        let slots = 10
        let padded: [Double] = {
            if history.count >= slots {
                return Array(history.suffix(slots))
            }
            return Array(repeating: 0, count: slots - history.count) + history
        }()

        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(padded.enumerated()), id: \.offset) { idx, value in
                let normalized = min(1.0, max(0.12, value / 100.0))
                let barColor: Color = {
                    if value <= 0 { return Theme.barTrack }
                    if value >= store.preferences.highCPUThreshold { return Theme.accent }
                    if isHot && idx >= slots - 3 { return Theme.accentSoft }
                    return Color(hex: 0xBCC5CF)
                }()
                RoundedRectangle(cornerRadius: 1)
                    .fill(barColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 16 * CGFloat(normalized)))
            }
        }
    }

    private func cpuFooterText(_ telemetry: MachineTelemetry) -> String {
        var parts: [String] = []
        if let load = telemetry.loadAverage {
            parts.append("load \(load)")
        }
        if let cores = telemetry.coreCount {
            parts.append("\(cores)c")
        }
        return parts.isEmpty ? "live ssh" : parts.joined(separator: " · ")
    }

    private func processesControlsBar(totalShown: Int) -> some View {
        HStack {
            HStack(spacing: 6) {
                Text("PROCESSES")
                    .font(Theme.mono(10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.inkSecondary)
                Text("top \(totalShown)")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
            }

            Spacer()

            HStack(spacing: 2) {
                ForEach(ProcessSortMode.allCases, id: \.self) { mode in
                    let active = sortMode == mode
                    Button {
                        sortMode = mode
                    } label: {
                        HStack(spacing: 4) {
                            if active {
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: 5, height: 5)
                            }
                            Text(mode.rawValue)
                                .font(Theme.mono(10, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? Theme.inkPrimary : Theme.inkLabel)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(active ? Theme.surfaceElevated : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .shadow(color: active ? Color.black.opacity(0.08) : .clear, radius: 1, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Theme.surfaceSegment)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var processColumnHeader: some View {
        HStack(spacing: 8) {
            Text("NAME")
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Theme.inkMuted)
            Text("PID")
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(Theme.inkMuted)
            Text(sortMode == .cpu ? "CPU ↓" : "CPU")
                .frame(width: 58, alignment: .trailing)
                .foregroundStyle(sortMode == .cpu ? Theme.inkPrimary : Theme.inkMuted)
            Text(sortMode == .ram ? "RAM ↓" : "RAM")
                .frame(width: 58, alignment: .trailing)
                .foregroundStyle(sortMode == .ram ? Theme.inkPrimary : Theme.inkMuted)
        }
        .font(Theme.mono(9, weight: .semibold))
        .tracking(0.6)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderSubtle).frame(height: 1)
        }
    }

    private func processList(_ telemetry: MachineTelemetry) -> some View {
        let rows = telemetry.sortedProcesses(by: sortMode, limit: 10)
        let maxCPU = max(100.0, rows.map(\.cpuPercent).max() ?? 100.0)
        let maxMem = max(1, telemetry.memoryTotalBytes)

        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, proc in
                    let isHot: Bool = {
                        switch sortMode {
                        case .cpu: return proc.cpuPercent >= 20.0 || (index == 0 && proc.cpuPercent >= 10.0)
                        case .ram: return Double(proc.memoryBytes) / Double(maxMem) >= 0.15
                        }
                    }()

                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isHot ? Theme.accent : Color.clear)
                                .frame(width: 5, height: 5)
                            Text(proc.name)
                                .font(Theme.mono(11, weight: isHot ? .semibold : .medium))
                                .foregroundStyle(isHot ? Theme.inkPrimary : Theme.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text("\(proc.pid)")
                            .font(Theme.mono(10))
                            .foregroundStyle(Theme.inkMuted)
                            .frame(width: 48, alignment: .trailing)

                        // CPU lane
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(proc.formattedCPU)
                                .font(Theme.mono(11, weight: isHot && sortMode == .cpu ? .semibold : .medium))
                                .foregroundStyle(isHot && sortMode == .cpu ? Theme.accent : Theme.inkSecondary)
                            if sortMode == .cpu {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.barTrack)
                                        Capsule()
                                            .fill(isHot ? Theme.accent : Theme.inkLabel)
                                            .frame(width: max(0, geo.size.width * CGFloat(min(1.0, proc.cpuPercent / maxCPU))))
                                    }
                                }
                                .frame(width: 58, height: 2)
                            }
                        }
                        .frame(width: 58, alignment: .trailing)

                        // RAM lane
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(proc.formattedMemory)
                                .font(Theme.mono(11, weight: isHot && sortMode == .ram ? .semibold : .regular))
                                .foregroundStyle(isHot && sortMode == .ram ? Theme.accent : Theme.inkLabel)
                            if sortMode == .ram {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.barTrack)
                                        Capsule()
                                            .fill(isHot ? Theme.accent : Theme.inkLabel)
                                            .frame(width: max(0, geo.size.width * CGFloat(min(1.0, Double(proc.memoryBytes) / Double(maxMem)))))
                                    }
                                }
                                .frame(width: 58, height: 2)
                            }
                        }
                        .frame(width: 58, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7.5)
                    .background(isHot ? Theme.surfaceElevated : Theme.surface)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                    }
                }
            }
        }
        .frame(maxHeight: 245)
        .background(Theme.surface)
    }

    private var disconnectedBody: some View {
        VStack(spacing: 10) {
            Image(systemName: "network.slash")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.amber)
            Text(machine.lastError ?? "Connecting via SSH…")
                .font(Theme.mono(11, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            Button("Retry Now") {
                store.refresh(machineID: machine.id)
            }
            .buttonStyle(.plain)
            .font(Theme.sans(12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
        .background(Theme.surface)
    }

    private var footer: some View {
        HStack {
            Text("SSH multiplexed · \(min(machine.config.pollIntervalSeconds, 3))s poll")
                .font(Theme.mono(10))
                .foregroundStyle(Theme.inkLabel)

            Spacer()

            HStack(spacing: 12) {
                Button("Edit") {
                    onEdit()
                }
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.inkLabel)

                Button {
                    TerminalLauncher.openSSH(for: machine.config)
                } label: {
                    HStack(spacing: 3) {
                        Text("Open SSH")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(Theme.sans(11, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}
