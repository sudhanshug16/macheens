import AppKit
import MacheensCore
import SwiftUI

struct NativeMenuBarContent: View {
    let store: FleetStore
    let updater: UpdateService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // Optional update banner item right at the top when a new release is ready
        if let release = updater.status.availableRelease {
            Button {
                Task { await updater.installAvailableUpdate() }
            } label: {
                Label(updateButtonTitle(for: release), systemImage: "arrow.down.circle.fill")
            }
            .disabled(updater.status.isBusy)

            Divider()
        }

        // Fleet status summary header
        if store.machines.isEmpty {
            Text("macheens — No machines configured")
            Divider()
            Button {
                openWindow(id: "import-ssh")
                AppWindowActivator.bringToFront()
            } label: {
                Label("Import from ~/.ssh/config…", systemImage: "square.and.arrow.down")
            }

            Button {
                openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: nil))
                AppWindowActivator.bringToFront()
            } label: {
                Label("Add Machine Manually…", systemImage: "plus")
            }
        } else {
            Text(fleetSummaryHeader)

            Divider()

            ForEach(store.machines) { machine in
                machineSubmenu(machine)
            }

            Divider()

            Button {
                store.refreshAll()
            } label: {
                Label("Refresh All", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r")

            Button {
                openWindow(id: "import-ssh")
                AppWindowActivator.bringToFront()
            } label: {
                Label("Import from ~/.ssh/config…", systemImage: "square.and.arrow.down")
            }

            Button {
                openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: nil))
                AppWindowActivator.bringToFront()
            } label: {
                Label("Add Machine…", systemImage: "plus")
            }
            .keyboardShortcut("n")
        }

        Divider()

        Button {
            openWindow(id: "settings")
            AppWindowActivator.bringToFront()
        } label: {
            Label("Settings…", systemImage: "gearshape")
        }
        .keyboardShortcut(",")

        Button {
            Task {
                await updater.checkForUpdates(userInitiated: true)
                if updater.status.availableRelease == nil {
                    openWindow(id: "settings")
                    AppWindowActivator.bringToFront()
                }
            }
        } label: {
            Label(checkUpdatesTitle, systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(updater.status.isBusy)

        Divider()

        Button("Quit macheens") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var fleetSummaryHeader: String {
        let base = "macheens · \(store.onlineCount) of \(store.totalCount) online"
        if let lastPoll = store.lastPollAt {
            return "\(base) · \(RelativeTimeFormatter.shortElapsed(since: lastPoll))"
        }
        return base
    }

    private func updateButtonTitle(for release: ReleaseInfo) -> String {
        switch updater.status {
        case .downloading: return "Downloading \(release.tagName)…"
        case .verifying: return "Verifying \(release.tagName)…"
        case .installing: return "Restarting with \(release.tagName)…"
        default:
            return updater.isRunningFromWritableAppBundle
                ? "Update to \(release.tagName) & Relaunch"
                : "Download \(release.tagName)…"
        }
    }

    private var checkUpdatesTitle: String {
        switch updater.status {
        case .checking: return "Checking for Updates…"
        case .available(let info): return "Update Ready (\(info.tagName))"
        default: return "Check for Updates…"
        }
    }

    private func machineSubmenu(_ machine: MachineState) -> some View {
        Menu {
            Button {
                openWindow(id: "machine-detail", value: machine.id)
                AppWindowActivator.bringToFront()
            } label: {
                Label("Open Monitor Window…", systemImage: "macwindow")
            }

            Button {
                TerminalLauncher.openSSH(for: machine.config)
            } label: {
                Label("Open SSH in Terminal", systemImage: "terminal")
            }

            Divider()

            if let telemetry = machine.telemetry, machine.status.isOnline {
                Text(metaLine(machine: machine, telemetry: telemetry))
                Text(cpuLine(telemetry))
                Text("RAM: \(Int(telemetry.memoryPercent.rounded()))% (\(telemetry.formattedMemorySummary))")
                Text(powerLine(telemetry.power))

                let topProcs = telemetry.sortedProcesses(by: .cpu, limit: 5)
                if !topProcs.isEmpty {
                    Divider()
                    Text("Top Processes")
                    ForEach(topProcs) { proc in
                        Button {
                            openWindow(id: "machine-detail", value: machine.id)
                            AppWindowActivator.bringToFront()
                        } label: {
                            Text("\(proc.name) — \(proc.formattedCPU) CPU · \(proc.formattedMemory)")
                        }
                    }
                }
            } else {
                Text(machine.lastError ?? "Connecting via SSH…")
                if let seen = machine.lastSeenAt {
                    Text("Last seen \(RelativeTimeFormatter.shortElapsed(since: seen))")
                }
            }

            Divider()

            Button {
                store.refresh(machineID: machine.id)
            } label: {
                Label("Refresh Now", systemImage: "arrow.clockwise")
            }

            Button {
                openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: machine.id))
                AppWindowActivator.bringToFront()
            } label: {
                Label("Edit Machine…", systemImage: "pencil")
            }

            Button(role: .destructive) {
                store.removeMachine(id: machine.id)
            } label: {
                Label("Remove Machine", systemImage: "trash")
            }
        } label: {
            Label(machineRowTitle(machine), systemImage: machineStatusSymbol(machine))
        }
    }

    private func machineRowTitle(_ machine: MachineState) -> String {
        if let telemetry = machine.telemetry, machine.status.isOnline {
            let cpu = Int(telemetry.cpuPercent.rounded())
            let ram = Int(telemetry.memoryPercent.rounded())
            let pwr: String = {
                switch telemetry.power {
                case .acOnly:
                    return "AC"
                case .battery(let percent, let charging, _):
                    return charging ? "⚡\(percent)%" : "🔋\(percent)%"
                }
            }()
            return "\(machine.config.name)  ·  CPU \(cpu)%  RAM \(ram)%  \(pwr)"
        }
        switch machine.status {
        case .connecting:
            return "\(machine.config.name)  ·  Connecting…"
        case .reconnecting, .error:
            return "\(machine.config.name)  ·  Offline"
        case .online:
            return machine.config.name
        }
    }

    private func machineStatusSymbol(_ machine: MachineState) -> String {
        switch machine.status {
        case .online:
            if machine.isElevated(
                cpuThreshold: store.preferences.highCPUThreshold,
                ramThreshold: store.preferences.highRAMThreshold
            ) {
                return "flame.fill"
            }
            return machine.telemetry?.os == .macOS ? "laptopcomputer" : "server.rack"
        case .connecting:
            return "ellipsis.circle"
        case .reconnecting, .error:
            return "exclamationmark.triangle"
        }
    }

    private func metaLine(machine: MachineState, telemetry: MachineTelemetry) -> String {
        var parts = [telemetry.osVersion, "\(telemetry.latencyMs)ms"]
        if let up = telemetry.uptime {
            parts.append("up \(up)")
        }
        return parts.joined(separator: " · ")
    }

    private func cpuLine(_ telemetry: MachineTelemetry) -> String {
        var extra: [String] = []
        if let load = telemetry.loadAverage { extra.append("load \(load)") }
        if let cores = telemetry.coreCount { extra.append("\(cores)c") }
        let suffix = extra.isEmpty ? "" : " (\(extra.joined(separator: " · ")))"
        return "CPU: \(Int(telemetry.cpuPercent.rounded()))%\(suffix)"
    }

    private func powerLine(_ power: PowerState) -> String {
        switch power {
        case .acOnly:
            return "Power: AC (Desktop / Server)"
        case .battery(let percent, let charging, let remaining):
            let detail = remaining ?? (charging ? "charging" : "on battery")
            return "Battery: \(percent)% (\(detail))"
        }
    }
}
