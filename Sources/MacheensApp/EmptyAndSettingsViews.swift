import AppKit
import MacheensCore
import ServiceManagement
import SwiftUI

struct EmptyFleetView: View {
    let onImportSSHConfig: () -> Void
    let onAddManual: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Text("macheens")
                        .font(Theme.sans(14, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.inkPrimary)

                    Text("NO HOSTS")
                        .font(Theme.mono(10, weight: .medium))
                        .foregroundStyle(Theme.inkMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.surfacePill)
                        .clipShape(Capsule())
                }

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.inkLabel)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surfaceElevated)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.border).frame(height: 1)
            }

            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Theme.surfaceElevated)
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    ServerGlyphView(size: 20, strokeColor: Theme.inkPrimary, bottomDotColor: Theme.accent)
                }

                VStack(spacing: 5) {
                    Text("Watch your Mac & Linux hosts")
                        .font(Theme.sans(14, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)

                    Text("Poll real-time CPU, RAM, battery, and active processes quietly over SSH.")
                        .font(Theme.sans(12))
                        .foregroundStyle(Theme.inkLabel)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 280)

                VStack(spacing: 8) {
                    Button(action: onImportSSHConfig) {
                        Text("Import from ~/.ssh/config")
                            .font(Theme.sans(12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(Theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)

                    Button(action: onAddManual) {
                        Text("Add Host Manually")
                            .font(Theme.sans(12, weight: .medium))
                            .foregroundStyle(Theme.inkPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(Theme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Theme.borderInput, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 24)
            .background(Theme.surface)
        }
    }
}

struct SettingsView: View {
    let store: FleetStore
    let updater: UpdateService
    let onBack: () -> Void
    let onEditMachine: (MachineConfig) -> Void
    let onImportSSHConfig: () -> Void

    @State private var launchAtLogin: Bool = false
    @State private var menuBarStyle: MenuBarStyle = .onlineCount
    @State private var defaultPoll: Int = 5
    @State private var autoCheckUpdates: Bool = true

    private let pollOptions = [2, 5, 10, 30]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    HeaderIconButton(systemName: "chevron.left", help: "Back to Fleet", action: onBack)
                    Text("Settings")
                        .font(Theme.sans(14, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.inkPrimary)
                }
                Spacer()
                Text("v\(updater.currentVersionString)")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Theme.surfaceElevated)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.border).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Updates Section
                    VStack(alignment: .leading, spacing: 6) {
                        Text("UPDATES")
                            .font(Theme.mono(10, weight: .medium))
                            .tracking(0.5)
                            .foregroundStyle(Theme.inkLabel)

                        VStack(spacing: 0) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("macheens v\(updater.currentVersionString)")
                                        .font(Theme.mono(11.5, weight: .semibold))
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(updateStatusLine)
                                        .font(Theme.sans(10.5))
                                        .foregroundStyle(updateStatusColor)
                                        .lineLimit(2)
                                }

                                Spacer()

                                if let release = updater.status.availableRelease, !updater.status.isBusy {
                                    Button {
                                        Task { await updater.installAvailableUpdate() }
                                    } label: {
                                        Text(updater.isRunningFromWritableAppBundle ? "Update \(release.tagName)" : "Download")
                                            .font(Theme.sans(11, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .frame(height: 26)
                                            .background(Theme.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Button {
                                        Task { await updater.checkForUpdates(userInitiated: true) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if updater.status.isBusy {
                                                ProgressView().controlSize(.mini)
                                            }
                                            Text(updater.status.isBusy ? "Working…" : "Check Now")
                                                .font(Theme.sans(11, weight: .medium))
                                                .foregroundStyle(Theme.inkPrimary)
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(height: 26)
                                        .background(Theme.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.borderInput, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(updater.status.isBusy)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(Theme.surfaceElevated)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                            }

                            HStack {
                                Text("Check GitHub Releases automatically")
                                    .font(Theme.sans(11.5))
                                    .foregroundStyle(Theme.inkSecondary)
                                Spacer()
                                Toggle("", isOn: $autoCheckUpdates)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .onChange(of: autoCheckUpdates) { _, enabled in
                                        commitPreferences()
                                        if enabled {
                                            updater.startPeriodicChecks()
                                        } else {
                                            updater.stopPeriodicChecks()
                                        }
                                    }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Theme.surfaceElevated)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    }

                    // Menu Bar Indicator style
                    VStack(alignment: .leading, spacing: 6) {
                        Text("MENU BAR INDICATOR")
                            .font(Theme.mono(10, weight: .medium))
                            .tracking(0.5)
                            .foregroundStyle(Theme.inkLabel)

                        VStack(spacing: 0) {
                            ForEach(Array(MenuBarStyle.allCases.enumerated()), id: \.element.id) { idx, style in
                                let selected = menuBarStyle == style
                                Button {
                                    menuBarStyle = style
                                    commitPreferences()
                                } label: {
                                    HStack {
                                        HStack(spacing: 8) {
                                            Circle()
                                                .fill(selected ? Theme.accent : Color.clear)
                                                .frame(width: 6, height: 6)
                                                .overlay(
                                                    Circle()
                                                        .stroke(selected ? Theme.accent : Theme.borderInput, lineWidth: 1)
                                                )
                                            Text(style.title)
                                                .font(Theme.sans(12, weight: selected ? .semibold : .regular))
                                                .foregroundStyle(Theme.inkPrimary)
                                        }
                                        Spacer()
                                        menuBarPreviewPill(style)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Theme.surfaceElevated)
                                    .overlay(alignment: .bottom) {
                                        if idx < MenuBarStyle.allCases.count - 1 {
                                            Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    }

                    // Default Poll Interval
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DEFAULT POLL INTERVAL")
                            .font(Theme.mono(10, weight: .medium))
                            .tracking(0.5)
                            .foregroundStyle(Theme.inkLabel)

                        HStack(spacing: 2) {
                            ForEach(pollOptions, id: \.self) { seconds in
                                let selected = defaultPoll == seconds
                                Button {
                                    defaultPoll = seconds
                                    commitPreferences()
                                } label: {
                                    Text("\(seconds)s")
                                        .font(Theme.mono(11, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? Theme.inkPrimary : Theme.inkLabel)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 26)
                                        .background(selected ? Theme.surfaceElevated : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: 1, y: 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(Theme.surfaceSegment)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }

                    // Launch at Login
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Launch at login")
                                .font(Theme.sans(12, weight: .medium))
                                .foregroundStyle(Theme.inkPrimary)
                            Text("Start macheens quietly in the menu bar")
                                .font(Theme.sans(10))
                                .foregroundStyle(Theme.inkMuted)
                        }
                        Spacer()
                        Toggle("", isOn: $launchAtLogin)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .onChange(of: launchAtLogin) { _, enabled in
                                updateLaunchAtLogin(enabled)
                            }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.border, lineWidth: 1)
                    )

                    // Hosts quick manage
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("CONFIGURED HOSTS")
                                .font(Theme.mono(10, weight: .medium))
                                .tracking(0.5)
                                .foregroundStyle(Theme.inkLabel)
                            Spacer()
                            Button("Import ~/.ssh/config", action: onImportSSHConfig)
                                .buttonStyle(.plain)
                                .font(Theme.mono(10, weight: .medium))
                                .foregroundStyle(Theme.accentText)
                        }

                        if !store.machines.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(store.machines.enumerated()), id: \.element.id) { idx, machine in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(machine.config.name)
                                                .font(Theme.sans(12, weight: .medium))
                                                .foregroundStyle(Theme.inkPrimary)
                                            Text(machine.config.sshTarget)
                                                .font(Theme.mono(10))
                                                .foregroundStyle(Theme.inkMuted)
                                        }
                                        Spacer()
                                        Button("Edit") {
                                            onEditMachine(machine.config)
                                        }
                                        .buttonStyle(.plain)
                                        .font(Theme.sans(11, weight: .medium))
                                        .foregroundStyle(Theme.inkLabel)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Theme.surfaceElevated)
                                    .overlay(alignment: .bottom) {
                                        if idx < store.machines.count - 1 {
                                            Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                                        }
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(14)
            }
            .frame(maxHeight: 440)
            .background(Theme.surface)
        }
        .onAppear {
            menuBarStyle = store.preferences.menuBarStyle
            defaultPoll = store.preferences.defaultPollIntervalSeconds
            autoCheckUpdates = store.preferences.autoCheckForUpdates
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private var updateStatusLine: String {
        switch updater.status {
        case .idle: return "Checks GitHub Releases"
        case .checking: return "Checking GitHub Releases…"
        case .upToDate(let date): return "Up to date · checked \(RelativeTimeFormatter.shortElapsed(since: date))"
        case .available(let release): return "\(release.tagName) ready to install"
        case .downloading(let release): return "Downloading \(release.tagName)…"
        case .verifying: return "Verifying SHA-256 & signature…"
        case .installing(let release): return "Installing \(release.tagName) & restarting…"
        case .failed(let message): return "Update failed: \(message)"
        }
    }

    private var updateStatusColor: Color {
        switch updater.status {
        case .available: return Theme.accentText
        case .upToDate: return Theme.greenText
        case .failed: return Theme.amberText
        default: return Theme.inkMuted
        }
    }

    private func menuBarPreviewPill(_ style: MenuBarStyle) -> some View {
        HStack(spacing: 5) {
            ServerGlyphView(
                size: 12,
                strokeColor: Theme.inkPrimary,
                bottomDotColor: style == .peakLoad ? Theme.accent : Theme.green
            )
            switch style {
            case .onlineCount:
                Text("5/5")
                    .font(Theme.mono(10, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                Circle().fill(Theme.green).frame(width: 5, height: 5)
            case .peakLoad:
                Text("78%")
                    .font(Theme.mono(10, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Circle().fill(Theme.accent).frame(width: 5, height: 5)
            case .iconOnly:
                EmptyView()
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.surfacePill)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func commitPreferences() {
        var prefs = store.preferences
        prefs.menuBarStyle = menuBarStyle
        prefs.defaultPollIntervalSeconds = defaultPoll
        prefs.autoCheckForUpdates = autoCheckUpdates
        store.savePreferences(prefs)
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
