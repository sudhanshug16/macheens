import MacheensCore
import SwiftUI

struct SSHConfigImportView: View {
    let store: FleetStore
    let onBack: () -> Void
    let onAddManual: () -> Void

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
        filteredHosts
            .filter { !isAlreadyAdded($0) }
            .map(\.alias)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            hostList
            footer
        }
        .onAppear {
            reloadHosts()
        }
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                HeaderIconButton(systemName: "chevron.left", help: "Back", action: onBack)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Import SSH Hosts")
                        .font(Theme.sans(14, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.inkPrimary)
                    Text("~/.ssh/config + Include files")
                        .font(Theme.mono(9.5))
                        .foregroundStyle(Theme.inkMuted)
                }
            }

            Spacer()

            HeaderIconButton(systemName: "arrow.clockwise", help: "Reload ~/.ssh/config") {
                reloadHosts()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.inkMuted)
                TextField("Filter \(hosts.count) hosts…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.inkPrimary)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.inkChevron)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Theme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Theme.borderInput, lineWidth: 1)
            )

            if !selectableFilteredAliases.isEmpty {
                let allSelected = selectableFilteredAliases.allSatisfy { selectedAliases.contains($0) }
                Button(allSelected ? "Clear" : "All") {
                    if allSelected {
                        for alias in selectableFilteredAliases {
                            selectedAliases.remove(alias)
                        }
                    } else {
                        for alias in selectableFilteredAliases {
                            selectedAliases.insert(alias)
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(Theme.mono(10, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Theme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    @ViewBuilder
    private var hostList: some View {
        if hosts.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.inkMuted)
                Text("No concrete Host entries found")
                    .font(Theme.sans(13, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                Text("Checked ~/.ssh/config and its Include directives. Wildcard blocks like Host * are skipped.")
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.inkLabel)
                    .multilineTextAlignment(.center)
                Button("Add Host Manually", action: onAddManual)
                    .buttonStyle(.plain)
                    .font(Theme.sans(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .background(Theme.surface)
        } else if filteredHosts.isEmpty {
            VStack(spacing: 6) {
                Text("No hosts match \"\(searchText)\"")
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.inkLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .background(Theme.surface)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredHosts) { host in
                        let added = isAlreadyAdded(host)
                        let selected = selectedAliases.contains(host.alias)
                        Button {
                            guard !added else { return }
                            if selected {
                                selectedAliases.remove(host.alias)
                            } else {
                                selectedAliases.insert(host.alias)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                // Checkbox
                                ZStack {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(added ? Theme.surfacePill : (selected ? Theme.accent : Theme.surfaceElevated))
                                        .frame(width: 16, height: 16)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(
                                                    added ? Theme.border : (selected ? Theme.accent : Theme.borderInput),
                                                    lineWidth: 1
                                                )
                                        )
                                    if selected || added {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(added ? Theme.inkMuted : .white)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(host.alias)
                                            .font(Theme.mono(12, weight: .semibold))
                                            .foregroundStyle(added ? Theme.inkMuted : Theme.inkPrimary)
                                            .lineLimit(1)
                                        if host.sourceLabel != "~/.ssh/config" {
                                            Text(shortSource(host.sourceLabel))
                                                .font(Theme.mono(9, weight: .medium))
                                                .foregroundStyle(Theme.inkLabel)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Theme.surfacePill)
                                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                        }
                                    }

                                    if host.displayTarget != host.alias {
                                        Text(host.displayTarget)
                                            .font(Theme.mono(10))
                                            .foregroundStyle(Theme.inkMuted)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }

                                Spacer()

                                if added {
                                    Text("ADDED")
                                        .font(Theme.mono(9, weight: .semibold))
                                        .foregroundStyle(Theme.greenText)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Theme.greenBg)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8.5)
                            .background(selected ? Theme.surfaceElevated : Theme.surface)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Theme.borderSubtle).frame(height: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(added)
                    }
                }
            }
            .frame(maxHeight: 320)
            .background(Theme.surface)
        }
    }

    private var footer: some View {
        HStack {
            Button("Add Manually", action: onAddManual)
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.inkLabel)

            Spacer()

            let count = selectedAliases.count
            Button {
                importSelected()
            } label: {
                Text(count == 0 ? "Select Hosts" : (count == 1 ? "Import 1 Machine" : "Import \(count) Machines"))
                    .font(Theme.sans(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(count > 0 ? Theme.accent : Theme.inkChevron)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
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
                    port: nil, // let ~/.ssh/config specify port, user, proxyjump, key cleanly
                    pollIntervalSeconds: interval
                )
            }
        store.addMachines(toAdd)
        onBack()
    }
}
