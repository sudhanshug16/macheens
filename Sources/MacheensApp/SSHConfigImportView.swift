import MacheensCore
import SwiftUI

struct SSHConfigImportView: View {
    let store: FleetStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var hosts: [SSHConfigHost] = []
    @State private var selectedAliases: Set<String> = []
    @State private var searchText: String = ""

    private var existingTargets: Set<String> {
        var set = Set<String>()
        for machine in store.machines {
            set.insert(machine.config.sshTarget)
            set.insert(machine.config.name)
        }
        return set
    }

    private var filteredHosts: [SSHConfigHost] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return hosts }
        return hosts.filter { host in
            host.alias.lowercased().contains(query)
                || (host.hostName?.lowercased().contains(query) ?? false)
                || (host.user?.lowercased().contains(query) ?? false)
                || host.sourceLabel.lowercased().contains(query)
        }
    }

    private var selectableFilteredAliases: [String] {
        filteredHosts.filter { !isAlreadyAdded($0) }.map(\.alias)
    }

    var body: some View {
        VStack(spacing: 0) {
            if hosts.isEmpty {
                ContentUnavailableView {
                    Label("No SSH Hosts Found", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("Checked ~/.ssh/config and its Include directives. Wildcard entries like Host * are skipped.")
                } actions: {
                    Button("Reload") {
                        reloadHosts()
                    }
                    Button("Add Host Manually…") {
                        openWindow(id: "edit-machine", value: MachineEditorRequest(machineID: nil))
                        AppWindowActivator.bringToFront()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredHosts) { host in
                    let added = isAlreadyAdded(host)
                    let selected = selectedAliases.contains(host.alias)

                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(
                            get: { added || selected },
                            set: { isOn in
                                guard !added else { return }
                                if isOn {
                                    selectedAliases.insert(host.alias)
                                } else {
                                    selectedAliases.remove(host.alias)
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(host.alias)
                                        .font(.system(.body, design: .monospaced).weight(.medium))
                                        .foregroundStyle(added ? .secondary : .primary)
                                    if host.sourceLabel != "~/.ssh/config" {
                                        Text(shortSource(host.sourceLabel))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                if host.displayTarget != host.alias {
                                    Text(host.displayTarget)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(added)

                        Spacer()

                        if added {
                            Text("Added")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            Divider()

            HStack {
                Text("\(hosts.count) hosts found in ~/.ssh/config")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                let count = selectedAliases.count
                Button(count == 1 ? "Import 1 Machine" : "Import \(count) Machines") {
                    importSelected()
                }
                .buttonStyle(.borderedProminent)
                .disabled(count == 0)
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Filter hosts")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !selectableFilteredAliases.isEmpty {
                    let allSelected = selectableFilteredAliases.allSatisfy { selectedAliases.contains($0) }
                    Button(allSelected ? "Deselect All" : "Select All") {
                        if allSelected {
                            selectableFilteredAliases.forEach { selectedAliases.remove($0) }
                        } else {
                            selectableFilteredAliases.forEach { selectedAliases.insert($0) }
                        }
                    }
                }
                Button {
                    reloadHosts()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
            }
        }
        .onAppear {
            reloadHosts()
        }
    }

    private func isAlreadyAdded(_ host: SSHConfigHost) -> Bool {
        existingTargets.contains(host.alias) || existingTargets.contains(host.displayTarget)
    }

    private func shortSource(_ source: String) -> String {
        if source.contains("orbstack") { return "orbstack" }
        if source.contains("colima") { return "colima" }
        if source.contains("lima") { return "lima" }
        return URL(fileURLWithPath: source).lastPathComponent
    }

    private func reloadHosts() {
        hosts = SSHConfigParser.loadLocalHosts()
        let validAliases = Set(hosts.filter { !isAlreadyAdded($0) }.map(\.alias))
        selectedAliases = selectedAliases.intersection(validAliases)
    }

    private func importSelected() {
        let interval = store.preferences.defaultPollIntervalSeconds
        let toAdd = hosts
            .filter { selectedAliases.contains($0.alias) && !isAlreadyAdded($0) }
            .map { host in
                MachineConfig(
                    name: host.alias,
                    sshTarget: host.alias,
                    port: nil,
                    pollIntervalSeconds: interval
                )
            }
        store.addMachines(toAdd)
        dismiss()
    }
}
