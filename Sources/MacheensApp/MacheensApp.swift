import AppKit
import MacheensCore
import SwiftUI

enum PopoverRoute: Equatable {
    case fleet
    case importSSHConfig
    case add(editing: MachineConfig?)
    case settings
}

@main
struct MacheensApp: App {
    @State private var store: FleetStore
    @State private var updater: UpdateService
    @State private var route: PopoverRoute = .fleet

    init() {
        // Keep app out of the Dock even when run directly via `swift run`
        NSApplication.shared.setActivationPolicy(.accessory)
        let fleetStore = FleetStore()
        _store = State(initialValue: fleetStore)
        _updater = State(initialValue: UpdateService(autoCheckEnabled: fleetStore.preferences.autoCheckForUpdates))
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store, updater: updater, route: $route)
                .frame(width: Theme.popoverWidth)
                .background(Theme.surface)
                .preferredColorScheme(.light)
                .onAppear {
                    store.isPopoverOpen = true
                }
                .onDisappear {
                    store.isPopoverOpen = false
                }
        } label: {
            MenuBarStatusLabel(store: store, updater: updater)
        }
        .menuBarExtraStyle(.window)

        // Dedicated pop-out window for inspecting a machine & its top processes
        WindowGroup(id: "machine-detail", for: UUID.self) { $machineID in
            if let machineID {
                MachineDetailWindowView(store: store, machineID: machineID)
                    .frame(minWidth: 500, minHeight: 420)
            } else {
                Text("Select a machine from the macheens menu bar.")
                    .font(Theme.sans(13))
                    .foregroundStyle(Theme.inkLabel)
                    .frame(width: 360, height: 180)
            }
        }
        .defaultSize(width: 600, height: 520)
    }
}

struct MenuBarStatusLabel: View {
    let store: FleetStore
    let updater: UpdateService

    private var statusColor: Color {
        if store.totalCount == 0 {
            return .secondary
        }
        if store.hasElevatedMachine {
            return Theme.accent
        }
        if store.hasOfflineMachine {
            return Theme.amber
        }
        return Theme.green
    }

    private var labelText: String? {
        guard store.totalCount > 0 else { return nil }
        switch store.preferences.menuBarStyle {
        case .iconOnly:
            return nil
        case .onlineCount:
            return "\(store.onlineCount)/\(store.totalCount)"
        case .peakLoad:
            if store.hasElevatedMachine {
                return "\(store.peakCPUPercent)%"
            }
            return "\(store.onlineCount)/\(store.totalCount)"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "server.rack")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 12, weight: .medium))

            if let text = labelText {
                Text(text)
                    .font(Theme.mono(11, weight: .semibold))
            }

            if store.totalCount > 0 {
                Image(systemName: store.hasOfflineMachine && !store.hasElevatedMachine ? "circle" : "circle.fill")
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(statusColor)
            }
        }
    }
}

struct PopoverRootView: View {
    let store: FleetStore
    let updater: UpdateService
    @Binding var route: PopoverRoute
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if let release = updater.bannerRelease {
                UpdateBannerView(updater: updater, release: release)
            }

            switch route {
            case .fleet:
                if store.machines.isEmpty {
                    EmptyFleetView(
                        onImportSSHConfig: { route = .importSSHConfig },
                        onAddManual: { route = .add(editing: nil) }
                    )
                } else {
                    FleetOverviewView(
                        store: store,
                        onSelectMachine: { id in
                            openMachineWindow(id: id)
                        },
                        onAddMachine: { route = .add(editing: nil) },
                        onImportSSHConfig: { route = .importSSHConfig },
                        onEditMachine: { config in route = .add(editing: config) },
                        onOpenSettings: { route = .settings }
                    )
                }

            case .importSSHConfig:
                SSHConfigImportView(
                    store: store,
                    onBack: { route = .fleet },
                    onAddManual: { route = .add(editing: nil) }
                )

            case .add(let editing):
                AddMachineView(
                    store: store,
                    editing: editing,
                    onClose: { route = .fleet },
                    onOpenImport: { route = .importSSHConfig }
                )

            case .settings:
                SettingsView(
                    store: store,
                    updater: updater,
                    onBack: { route = .fleet },
                    onEditMachine: { config in route = .add(editing: config) },
                    onImportSSHConfig: { route = .importSSHConfig }
                )
            }
        }
    }

    private func openMachineWindow(id: UUID) {
        openWindow(id: "machine-detail", value: id)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct UpdateBannerView: View {
    let updater: UpdateService
    let release: ReleaseInfo

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.accent)
                .frame(width: 6, height: 6)

            Text(bannerLabel)
                .font(Theme.mono(10.5, weight: .medium))
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(1)

            Spacer()

            if updater.status.isBusy {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Button {
                    Task { await updater.installAvailableUpdate() }
                } label: {
                    Text(updater.isRunningFromWritableAppBundle ? "Update" : "Download")
                        .font(Theme.sans(10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)

                Button {
                    updater.dismissBanner()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.inkMuted)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(hex: 0xFDF2EC))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(hex: 0xF2CEBE)).frame(height: 1)
        }
    }

    private var bannerLabel: String {
        switch updater.status {
        case .downloading: return "Downloading \(release.tagName)…"
        case .verifying: return "Verifying \(release.tagName)…"
        case .installing: return "Restarting with \(release.tagName)…"
        default: return "Update \(release.tagName) available"
        }
    }
}
