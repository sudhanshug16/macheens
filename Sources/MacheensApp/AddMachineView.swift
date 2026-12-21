import MacheensCore
import SwiftUI

struct AddMachineView: View {
    let store: FleetStore
    let editing: MachineConfig?
    let onClose: () -> Void
    let onOpenImport: () -> Void

    @State private var sshTarget: String = ""
    @State private var displayName: String = ""
    @State private var portText: String = "22"
    @State private var pollInterval: Int = 5
    @State private var discoveredHosts: [SSHConfigHost] = []
    @State private var selectedChipAlias: String?

    @State private var testState: ConnectionTestState = .idle

    private let pollOptions = [2, 5, 10, 30]

    enum ConnectionTestState: Equatable {
        case idle
        case testing
        case success(osVersion: String, latencyMs: Int)
        case failure(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if editing == nil && !discoveredHosts.isEmpty {
                sshConfigImportStrip
            }
            formFields
            testStatusBanner
            footer
        }
        .onAppear {
            if let editing {
                sshTarget = editing.sshTarget
                displayName = editing.name
                portText = editing.port.map(String.init) ?? "22"
                pollInterval = editing.pollIntervalSeconds
            } else {
                pollInterval = store.preferences.defaultPollIntervalSeconds
                let existingTargets = Set(store.machines.map { $0.config.sshTarget })
                discoveredHosts = SSHConfigParser.loadLocalHosts()
                    .filter { !existingTargets.contains($0.alias) && !existingTargets.contains($0.displayTarget) }
            }
        }
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                HeaderIconButton(systemName: "chevron.left", help: "Back", action: onClose)
                Text(editing == nil ? "Add Machine" : "Edit Machine")
                    .font(Theme.sans(14, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.inkPrimary)
            }

            Spacer()

            Text("SSH")
                .font(Theme.mono(10, weight: .medium))
                .foregroundStyle(Theme.inkLabel)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.surfacePill)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var sshConfigImportStrip: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("DETECTED IN ~/.SSH/CONFIG")
                    .font(Theme.mono(10, weight: .medium))
                    .tracking(0.5)
                    .foregroundStyle(Theme.inkLabel)
                Spacer()
                Button("Browse all \(discoveredHosts.count) →", action: onOpenImport)
                    .buttonStyle(.plain)
                    .font(Theme.mono(10, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
            }

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 6) {
                    ForEach(discoveredHosts) { host in
                        let isSelected = selectedChipAlias == host.alias
                        Button {
                            selectedChipAlias = host.alias
                            sshTarget = host.alias
                            displayName = host.alias
                            portText = host.port.map(String.init) ?? "22"
                            testState = .idle
                        } label: {
                            HStack(spacing: 5) {
                                if isSelected {
                                    Circle()
                                        .fill(Theme.accent)
                                        .frame(width: 5, height: 5)
                                }
                                Text(host.alias)
                                    .font(Theme.mono(11, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Theme.inkPrimary : Theme.inkSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Theme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isSelected ? Theme.accent : Theme.borderInput, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.surfaceSubbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var formFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            // SSH Target
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("SSH TARGET")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.5)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    Text("uses ~/.ssh/config & ssh-agent")
                        .font(Theme.sans(10))
                        .foregroundStyle(Theme.inkMuted)
                }

                TextField("user@host or ssh alias", text: $sshTarget)
                    .textFieldStyle(.plain)
                    .font(Theme.mono(12, weight: .medium))
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(Theme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Theme.borderInput, lineWidth: 1)
                    )
                    .onChange(of: sshTarget) { _, newValue in
                        if editing == nil && selectedChipAlias == nil {
                            let inferred = inferName(from: newValue)
                            if displayName.isEmpty || displayName == inferName(from: String(newValue.dropLast())) {
                                displayName = inferred
                            }
                        }
                        testState = .idle
                    }
            }

            // Display Name + Port
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("DISPLAY NAME")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.5)
                        .foregroundStyle(Theme.inkLabel)
                    TextField("homelab-01", text: $displayName)
                        .textFieldStyle(.plain)
                        .font(Theme.sans(13, weight: .medium))
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Theme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(Theme.borderInput, lineWidth: 1)
                        )
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    Text("PORT")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.5)
                        .foregroundStyle(Theme.inkLabel)
                    TextField("22", text: $portText)
                        .textFieldStyle(.plain)
                        .font(Theme.mono(12, weight: .medium))
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Theme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(Theme.borderInput, lineWidth: 1)
                        )
                }
                .frame(width: 78)
            }

            // Poll Interval
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("POLL INTERVAL")
                        .font(Theme.mono(10, weight: .medium))
                        .tracking(0.5)
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                    Text("Slower when popover is closed")
                        .font(Theme.sans(10))
                        .foregroundStyle(Theme.inkMuted)
                }

                HStack(spacing: 2) {
                    ForEach(pollOptions, id: \.self) { seconds in
                        let selected = pollInterval == seconds
                        Button {
                            pollInterval = seconds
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
        }
        .padding(14)
        .background(Theme.surface)
    }

    @ViewBuilder
    private var testStatusBanner: some View {
        if testState != .idle {
            HStack(spacing: 8) {
                switch testState {
                case .idle:
                    EmptyView()
                case .testing:
                    ProgressView()
                        .controlSize(.mini)
                    Text("Testing SSH probe…")
                        .font(Theme.mono(10, weight: .medium))
                        .foregroundStyle(Theme.inkLabel)
                    Spacer()
                case .success(let osVersion, let latencyMs):
                    Circle()
                        .fill(Theme.green)
                        .frame(width: 7, height: 7)
                    Text("Connected · \(osVersion) · \(latencyMs)ms")
                        .font(Theme.mono(10, weight: .medium))
                        .foregroundStyle(Theme.greenText)
                        .lineLimit(1)
                    Spacer()
                    Text("READY")
                        .font(Theme.mono(9, weight: .semibold))
                        .foregroundStyle(Theme.green)
                case .failure(let message):
                    Circle()
                        .stroke(Theme.amber, lineWidth: 1.5)
                        .frame(width: 7, height: 7)
                    Text(message)
                        .font(Theme.mono(10, weight: .medium))
                        .foregroundStyle(Theme.amberText)
                        .lineLimit(2)
                    Spacer()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(bannerBackground)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(bannerBorder, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .background(Theme.surface)
        }
    }

    private var bannerBackground: Color {
        switch testState {
        case .success: return Theme.greenBg
        case .failure: return Theme.amberBg
        default: return Theme.surfaceSubbar
        }
    }

    private var bannerBorder: Color {
        switch testState {
        case .success: return Theme.greenBorder
        case .failure: return Theme.amberBorder
        default: return Theme.border
        }
    }

    private var footer: some View {
        HStack {
            Button {
                runConnectionTest()
            } label: {
                Text(testState == .testing ? "Testing…" : "Test SSH")
                    .font(Theme.sans(12, weight: .medium))
                    .foregroundStyle(canSubmit ? Theme.inkPrimary : Theme.inkMuted)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Theme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Theme.borderInput, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit || testState == .testing)

            Spacer()

            if let editing {
                Button("Delete") {
                    store.removeMachine(id: editing.id)
                    onClose()
                }
                .buttonStyle(.plain)
                .font(Theme.sans(11, weight: .medium))
                .foregroundStyle(Theme.accentText)
                .padding(.trailing, 8)
            }

            Button {
                saveMachine()
            } label: {
                Text(editing == nil ? "Add Machine" : "Save")
                    .font(Theme.sans(12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(canSubmit ? Theme.accent : Theme.inkChevron)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }

    private var canSubmit: Bool {
        !sshTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func buildConfig() -> MachineConfig {
        let trimmedTarget = sshTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? inferName(from: trimmedTarget) : trimmedName
        let trimmedPort = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedPort: Int? = {
            guard let p = Int(trimmedPort), p > 0, p != 22 else { return nil }
            return p
        }()
        return MachineConfig(
            id: editing?.id ?? UUID(),
            name: finalName,
            sshTarget: trimmedTarget,
            port: parsedPort,
            pollIntervalSeconds: pollInterval
        )
    }

    private func runConnectionTest() {
        let cfg = buildConfig()
        testState = .testing
        Task {
            let result = await store.testConnection(for: cfg)
            await MainActor.run {
                switch result {
                case .success(let telemetry):
                    testState = .success(osVersion: telemetry.osVersion, latencyMs: telemetry.latencyMs)
                case .failure(let error):
                    testState = .failure(error.localizedDescription)
                }
            }
        }
    }

    private func saveMachine() {
        let cfg = buildConfig()
        if editing != nil {
            store.updateMachine(cfg)
        } else {
            store.addMachine(cfg)
        }
        onClose()
    }

    private func inferName(from target: String) -> String {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if let at = trimmed.lastIndex(of: "@") {
            return String(trimmed[trimmed.index(after: at)...])
        }
        return trimmed
    }
}
