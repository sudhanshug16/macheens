import AppKit
import MacheensCore
import SwiftUI

struct MachineEditorRequest: Codable, Hashable {
    let machineID: UUID?
}

@main
struct MacheensApp: App {
    @State private var store: FleetStore
    @State private var updater: UpdateService

    init() {
        // Keep app out of the Dock even when run via `swift run`
        NSApplication.shared.setActivationPolicy(.accessory)
        let fleetStore = FleetStore()
        _store = State(initialValue: fleetStore)
        _updater = State(initialValue: UpdateService(autoCheckEnabled: fleetStore.preferences.autoCheckForUpdates))
    }

    var body: some Scene {
        // 100% native macOS status bar menu (NSMenu) — zero custom popover sizing bugs,
        // native Dark/Light mode & Liquid Glass support, instant keyboard & submenu navigation.
        MenuBarExtra {
            NativeMenuBarContent(store: store, updater: updater)
        } label: {
            MenuBarStatusLabel(store: store)
        }
        .menuBarExtraStyle(.menu)

        // Pop-out native Activity Monitor window per machine
        WindowGroup("Machine Monitor", id: "machine-detail", for: UUID.self) { $machineID in
            if let machineID {
                MachineDetailWindowView(store: store, machineID: machineID)
                    .frame(minWidth: 560, minHeight: 440)
            } else {
                ContentUnavailableView(
                    "No Machine Selected",
                    systemImage: "server.rack",
                    description: Text("Choose a machine from the macheens menu bar item.")
                )
                .frame(width: 420, height: 260)
            }
        }
        .defaultSize(width: 680, height: 540)

        // Dedicated native window for batch-importing from ~/.ssh/config (+ Includes)
        Window("Import from ~/.ssh/config", id: "import-ssh") {
            SSHConfigImportView(store: store)
                .frame(minWidth: 460, minHeight: 420)
        }
        .defaultSize(width: 520, height: 520)

        // Dedicated native form window for adding or editing a machine
        WindowGroup("Configure Machine", id: "edit-machine", for: MachineEditorRequest.self) { $request in
            AddMachineView(store: store, editingID: request?.machineID)
                .frame(minWidth: 420, minHeight: 340)
        }
        .defaultSize(width: 460, height: 390)

        // Dedicated native Settings window
        Window("macheens Settings", id: "settings") {
            SettingsWindowView(store: store, updater: updater)
                .frame(minWidth: 460, minHeight: 440)
        }
        .defaultSize(width: 500, height: 520)
    }
}

struct MenuBarStatusLabel: View {
    let store: FleetStore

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

    private var iconName: String {
        if store.hasOfflineMachine && store.onlineCount == 0 && store.totalCount > 0 {
            return "exclamationmark.triangle"
        }
        return "server.rack"
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
            if let text = labelText {
                Text(text)
                    .monospacedDigit()
            }
        }
    }
}
