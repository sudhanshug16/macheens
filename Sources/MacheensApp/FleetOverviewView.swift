import AppKit
import MacheensCore
import SwiftUI

struct FleetOverviewView: View {
    let store: FleetStore
    let onSelectMachine: (UUID) -> Void
    let onAddMachine: () -> Void
    let onImportSSHConfig: () -> Void
    let onEditMachine: (MachineConfig) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            VStack(spacing: 0) {
                header
                columnHeader
                rowsList(now: context.date)
                footer(now: context.date)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Text("macheens")
                    .font(Theme.sans(14, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.inkPrimary)

                liveBadge
            }

            Spacer()

            HStack(spacing: 6) {
                HeaderIconButton(
                    systemName: "arrow.clockwise",
                    help: "Refresh all machines",
                    isSpinning: store.isRefreshing
                ) {
                    store.refreshAll()
                }

                HeaderIconButton(
                    systemName: "square.and.arrow.down",
                    help: "Import from ~/.ssh/config"
                ) {
                    onImportSSHConfig()
                }

                HeaderIconButton(
                    systemName: "plus",
                    help: "Add SSH machine"
                ) {
                    onAddMachine()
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

    private var liveBadge: some View {
        let interval = store.preferences.defaultPollIntervalSeconds
        return HStack(spacing: 5) {
            Circle()
                .fill(store.onlineCount > 0 ? Theme.green : Theme.amber)
                .frame(width: 6, height: 6)
            Text("LIVE · \(interval)S")
                .font(Theme.mono(10, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(store.onlineCount > 0 ? Theme.greenText : Theme.amberText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(store.onlineCount > 0 ? Theme.greenBg : Theme.amberBg)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(store.onlineCount > 0 ? Theme.greenBorder : Theme.amberBorder, lineWidth: 1)
        )
    }

    private var columnHeader: some View {
        HStack(spacing: 8) {
            Text("MACHINE")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("CPU")
                .frame(width: 54, alignment: .trailing)
            Text("RAM")
                .frame(width: 54, alignment: .trailing)
            Text("PWR")
                .frame(width: 48, alignment: .trailing)
            Spacer().frame(width: 12)
        }
        .font(Theme.mono(10, weight: .medium))
        .tracking(0.6)
        .foregroundStyle(Theme.inkLabel)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private func rowsList(now: Date) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(store.machines) { machine in
                    FleetMachineRow(
                        machine: machine,
                        isElevated: machine.isElevated(
                            cpuThreshold: store.preferences.highCPUThreshold,
                            ramThreshold: store.preferences.highRAMThreshold
                        ),
                        now: now,
                        onSelect: { onSelectMachine(machine.id) },
                        onRetry: { store.refresh(machineID: machine.id) }
                    )
                    .contextMenu {
                        Button("Open Monitor Window") {
                            onSelectMachine(machine.id)
                        }
                        Button("Open SSH in Terminal") {
                            TerminalLauncher.openSSH(for: machine.config)
                        }
                        Button("Refresh Now") {
                            store.refresh(machineID: machine.id)
                        }
                        Divider()
                        Button("Edit Machine…") {
                            onEditMachine(machine.config)
                        }
                        Button("Remove", role: .destructive) {
                            store.removeMachine(id: machine.id)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 380)
        .background(Theme.surface)
    }

    private func footer(now: Date) -> some View {
        HStack {
            HStack(spacing: 5) {
                Text("\(store.onlineCount) of \(store.totalCount) online")
                    .font(Theme.mono(10, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)

                if let lastPoll = store.lastPollAt {
                    Text("·")
                        .font(Theme.mono(10))
                        .foregroundStyle(Theme.inkChevron)
                    Text("updated \(RelativeTimeFormatter.shortElapsed(since: lastPoll, now: now))")
                        .font(Theme.mono(10, weight: .regular))
                        .foregroundStyle(Theme.inkMuted)
                }
            }

            Spacer()

            HStack(spacing: 12) {
                Button("Settings") {
                    onOpenSettings()
                }
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.inkLabel)

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.inkLabel)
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

private struct FleetMachineRow: View {
    let machine: MachineState
    let isElevated: Bool
    let now: Date
    let onSelect: () -> Void
    let onRetry: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 5) {
                topLine
                bottomLine
            }
            .padding(.vertical, 10)
            .padding(.leading, isElevated ? 12 : 14)
            .padding(.trailing, 14)
            .background(rowBackground)
            .overlay(alignment: .leading) {
                if isElevated {
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(width: 2)
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Theme.borderSubtle)
                    .frame(height: 1)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var rowBackground: Color {
        if isElevated { return Theme.surfaceElevated }
        if !machine.status.isOnline, case .reconnecting = machine.status {
            return isHovering ? Theme.surfaceElevated : Theme.surfaceMutedRow
        }
        return isHovering ? Theme.surfaceElevated : Theme.surface
    }

    private var topLine: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                statusDot

                Text(machine.config.name)
                    .font(Theme.sans(13, weight: machine.status.isOnline ? .semibold : .medium))
                    .foregroundStyle(machine.status.isOnline ? Theme.inkPrimary : Theme.inkLabel)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text((machine.telemetry?.os ?? .unknown).shortBadge)
                    .font(Theme.mono(9, weight: .medium))
                    .foregroundStyle(Theme.inkLabel)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Theme.surfacePill)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let telemetry = machine.telemetry, machine.status.isOnline {
                metricCell(
                    percent: telemetry.cpuPercent,
                    isHot: isElevated && telemetry.cpuPercent >= 75
                )
                metricCell(
                    percent: telemetry.memoryPercent,
                    isHot: isElevated && telemetry.memoryPercent >= 85
                )
                powerCell(telemetry.power)
            } else {
                statusPill
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isElevated ? Theme.inkLabel : Theme.inkChevron)
                .frame(width: 12, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var statusDot: some View {
        switch machine.status {
        case .online:
            Circle()
                .fill(isElevated ? Theme.accent : Theme.green)
                .frame(width: 7, height: 7)
        case .connecting:
            Circle()
                .stroke(Theme.inkChevron, lineWidth: 1.5)
                .frame(width: 7, height: 7)
        case .reconnecting, .error:
            Circle()
                .stroke(Theme.amber, lineWidth: 1.5)
                .frame(width: 7, height: 7)
        }
    }

    private func metricCell(percent: Double, isHot: Bool) -> some View {
        let clamped = min(100.0, max(0.0, percent))
        return VStack(alignment: .trailing, spacing: 3) {
            Text("\(Int(clamped.rounded()))%")
                .font(Theme.mono(12, weight: isHot ? .semibold : .medium))
                .foregroundStyle(isHot ? Theme.accent : Theme.inkPrimary)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.barTrack)
                    Capsule()
                        .fill(isHot ? Theme.accent : Theme.barFillNeutral)
                        .frame(width: max(2, geo.size.width * CGFloat(clamped / 100.0)))
                }
            }
            .frame(width: 54, height: 3)
        }
        .frame(width: 54, alignment: .trailing)
    }

    private func powerCell(_ power: PowerState) -> some View {
        HStack(spacing: 3) {
            switch power {
            case .acOnly:
                Text("AC")
                    .font(Theme.mono(11, weight: .medium))
                    .foregroundStyle(Theme.inkMuted)
            case .battery(let percent, let isCharging, _):
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.green)
                    Text("\(percent)%")
                        .font(Theme.mono(11, weight: .medium))
                        .foregroundStyle(Theme.greenText)
                } else {
                    Image(systemName: percent <= 20 ? "battery.25percent" : "battery.75percent")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(percent <= 20 ? Theme.accent : Theme.inkLabel)
                    Text("\(percent)%")
                        .font(Theme.mono(11, weight: .medium))
                        .foregroundStyle(percent <= 20 ? Theme.accent : Theme.inkPrimary)
                }
            }
        }
        .frame(width: 48, alignment: .trailing)
    }

    private var statusPill: some View {
        let label: String
        let fg: Color
        let bg: Color
        let border: Color

        switch machine.status {
        case .connecting:
            label = "CONNECTING"
            fg = Theme.inkLabel
            bg = Theme.surfacePill
            border = Theme.border
        case .reconnecting, .error:
            label = "RECONNECTING"
            fg = Theme.amberText
            bg = Theme.amberBg
            border = Theme.amberBorder
        case .online:
            label = "ONLINE"
            fg = Theme.greenText
            bg = Theme.greenBg
            border = Theme.greenBorder
        }

        return Text(label)
            .font(Theme.mono(10, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(border, lineWidth: 1)
            )
    }

    private var bottomLine: some View {
        HStack {
            if let telemetry = machine.telemetry, machine.status.isOnline {
                if let top = telemetry.topCPUProcess {
                    Text("top · \(top.name) \(top.formattedCPU)")
                        .font(Theme.mono(10, weight: isElevated ? .medium : .regular))
                        .foregroundStyle(isElevated ? Theme.accentText : Theme.inkLabel)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(machine.config.sshTarget)
                        .font(Theme.mono(10))
                        .foregroundStyle(Theme.inkMuted)
                }

                Spacer()

                Text("\(telemetry.latencyMs)ms")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
            } else {
                let errText = machine.lastError ?? "connecting via ssh…"
                let seenText: String = {
                    if let seen = machine.lastSeenAt {
                        return " · last seen \(RelativeTimeFormatter.shortElapsed(since: seen, now: now))"
                    }
                    return ""
                }()
                Text("\(errText)\(seenText)")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                Button("retry") {
                    onRetry()
                }
                .buttonStyle(.plain)
                .font(Theme.mono(10, weight: .medium))
                .foregroundStyle(Theme.amberText)
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 20)
    }
}
