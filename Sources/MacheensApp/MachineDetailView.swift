import AppKit
import MacheensCore
import SwiftUI

struct MachineDetailWindowView: View {
    let store: FleetStore
    let machineID: UUID

    @State private var sortMode: ProcessSortMode = .cpu
    @State private var processFilter: String = ""
    @State private var isShowingEditSheet: Bool = false

    private var machine: MachineState? {
        store.state(for: machineID)
    }

    var body: some View {
        Group {
            if let machine {
                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    VStack(spacing: 0) {
                        header(machine: machine, now: context.date)
                        hostMetaBar(machine: machine)
                        if let telemetry = machine.telemetry {
                            telemetryStrip(machine: machine, telemetry: telemetry)
                            processesControlsBar(telemetry: telemetry)
                            processColumnHeader
                            processList(machine: machine, telemetry: telemetry)
                        } else {
                            disconnectedBody(machine: machine)
                        }
                        footer(machine: machine)
                    }
                    .background(Theme.surface)
                }
                .navigationTitle("\(machine.config.name) — macheens")
                .sheet(isPresented: $isShowingEditSheet) {
                    AddMachineView(
                        store: store,
                        editing: machine.config,
                        onClose: { isShowingEditSheet = false },
                        onOpenImport: {}
                    )
                    .frame(width: Theme.popoverWidth)
                    .preferredColorScheme(.light)
                }
            } else {
                VStack(spacing: 10) {
                    Text("Machine removed")
                        .font(Theme.sans(14, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                    Text("This host is no longer in your macheens fleet.")
                        .font(Theme.sans(12))
                        .foregroundStyle(Theme.inkLabel)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surface)
            }
        }
        .preferredColorScheme(.light)
        .onAppear {
            store.registerDetailWindow(machineID: machineID)
        }
        .onDisappear {
            store.unregisterDetailWindow(machineID: machineID)
        }
    }

    private func header(machine: MachineState, now: Date) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusDotColor(machine))
                    .frame(width: 8, height: 8)

                Text(machine.config.name)
                    .font(Theme.sans(16, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)

                Text((machine.telemetry?.os ?? .unknown).shortBadge)
                    .font(Theme.mono(10, weight: .medium))
                    .foregroundStyle(Theme.inkLabel)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Theme.surfacePill)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            Spacer()

            HStack(spacing: 10) {
                if let telemetry = machine.telemetry, machine.status.isOnline {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.green)
                            .frame(width: 6, height: 6)
                        Text("updated \(RelativeTimeFormatter.shortElapsed(since: telemetry.collectedAt, now: now)) · \(telemetry.latencyMs)ms")
                            .font(Theme.mono(10.5, weight: .medium))
                            .foregroundStyle(Theme.inkLabel)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.greenBg)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.greenBorder, lineWidth: 1))
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .stroke(Theme.amber, lineWidth: 1.5)
                            .frame(width: 6, height: 6)
                        Text("reconnecting")
                            .font(Theme.mono(10.5, weight: .medium))
                            .foregroundStyle(Theme.amberText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.amberBg)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.amberBorder, lineWidth: 1))
                }

                HeaderIconButton(systemName: "arrow.clockwise", help: "Refresh now") {
                    store.refresh(machineID: machine.id)
                }

                HeaderIconButton(systemName: "slider.horizontal.3", help: "Edit SSH host") {
                    isShowingEditSheet = true
                }

                Button {
                    TerminalLauncher.openSSH(for: machine.config)
                } label: {
                    HStack(spacing: 4) {
                        Text("Open SSH")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(Theme.sans(11.5, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func statusDotColor(_ machine: MachineState) -> Color {
        if !machine.status.isOnline { return Theme.amber }
        if machine.isElevated(
            cpuThreshold: store.preferences.highCPUThreshold,
            ramThreshold: store.preferences.highRAMThreshold
        ) {
            return Theme.accent
        }
        return Theme.green
    }

    private func hostMetaBar(machine: MachineState) -> some View {
        HStack {
            Text(machine.config.sshTarget)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.inkLabel)

            Spacer()

            if let telemetry = machine.telemetry {
                let right: String = {
                    if let uptime = telemetry.uptime {
                        return "\(telemetry.osVersion) · up \(uptime)"
                    }
                    return telemetry.osVersion
                }()
                Text(right)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func telemetryStrip(machine: MachineState, telemetry: MachineTelemetry) -> some View {
        let cpuHot = telemetry.cpuPercent >= store.preferences.highCPUThreshold
        let ramHot = telemetry.memoryPercent >= store.preferences.highRAMThreshold

        return HStack(spacing: 0) {
            // CPU
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("CPU")
                        .font(Theme.mono(10.5, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    if cpuHot {
                        Text("HIGH")
                            .font(Theme.mono(9.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Text("\(Int(telemetry.cpuPercent.rounded()))%")
                    .font(Theme.mono(26, weight: .semibold))
                    .foregroundStyle(cpuHot ? Theme.accent : Theme.inkPrimary)

                cpuSparkline(history: machine.cpuHistory, isHot: cpuHot)
                    .frame(height: 22)

                Text(cpuFooterText(telemetry))
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Theme.borderSubtle).frame(width: 1)
            }

            // RAM
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("RAM")
                        .font(Theme.mono(10.5, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    if ramHot {
                        Text("HIGH")
                            .font(Theme.mono(9.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Text("\(Int(telemetry.memoryPercent.rounded()))%")
                    .font(Theme.mono(26, weight: .semibold))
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
                    .frame(height: 6)
                    Spacer(minLength: 0)
                }
                .frame(height: 22)

                Text(telemetry.formattedMemorySummary)
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Theme.borderSubtle).frame(width: 1)
            }

            // Battery / Power
            VStack(alignment: .leading, spacing: 7) {
                Text(telemetry.power.isBattery ? "BATTERY" : "POWER")
                    .font(Theme.mono(10.5, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(Theme.inkLabel)

                switch telemetry.power {
                case .battery(let percent, let isCharging, let remaining):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(percent)%")
                            .font(Theme.mono(26, weight: .semibold))
                            .foregroundStyle(percent <= 20 && !isCharging ? Theme.accent : Theme.inkPrimary)
                        if isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.green)
                        }
                    }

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
                        .frame(height: 6)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 22)

                    Text(remaining ?? (isCharging ? "charging" : "on battery"))
                        .font(Theme.mono(10.5))
                        .foregroundStyle(isCharging ? Theme.greenText : Theme.inkMuted)

                case .acOnly:
                    Text("AC")
                        .font(Theme.mono(26, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary)

                    VStack {
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(Theme.barTrack)
                            .frame(height: 6)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 22)

                    Text("desktop / server")
                        .font(Theme.mono(10.5))
                        .foregroundStyle(Theme.inkMuted)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func cpuSparkline(history: [Double], isHot: Bool) -> some View {
        let slots = 20
        let padded: [Double] = {
            if history.count >= slots {
                return Array(history.suffix(slots))
            }
            return Array(repeating: 0, count: slots - history.count) + history
        }()

        return HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(Array(padded.enumerated()), id: \.offset) { idx, value in
                let normalized = min(1.0, max(0.10, value / 100.0))
                let barColor: Color = {
                    if value <= 0 { return Theme.barTrack }
                    if value >= store.preferences.highCPUThreshold { return Theme.accent }
                    if isHot && idx >= slots - 4 { return Theme.accentSoft }
                    return Color(hex: 0xB8C1CC)
                }()
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(barColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2, 22 * CGFloat(normalized)))
            }
        }
    }

    private func cpuFooterText(_ telemetry: MachineTelemetry) -> String {
        var parts: [String] = []
        if let load = telemetry.loadAverage {
            parts.append("load \(load)")
        }
        if let cores = telemetry.coreCount {
            parts.append("\(cores) cores")
        }
        return parts.isEmpty ? "live ssh" : parts.joined(separator: " · ")
    }

    private func filteredProcesses(_ telemetry: MachineTelemetry) -> [ProcessSnapshot] {
        let all = telemetry.sortedProcesses(by: sortMode, limit: 30)
        let q = processFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.name.lowercased().contains(q) || "\($0.pid)".contains(q) }
    }

    private func processesControlsBar(telemetry: MachineTelemetry) -> some View {
        let shown = filteredProcesses(telemetry).count
        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("PROCESSES")
                    .font(Theme.mono(10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.inkSecondary)
                Text("\(shown) shown")
                    .font(Theme.mono(10.5))
                    .foregroundStyle(Theme.inkMuted)
            }

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.inkMuted)
                TextField("Filter process or PID…", text: $processFilter)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(width: 150)
                if !processFilter.isEmpty {
                    Button {
                        processFilter = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.inkChevron)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Theme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.borderInput, lineWidth: 1))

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
                                .font(Theme.mono(10.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? Theme.inkPrimary : Theme.inkLabel)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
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
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var processColumnHeader: some View {
        HStack(spacing: 12) {
            Text("PROCESS")
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Theme.inkMuted)
            Text("PID")
                .frame(width: 64, alignment: .trailing)
                .foregroundStyle(Theme.inkMuted)
            Text(sortMode == .cpu ? "CPU ↓" : "CPU")
                .frame(width: 84, alignment: .trailing)
                .foregroundStyle(sortMode == .cpu ? Theme.inkPrimary : Theme.inkMuted)
            Text(sortMode == .ram ? "RAM ↓" : "RAM")
                .frame(width: 84, alignment: .trailing)
                .foregroundStyle(sortMode == .ram ? Theme.inkPrimary : Theme.inkMuted)
        }
        .font(Theme.mono(10, weight: .semibold))
        .tracking(0.6)
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Theme.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderSubtle).frame(height: 1)
        }
    }

    private func processList(machine: MachineState, telemetry: MachineTelemetry) -> some View {
        let rows = filteredProcesses(telemetry)
        let maxCPU = max(100.0, rows.map(\.cpuPercent).max() ?? 100.0)
        let maxMem = max(1, telemetry.memoryTotalBytes)

        return ScrollView {
            LazyVStack(spacing: 0) {
                if rows.isEmpty {
                    Text("No matching processes")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.inkMuted)
                        .padding(.vertical, 28)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, proc in
                        let isHot: Bool = {
                            switch sortMode {
                            case .cpu: return proc.cpuPercent >= 20.0 || (index == 0 && proc.cpuPercent >= 10.0)
                            case .ram: return Double(proc.memoryBytes) / Double(maxMem) >= 0.15
                            }
                        }()

                        HStack(spacing: 12) {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(isHot ? Theme.accent : Color.clear)
                                    .frame(width: 6, height: 6)
                                Text(proc.name)
                                    .font(Theme.mono(12, weight: isHot ? .semibold : .medium))
                                    .foregroundStyle(isHot ? Theme.inkPrimary : Theme.inkSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text("\(proc.pid)")
                                .font(Theme.mono(11))
                                .foregroundStyle(Theme.inkMuted)
                                .frame(width: 64, alignment: .trailing)

                            VStack(alignment: .trailing, spacing: 3) {
                                Text(proc.formattedCPU)
                                    .font(Theme.mono(12, weight: isHot && sortMode == .cpu ? .semibold : .medium))
                                    .foregroundStyle(isHot && sortMode == .cpu ? Theme.accent : Theme.inkSecondary)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.barTrack)
                                        Capsule()
                                            .fill(isHot && sortMode == .cpu ? Theme.accent : Theme.inkLabel)
                                            .frame(width: max(0, geo.size.width * CGFloat(min(1.0, proc.cpuPercent / maxCPU))))
                                    }
                                }
                                .frame(width: 84, height: 2.5)
                            }
                            .frame(width: 84, alignment: .trailing)

                            VStack(alignment: .trailing, spacing: 3) {
                                Text(proc.formattedMemory)
                                    .font(Theme.mono(12, weight: isHot && sortMode == .ram ? .semibold : .regular))
                                    .foregroundStyle(isHot && sortMode == .ram ? Theme.accent : Theme.inkLabel)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.barTrack)
                                        Capsule()
                                            .fill(isHot && sortMode == .ram ? Theme.accent : Theme.inkLabel)
                                            .frame(width: max(0, geo.size.width * CGFloat(min(1.0, Double(proc.memoryBytes) / Double(maxMem)))))
                                    }
                                }
                                .frame(width: 84, height: 2.5)
                            }
                            .frame(width: 84, alignment: .trailing)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8.5)
                        .background(isHot ? Theme.surfaceElevated : Theme.surface)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                        }
                        .contextMenu {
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func disconnectedBody(machine: MachineState) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "network.slash")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Theme.amber)
            Text(machine.lastError ?? "Connecting via SSH…")
                .font(Theme.mono(12, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            Button("Retry Now") {
                store.refresh(machineID: machine.id)
            }
            .buttonStyle(.plain)
            .font(Theme.sans(12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .background(Theme.surface)
    }

    private func footer(machine: MachineState) -> some View {
        HStack {
            Text("SSH multiplexed · live \(min(machine.config.pollIntervalSeconds, 3))s window poll")
                .font(Theme.mono(10.5))
                .foregroundStyle(Theme.inkLabel)

            Spacer()

            Text("Right-click a process to copy PID or name")
                .font(Theme.sans(10.5))
                .foregroundStyle(Theme.inkMuted)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}
