import MacheensCore
import ServiceManagement
import SwiftUI

struct SettingsWindowView: View {
    let store: FleetStore
    let updater: UpdateService

    @Environment(\.openWindow) private var openWindow
    @State private var launchAtLogin: Bool = false
    @State private var menuBarStyle: MenuBarStyle = .onlineCount
    @State private var defaultPoll: Int = 5
    @State private var autoCheckUpdates: Bool = true

    private let pollOptions = [2, 5, 10, 30]

    var body: some View {
        Form {
            Section("Menu Bar & Polling") {
                Picker("Status Bar Style", selection: $menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .onChange(of: menuBarStyle) { _, _ in commitPreferences() }

                Picker("Default Poll Interval", selection: $defaultPoll) {
                    ForEach(pollOptions, id: \.self) { seconds in
                        Text("\(seconds) seconds").tag(seconds)
                    }
                }
                .onChange(of: defaultPoll) { _, _ in commitPreferences() }

                Toggle("Launch macheens at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }
            }

            Section("Updates") {
                LabeledContent("Current Version") {
                    Text("v\(updater.currentVersionString)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text(updateStatusLine)
                        .font(.caption)
                        .foregroundStyle(updateStatusColor)
                    Spacer()
                    if let release = updater.status.availableRelease, !updater.status.isBusy {
                        Button(updater.isRunningFromWritableAppBundle ? "Update to \(release.tagName)" : "Download \(release.tagName)") {
                            Task { await updater.installAvailableUpdate() }
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button(updater.status.isBusy ? "Working…" : "Check for Updates") {
                            Task { await updater.checkForUpdates(userInitiated: true) }
                        }
                        .disabled(updater.status.isBusy)
                    }
                }

                Toggle("Check GitHub Releases automatically", isOn: $autoCheckUpdates)
                    .onChange(of: autoCheckUpdates) { _, enabled in
                        commitPreferences()
                        if enabled {
                            updater.startPeriodicChecks()
                        } else {
                            updater.stopPeriodicChecks()
                        }
                    }
            }

            Section {
                if store.machines.isEmpty {
                    Text("No machines added yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.machines) { machine in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(machine.config.name)
                                    .fontWeight(.medium)
                                Text(machine.config.sshTarget)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Monitor") {
                                openWindow(id: "machine-detail", value: machine.id)
                                AppWindowActivator.bringToFront()
                            }
                            Button("Edit") {
                                openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: machine.id))
                                AppWindowActivator.bringToFront()
                            }
                        }
                    }
                }

                HStack {
                    Button("Import from ~/.ssh/config…") {
                        openWindow(id: "import-ssh")
                        AppWindowActivator.bringToFront()
                    }
                    Spacer()
                    Button("Add Machine…") {
                        openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: nil))
                        AppWindowActivator.bringToFront()
                    }
                }
            } header: {
                Text("Machines (\(store.machines.count))")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            menuBarStyle = store.preferences.menuBarStyle
            defaultPoll = store.preferences.defaultPollIntervalSeconds
            autoCheckUpdates = store.preferences.autoCheckForUpdates
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private var updateStatusLine: String {
        switch updater.status {
        case .idle: return "Checks GitHub Releases (sudhanshug16/macheens)"
        case .checking: return "Checking GitHub Releases…"
        case .upToDate(let date): return "Up to date · checked \(RelativeTimeFormatter.shortElapsed(since: date))"
        case .available(let release): return "\(release.tagName) ready to install"
        case .downloading(let release): return "Downloading \(release.tagName)…"
        case .verifying: return "Verifying SHA-256 & Developer ID signature…"
        case .installing(let release): return "Installing \(release.tagName) & restarting…"
        case .failed(let message): return "Update failed: \(message)"
        }
    }

    private var updateStatusColor: Color {
        switch updater.status {
        case .available: return .orange
        case .upToDate: return .green
        case .failed: return .orange
        default: return .secondary
        }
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
