import MacheensCore
import SwiftUI

struct AddMachineView: View {
    let store: FleetStore
    let editingID: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var sshTarget: String = ""
    @State private var displayName: String = ""
    @State private var portText: String = "22"
    @State private var pollInterval: Int = 5
    @State private var testState: ConnectionTestState = .idle

    private let pollOptions = [2, 5, 10, 30]

    private var editingConfig: MachineConfig? {
        guard let editingID else { return nil }
        return store.state(for: editingID)?.config
    }

    enum ConnectionTestState: Equatable {
        case idle
        case testing
        case success(osVersion: String, latencyMs: Int)
        case failure(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("SSH Connection") {
                    TextField("SSH Target", text: $sshTarget, prompt: Text("user@host or ~/.ssh/config alias"))
                        .font(.system(.body, design: .monospaced))
                        .onChange(of: sshTarget) { _, newValue in
                            if editingConfig == nil {
                                let inferred = inferName(from: newValue)
                                if displayName.isEmpty || displayName == inferName(from: String(newValue.dropLast())) {
                                    displayName = inferred
                                }
                            }
                            testState = .idle
                        }

                    TextField("Display Name", text: $displayName, prompt: Text("homelab-01"))

                    TextField("Port", text: $portText, prompt: Text("22"))
                        .font(.system(.body, design: .monospaced))

                    Picker("Poll Interval", selection: $pollInterval) {
                        ForEach(pollOptions, id: \.self) { seconds in
                            Text("\(seconds) seconds").tag(seconds)
                        }
                    }
                }

                Section {
                    HStack {
                        switch testState {
                        case .idle:
                            Label("Uses ~/.ssh/config & ssh-agent automatically", systemImage: "key")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .testing:
                            ProgressView()
                                .controlSize(.small)
                            Text("Testing SSH probe…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        case .success(let osVersion, let latencyMs):
                            Label("Connected · \(osVersion) · \(latencyMs)ms", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        case .failure(let message):
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        Spacer()

                        Button(testState == .testing ? "Testing…" : "Test SSH") {
                            runConnectionTest()
                        }
                        .disabled(!canSubmit || testState == .testing)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if editingConfig == nil {
                    Button("Import from ~/.ssh/config…") {
                        openWindow(id: "import-ssh")
                        AppWindowActivator.bringToFront()
                    }
                } else if let editing = editingConfig {
                    Button("Remove Machine", role: .destructive) {
                        store.removeMachine(id: editing.id)
                        dismiss()
                    }
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(editingConfig == nil ? "Add Machine" : "Save") {
                    saveMachine()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmit)
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .navigationTitle(editingConfig == nil ? "Add Machine" : "Edit Machine")
        .onAppear {
            if let editing = editingConfig {
                sshTarget = editing.sshTarget
                displayName = editing.name
                portText = editing.port.map(String.init) ?? "22"
                pollInterval = editing.pollIntervalSeconds
            } else {
                pollInterval = store.preferences.defaultPollIntervalSeconds
            }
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
            id: editingConfig?.id ?? UUID(),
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
        if editingConfig != nil {
            store.updateMachine(cfg)
        } else {
            store.addMachine(cfg)
        }
        dismiss()
    }

    private func inferName(from target: String) -> String {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if let at = trimmed.lastIndex(of: "@") {
            return String(trimmed[trimmed.index(after: at)...])
        }
        return trimmed
    }
}
