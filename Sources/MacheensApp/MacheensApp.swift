import AppKit
import MacheensCore
import SwiftUI

enum PopoverRoute: Equatable {
    case fleet
    case detail(UUID)
    case add(editing: MachineConfig?)
    case settings
}

@main
struct MacheensApp: App {
    @State private var store = FleetStore()
    @State private var route: PopoverRoute = .fleet

    init() {
        // Keep app out of the Dock even when run directly via `swift run`
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store, route: $route)
                .frame(width: Theme.popoverWidth)
                .background(Theme.surface)
                .preferredColorScheme(.light)
                .onAppear {
                    store.isPopoverOpen = true
                }
                .onDisappear {
                    store.isPopoverOpen = false
                    store.focusedMachineID = nil
                }
        } label: {
            MenuBarStatusLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarStatusLabel: View {
    let store: FleetStore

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
    @Binding var route: PopoverRoute

    var body: some View {
        VStack(spacing: 0) {
            switch route {
            case .fleet:
                if store.machines.isEmpty {
                    EmptyFleetView(
                        onImportSSHConfig: { route = .add(editing: nil) },
                        onAddManual: { route = .add(editing: nil) }
                    )
                } else {
                    FleetOverviewView(
                        store: store,
                        onSelectMachine: { id in
                            store.focusedMachineID = id
                            route = .detail(id)
                        },
                        onAddMachine: { route = .add(editing: nil) },
                        onEditMachine: { config in route = .add(editing: config) },
                        onOpenSettings: { route = .settings }
                    )
                }

            case .detail(let machineID):
                if let machine = store.state(for: machineID) {
                    MachineDetailView(
                        store: store,
                        machine: machine,
                        onBack: {
                            store.focusedMachineID = nil
                            route = .fleet
                        },
                        onEdit: {
                            route = .add(editing: machine.config)
                        }
                    )
                } else {
                    Color.clear
                        .frame(height: 120)
                        .onAppear { route = .fleet }
                }

            case .add(let editing):
                AddMachineView(
                    store: store,
                    editing: editing,
                    onClose: {
                        if let editing, store.state(for: editing.id) != nil {
                            route = .detail(editing.id)
                        } else {
                            route = .fleet
                        }
                    }
                )

            case .settings:
                SettingsView(
                    store: store,
                    onBack: { route = .fleet },
                    onEditMachine: { config in route = .add(editing: config) }
                )
            }
        }
    }
}
