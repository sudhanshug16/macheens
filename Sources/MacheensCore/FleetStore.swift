import Foundation
import Observation

@MainActor
@Observable
public final class FleetStore {
    public private(set) var machines: [MachineState] = []
    public var preferences: AppPreferences
    public var isPopoverOpen: Bool = false {
        didSet {
            if isPopoverOpen && !oldValue {
                refreshAll()
            }
        }
    }
    public var focusedMachineID: UUID? {
        didSet {
            if let focusedMachineID {
                refresh(machineID: focusedMachineID)
            }
        }
    }
    public private(set) var openDetailWindowIDs: Set<UUID> = []
    public private(set) var lastPollAt: Date?
    public private(set) var isRefreshing: Bool = false

    private let client: any TelemetryClient
    private let persistence: any StatePersistence
    private var pollTasks: [UUID: Task<Void, Never>] = [:]
    private var previousSamples: [UUID: CPUSample] = [:]
    private let historyLimit = 20

    public init(
        client: any TelemetryClient = SSHMultiplexClient(),
        persistence: any StatePersistence = JSONStatePersistence(),
        autoStart: Bool = true
    ) {
        self.client = client
        self.persistence = persistence
        let loaded = persistence.load()
        self.preferences = loaded.preferences
        self.machines = loaded.machines.map { MachineState(config: $0, status: .connecting) }

        if autoStart {
            startAllPollers()
        }
    }

    // MARK: - Computed Fleet Status

    public var onlineCount: Int {
        machines.filter { $0.status.isOnline }.count
    }

    public var totalCount: Int {
        machines.count
    }

    public var hasOfflineMachine: Bool {
        machines.contains { state in
            switch state.status {
            case .reconnecting, .error:
                return true
            case .connecting, .online:
                return false
            }
        }
    }

    public var hasElevatedMachine: Bool {
        machines.contains {
            $0.isElevated(
                cpuThreshold: preferences.highCPUThreshold,
                ramThreshold: preferences.highRAMThreshold
            )
        }
    }

    public var peakCPUPercent: Int {
        let maxCPU = machines
            .filter { $0.status.isOnline }
            .compactMap { $0.telemetry?.cpuPercent }
            .max() ?? 0
        return Int(maxCPU.rounded())
    }

    public func state(for id: UUID) -> MachineState? {
        machines.first(where: { $0.id == id })
    }

    // MARK: - CRUD

    public func addMachine(_ config: MachineConfig) {
        let state = MachineState(config: config, status: .connecting)
        machines.append(state)
        persist()
        startPoller(for: config.id)
    }

    public func addMachines(_ configs: [MachineConfig]) {
        guard !configs.isEmpty else { return }
        for config in configs {
            let state = MachineState(config: config, status: .connecting)
            machines.append(state)
        }
        persist()
        for config in configs {
            startPoller(for: config.id)
        }
    }

    public func registerDetailWindow(machineID: UUID) {
        let inserted = openDetailWindowIDs.insert(machineID).inserted
        if inserted {
            refresh(machineID: machineID)
        }
    }

    public func unregisterDetailWindow(machineID: UUID) {
        openDetailWindowIDs.remove(machineID)
    }

    public func updateMachine(_ config: MachineConfig) {
        guard let idx = machines.firstIndex(where: { $0.id == config.id }) else { return }
        let oldConfig = machines[idx].config
        machines[idx].config = config
        if oldConfig.sshTarget != config.sshTarget || oldConfig.port != config.port {
            previousSamples[config.id] = nil
            machines[idx].status = .connecting
            Task { await client.closeConnection(for: oldConfig) }
        }
        persist()
        startPoller(for: config.id)
    }

    public func removeMachine(id: UUID) {
        pollTasks[id]?.cancel()
        pollTasks[id] = nil
        previousSamples[id] = nil
        if let removed = machines.first(where: { $0.id == id }) {
            Task { await client.closeConnection(for: removed.config) }
        }
        machines.removeAll(where: { $0.id == id })
        if focusedMachineID == id {
            focusedMachineID = nil
        }
        openDetailWindowIDs.remove(id)
        persist()
    }

    public func savePreferences(_ newPrefs: AppPreferences) {
        preferences = newPrefs
        persist()
    }

    // MARK: - Polling & Testing

    public func startAllPollers() {
        for machine in machines {
            startPoller(for: machine.id)
        }
    }

    public func stopAllPollers() {
        for (_, task) in pollTasks {
            task.cancel()
        }
        pollTasks.removeAll()
    }

    public func refreshAll() {
        for machine in machines {
            refresh(machineID: machine.id)
        }
    }

    public func refresh(machineID: UUID) {
        Task { @MainActor in
            await pollOnce(machineID: machineID)
        }
    }

    public func testConnection(for config: MachineConfig) async -> Result<MachineTelemetry, Error> {
        do {
            let result = try await client.probe(config: config, previousCPUSample: nil)
            return .success(result.telemetry)
        } catch {
            return .failure(error)
        }
    }

    public func stopProcesses(
        pids: [Int],
        signal: ProcessSignal,
        on machineID: UUID
    ) async throws {
        guard let state = state(for: machineID) else {
            throw SSHClientError.commandFailed("machine not found")
        }
        try await client.sendSignal(signal, toPIDs: pids, on: state.config)
        // Brief pause so the remote OS reaps the terminated process before we refresh
        try? await Task.sleep(for: .milliseconds(300))
        await pollOnce(machineID: machineID)
    }

    public func pollOnce(machineID: UUID) async {
        guard let idx = machines.firstIndex(where: { $0.id == machineID }) else { return }
        let config = machines[idx].config
        let prevSample = previousSamples[machineID]

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let result = try await client.probe(config: config, previousCPUSample: prevSample)
            guard let currentIdx = machines.firstIndex(where: { $0.id == machineID }) else { return }
            previousSamples[machineID] = result.cpuSample

            var history = machines[currentIdx].cpuHistory
            history.append(result.telemetry.cpuPercent)
            if history.count > historyLimit {
                history.removeFirst(history.count - historyLimit)
            }

            machines[currentIdx].telemetry = result.telemetry
            machines[currentIdx].cpuHistory = history
            machines[currentIdx].status = .online
            machines[currentIdx].lastError = nil
            machines[currentIdx].lastSeenAt = result.telemetry.collectedAt
            lastPollAt = result.telemetry.collectedAt
        } catch {
            guard let currentIdx = machines.firstIndex(where: { $0.id == machineID }) else { return }
            let message = error.localizedDescription
            let lastSeen = machines[currentIdx].lastSeenAt
            machines[currentIdx].lastError = message
            machines[currentIdx].status = .reconnecting(error: message, lastSeen: lastSeen)
        }
    }

    private func startPoller(for machineID: UUID) {
        pollTasks[machineID]?.cancel()
        pollTasks[machineID] = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.pollOnce(machineID: machineID)
                let delaySeconds = self.nextPollDelay(for: machineID)
                try? await Task.sleep(for: .seconds(delaySeconds))
            }
        }
    }

    private func nextPollDelay(for machineID: UUID) -> Int {
        guard let state = state(for: machineID) else { return 5 }
        let base = max(2, state.config.pollIntervalSeconds)
        if openDetailWindowIDs.contains(machineID) {
            return min(base, 3)
        }
        return base
    }

    private func persist() {
        persistence.save(
            PersistedAppState(
                machines: machines.map(\.config),
                preferences: preferences
            )
        )
    }
}
