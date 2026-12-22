import AppKit
import MacheensCore
import SwiftUI

enum ProcessViewMode: String, CaseIterable, Identifiable {
    case grouped = "Grouped"
    case flat = "All PIDs"

    var id: String { rawValue }
}

struct PendingKillRequest: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let pids: [Int]

    var title: String {
        if pids.count == 1, let pid = pids.first {
            return "Stop \"\(label)\" (PID \(pid))?"
        }
        return "Stop \(pids.count) \"\(label)\" processes?"
    }

    var message: String {
        let pidList = pids.prefix(6).map(String.init).joined(separator: ", ")
        let suffix = pids.count > 6 ? "…" : ""
        return "Send a signal over SSH to PIDs: \(pidList)\(suffix). Quit (SIGTERM) asks processes to exit cleanly; Force Quit (SIGKILL) terminates immediately."
    }
}

struct MachineDetailWindowView: View {
    let store: FleetStore
    let machineID: UUID
    let onOpenEdit: (UUID) -> Void

    @State private var viewMode: ProcessViewMode = .grouped
    @State private var searchText: String = ""

    @State private var flatSortOrder: [KeyPathComparator<ProcessSnapshot>] = [
        .init(\.cpuPercent, order: .reverse)
    ]
    @State private var groupSortOrder: [KeyPathComparator<ProcessGroup>] = [
        .init(\.totalCPUPercent, order: .reverse)
    ]

    @State private var selectedPID: ProcessSnapshot.ID?
    @State private var selectedGroupID: ProcessGroup.ID?

    @State private var pendingKill: PendingKillRequest?
    @State private var isSendingSignal: Bool = false
    @State private var actionError: String?
    @State private var actionNotice: String?

    private var machine: MachineState? {
        store.state(for: machineID)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let machine {
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        VStack(spacing: 0) {
                            if let telemetry = machine.telemetry {
                                telemetryHeader(machine: machine, telemetry: telemetry, now: context.date)

                                if let actionError {
                                    feedbackBanner(text: actionError, isError: true) {
                                        self.actionError = nil
                                    }
                                } else if let actionNotice {
                                    feedbackBanner(text: actionNotice, isError: false) {
                                        self.actionNotice = nil
                                    }
                                }

                                Divider()

                                switch viewMode {
                                case .grouped:
                                    groupedProcessTable(machine: machine, telemetry: telemetry)
                                case .flat:
                                    flatProcessTable(machine: machine, telemetry: telemetry)
                                }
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
                        ToolbarItem(placement: .automatic) {
                            Picker("Process View", selection: $viewMode) {
                                ForEach(ProcessViewMode.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 152)
                        }

                        ToolbarItemGroup(placement: .primaryAction) {
                            Button {
                                if let req = selectedKillRequest(for: machine) {
                                    pendingKill = req
                                }
                            } label: {
                                Label("Stop Process", systemImage: "xmark.octagon")
                            }
                            .help("Stop or Force Quit selected process")
                            .disabled(selectedKillRequest(for: machine) == nil || isSendingSignal)

                            Button {
                                store.refresh(machineID: machine.id)
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                            }
                            .help("Refresh telemetry now")

                            Button {
                                onOpenEdit(machine.id)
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
                    .confirmationDialog(
                        pendingKill?.title ?? "Stop Process?",
                        isPresented: Binding(
                            get: { pendingKill != nil },
                            set: { if !$0 { pendingKill = nil } }
                        ),
                        presenting: pendingKill
                    ) { request in
                        Button("Quit (SIGTERM)") {
                            executeKill(request: request, signal: .terminate, machineID: machine.id)
                        }
                        Button("Force Quit (SIGKILL)", role: .destructive) {
                            executeKill(request: request, signal: .kill, machineID: machine.id)
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: { request in
                        Text(request.message)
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
    }

    // MARK: - Selection & Kill Helpers

    private func selectedKillRequest(for machine: MachineState) -> PendingKillRequest? {
        guard let telemetry = machine.telemetry else { return nil }
        switch viewMode {
        case .grouped:
            guard let id = selectedGroupID,
                  let group = filteredGroups(telemetry).first(where: { $0.id == id }) else {
                return nil
            }
            return PendingKillRequest(label: group.name, pids: group.pids)
        case .flat:
            guard let pid = selectedPID,
                  let proc = telemetry.processes.first(where: { $0.pid == pid }) else {
                return nil
            }
            return PendingKillRequest(label: proc.name, pids: [proc.pid])
        }
    }

    private func executeKill(request: PendingKillRequest, signal: ProcessSignal, machineID: UUID) {
        actionError = nil
        actionNotice = nil
        isSendingSignal = true

        Task {
            do {
                try await store.stopProcesses(pids: request.pids, signal: signal, on: machineID)
                await MainActor.run {
                    isSendingSignal = false
                    let verb = signal == .kill ? "Sent SIGKILL" : "Sent SIGTERM"
                    actionNotice = request.pids.count == 1
                        ? "\(verb) to \(request.label) (PID \(request.pids[0]))"
                        : "\(verb) to \(request.pids.count) \(request.label) processes"
                }
            } catch {
                await MainActor.run {
                    isSendingSignal = false
                    actionError = "Failed to stop \(request.label): \(error.localizedDescription)"
                }
            }
        }
    }

    private func feedbackBanner(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.orange : Color.green)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background((isError ? Color.orange : Color.green).opacity(0.12))
    }

    // MARK: - Telemetry Header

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

                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Temp", systemImage: "thermometer.medium")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if telemetry.isHot {
                                Text("HOT")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Text(telemetry.formattedTemperature ?? "—")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(
                                telemetry.isHot ? .orange : (telemetry.temperatureCelsius == nil ? .secondary : .primary)
                            )

                        ProgressView(value: min(100, max(0, telemetry.temperatureCelsius ?? 0)), total: 100)
                            .tint(telemetry.isHot ? .orange : .accentColor)
                            .frame(height: 18)

                        Text(telemetry.temperatureCelsius == nil ? "No sensor" : "Hottest CPU sensor")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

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
                HStack(spacing: 6) {
                    if machine.status.isOnline {
                        Circle()
                            .fill(.green)
                            .frame(width: 7, height: 7)
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Text(
                        machine.status.isOnline
                            ? "Live · updated \(RelativeTimeFormatter.shortElapsed(since: telemetry.collectedAt, now: now)) · \(telemetry.latencyMs)ms SSH"
                            : "Reconnecting…"
                    )
                    .font(.caption)
                    .foregroundStyle(machine.status.isOnline ? Color.secondary : Color.orange)
                }

                Spacer()

                let summary: String = {
                    switch viewMode {
                    case .grouped:
                        return "\(filteredGroups(telemetry).count) groups (\(filteredProcesses(telemetry).count) processes) · polling every \(min(machine.config.pollIntervalSeconds, 3))s"
                    case .flat:
                        return "\(filteredProcesses(telemetry).count) processes · polling every \(min(machine.config.pollIntervalSeconds, 3))s"
                    }
                }()
                Text(summary)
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

    // MARK: - Filtering & Grouping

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
        return filtered.sorted(using: flatSortOrder)
    }

    private func filteredGroups(_ telemetry: MachineTelemetry) -> [ProcessGroup] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = ProcessGroup.group(telemetry.processes)
        let filtered: [ProcessGroup]
        if q.isEmpty {
            filtered = groups
        } else {
            filtered = groups.filter { group in
                group.name.lowercased().contains(q)
                    || group.pids.contains(where: { "\($0)".contains(q) })
            }
        }
        return filtered.sorted(using: groupSortOrder)
    }

    // MARK: - Grouped Process Table

    private func groupedProcessTable(machine: MachineState, telemetry: MachineTelemetry) -> some View {
        let rows = filteredGroups(telemetry)
        return Table(rows, selection: $selectedGroupID, sortOrder: $groupSortOrder) {
            TableColumn("Process", value: \.name) { group in
                HStack(spacing: 6) {
                    if group.totalCPUPercent >= 20 {
                        Circle()
                            .fill(.orange)
                            .frame(width: 6, height: 6)
                    }
                    Text(group.name)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(1)
                    if group.count > 1 {
                        Text("×\(group.count)")
                            .font(.system(.caption2, design: .monospaced).weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }
            .width(min: 180, ideal: 250)

            TableColumn("PIDs", value: \.count) { group in
                Text(group.pidSummary)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 66, ideal: 82, max: 100)

            TableColumn("CPU", value: \.totalCPUPercent) { group in
                Text(group.formattedCPU)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(group.totalCPUPercent >= 20 ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 68, ideal: 82, max: 105)

            TableColumn("Memory", value: \.totalMemoryBytes) { group in
                Text(group.formattedMemory)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 76, ideal: 90, max: 115)

            TableColumn("") { group in
                Button {
                    pendingKill = PendingKillRequest(label: group.name, pids: group.pids)
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(group.count == 1 ? "Stop \(group.name)" : "Stop all \(group.count) \(group.name) processes")
                .disabled(isSendingSignal)
            }
            .width(24)
        }
        .contextMenu(forSelectionType: ProcessGroup.ID.self) { selected in
            if let id = selected.first, let group = rows.first(where: { $0.id == id }) {
                Button {
                    pendingKill = PendingKillRequest(label: group.name, pids: group.pids)
                } label: {
                    Label(
                        group.count == 1 ? "Stop Process…" : "Stop All \(group.count) Processes…",
                        systemImage: "xmark.octagon"
                    )
                }

                if group.count > 1 {
                    Button("Inspect Individual PIDs") {
                        searchText = group.name
                        viewMode = .flat
                    }
                }

                Divider()

                Button("Copy Process Name") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(group.name, forType: .string)
                }
                Button("Copy PID\(group.count > 1 ? "s" : "")") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(group.pids.map(String.init).joined(separator: " "), forType: .string)
                }
                Divider()
                Button("Open SSH in Terminal") {
                    TerminalLauncher.openSSH(for: machine.config)
                }
            }
        }
    }

    // MARK: - Individual PIDs Process Table

    private func flatProcessTable(machine: MachineState, telemetry: MachineTelemetry) -> some View {
        let rows = filteredProcesses(telemetry)
        return Table(rows, selection: $selectedPID, sortOrder: $flatSortOrder) {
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
            .width(min: 180, ideal: 250)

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
                    .foregroundStyle(proc.cpuPercent >= 20 ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 68, ideal: 82, max: 105)

            TableColumn("Memory", value: \.memoryBytes) { proc in
                Text(proc.formattedMemory)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 76, ideal: 90, max: 115)

            TableColumn("") { proc in
                Button {
                    pendingKill = PendingKillRequest(label: proc.name, pids: [proc.pid])
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Stop \(proc.name) (PID \(proc.pid))")
                .disabled(isSendingSignal)
            }
            .width(24)
        }
        .contextMenu(forSelectionType: ProcessSnapshot.ID.self) { selected in
            if let pid = selected.first, let proc = telemetry.processes.first(where: { $0.pid == pid }) {
                Button {
                    pendingKill = PendingKillRequest(label: proc.name, pids: [proc.pid])
                } label: {
                    Label("Stop Process (PID \(proc.pid))…", systemImage: "xmark.octagon")
                }

                Divider()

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
