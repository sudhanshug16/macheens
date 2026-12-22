import Foundation

public enum MachineOS: String, Codable, Sendable, Equatable {
    case macOS
    case linux
    case unknown

    public var shortBadge: String {
        switch self {
        case .macOS: return "MAC"
        case .linux: return "LNX"
        case .unknown: return "SSH"
        }
    }
}

public enum PowerState: Codable, Sendable, Equatable {
    case battery(percent: Int, isCharging: Bool, timeRemaining: String?)
    case acOnly

    public var isBattery: Bool {
        if case .battery = self { return true }
        return false
    }

    public var shortDisplay: String {
        switch self {
        case .acOnly:
            return "AC"
        case .battery(let percent, _, _):
            return "\(percent)%"
        }
    }
}

public struct ProcessSnapshot: Identifiable, Codable, Sendable, Equatable {
    public let pid: Int
    public let name: String
    public let cpuPercent: Double
    public let memoryBytes: UInt64

    public var id: Int { pid }

    public init(pid: Int, name: String, cpuPercent: Double, memoryBytes: UInt64) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
    }

    public var formattedMemory: String {
        ByteFormatter.formatCompact(memoryBytes)
    }

    public var formattedCPU: String {
        String(format: "%.1f%%", cpuPercent)
    }
}

public enum ProcessSignal: String, Sendable, Equatable {
    case terminate = "TERM"
    case kill = "KILL"

    public var displayName: String {
        switch self {
        case .terminate: return "Stop (SIGTERM)"
        case .kill: return "Force Quit (SIGKILL)"
        }
    }
}

public struct ProcessGroup: Identifiable, Sendable, Equatable {
    public let name: String
    public let processes: [ProcessSnapshot]
    public let totalCPUPercent: Double
    public let totalMemoryBytes: UInt64

    public var id: String { name }
    public var count: Int { processes.count }
    public var pids: [Int] { processes.map(\.pid) }

    public var primaryPID: Int {
        processes.first?.pid ?? 0
    }

    public var formattedCPU: String {
        String(format: "%.1f%%", totalCPUPercent)
    }

    public var formattedMemory: String {
        ByteFormatter.formatCompact(totalMemoryBytes)
    }

    public var pidSummary: String {
        if count == 1, let first = processes.first {
            return "\(first.pid)"
        }
        return "\(count) procs"
    }

    public static func group(_ snapshots: [ProcessSnapshot]) -> [ProcessGroup] {
        var buckets: [String: [ProcessSnapshot]] = [:]
        for proc in snapshots {
            buckets[proc.name, default: []].append(proc)
        }
        return buckets.map { name, items in
            let sorted = items.sorted {
                if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
                return $0.memoryBytes > $1.memoryBytes
            }
            let totalCPU = sorted.reduce(0.0) { $0 + $1.cpuPercent }
            let totalMem = sorted.reduce(UInt64(0)) { $0 + $1.memoryBytes }
            return ProcessGroup(
                name: name,
                processes: sorted,
                totalCPUPercent: totalCPU,
                totalMemoryBytes: totalMem
            )
        }
        .sorted {
            if $0.totalCPUPercent != $1.totalCPUPercent { return $0.totalCPUPercent > $1.totalCPUPercent }
            return $0.totalMemoryBytes > $1.totalMemoryBytes
        }
    }
}

public struct CPUSample: Sendable, Equatable {
    public let activeTicks: UInt64
    public let totalTicks: UInt64

    public init(activeTicks: UInt64, totalTicks: UInt64) {
        self.activeTicks = activeTicks
        self.totalTicks = totalTicks
    }

    public func usagePercent(previous: CPUSample) -> Double? {
        guard totalTicks > previous.totalTicks, activeTicks >= previous.activeTicks else {
            return nil
        }
        let deltaTotal = totalTicks - previous.totalTicks
        let deltaActive = activeTicks - previous.activeTicks
        guard deltaTotal > 0 else { return nil }
        return min(100.0, max(0.0, (Double(deltaActive) / Double(deltaTotal)) * 100.0))
    }
}

public struct MachineTelemetry: Codable, Sendable, Equatable {
    public let os: MachineOS
    public let osVersion: String
    public let uptime: String?
    public let loadAverage: String?
    public let coreCount: Int?
    public let cpuPercent: Double
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let power: PowerState
    /// Hottest CPU/SoC sensor, or `nil` when the machine doesn't expose one.
    public let temperatureCelsius: Double?
    public let processes: [ProcessSnapshot]
    public let latencyMs: Int
    public let collectedAt: Date

    public init(
        os: MachineOS,
        osVersion: String,
        uptime: String?,
        loadAverage: String?,
        coreCount: Int?,
        cpuPercent: Double,
        memoryUsedBytes: UInt64,
        memoryTotalBytes: UInt64,
        power: PowerState,
        temperatureCelsius: Double? = nil,
        processes: [ProcessSnapshot],
        latencyMs: Int,
        collectedAt: Date = Date()
    ) {
        self.os = os
        self.osVersion = osVersion
        self.uptime = uptime
        self.loadAverage = loadAverage
        self.coreCount = coreCount
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.power = power
        self.temperatureCelsius = temperatureCelsius
        self.processes = processes
        self.latencyMs = latencyMs
        self.collectedAt = collectedAt
    }

    public var memoryPercent: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return min(100.0, max(0.0, (Double(memoryUsedBytes) / Double(memoryTotalBytes)) * 100.0))
    }

    public static let hotTemperatureCelsius = 90.0

    public var isHot: Bool {
        (temperatureCelsius ?? 0) >= Self.hotTemperatureCelsius
    }

    public var formattedTemperature: String? {
        temperatureCelsius.map { "\(Int($0.rounded()))°C" }
    }

    public var topCPUProcess: ProcessSnapshot? {
        processes.max(by: { $0.cpuPercent < $1.cpuPercent })
    }

    public func sortedProcesses(by sort: ProcessSortMode, limit: Int = 10) -> [ProcessSnapshot] {
        let sorted: [ProcessSnapshot]
        switch sort {
        case .cpu:
            sorted = processes.sorted {
                if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
                return $0.memoryBytes > $1.memoryBytes
            }
        case .ram:
            sorted = processes.sorted {
                if $0.memoryBytes != $1.memoryBytes { return $0.memoryBytes > $1.memoryBytes }
                return $0.cpuPercent > $1.cpuPercent
            }
        }
        return Array(sorted.prefix(limit))
    }

    public var formattedMemorySummary: String {
        let usedGB = Double(memoryUsedBytes) / 1_073_741_824.0
        let totalGB = Double(memoryTotalBytes) / 1_073_741_824.0
        if totalGB >= 10 {
            return String(format: "%.1f / %.0f GB", usedGB, totalGB)
        } else if totalGB > 0 {
            return String(format: "%.1f / %.1f GB", usedGB, totalGB)
        }
        return "—"
    }
}

public enum ProcessSortMode: String, Codable, Sendable, CaseIterable {
    case cpu = "CPU"
    case ram = "RAM"
}

public struct MachineConfig: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var sshTarget: String
    public var port: Int?
    public var pollIntervalSeconds: Int

    public init(
        id: UUID = UUID(),
        name: String,
        sshTarget: String,
        port: Int? = nil,
        pollIntervalSeconds: Int = 5
    ) {
        self.id = id
        self.name = name
        self.sshTarget = sshTarget
        self.port = port
        self.pollIntervalSeconds = pollIntervalSeconds
    }

    public var effectivePortLabel: String {
        if let port { return "\(port)" }
        return "22"
    }
}

public enum MachineConnectionStatus: Sendable, Equatable {
    case connecting
    case online
    case reconnecting(error: String, lastSeen: Date?)
    case error(String)

    public var isOnline: Bool {
        if case .online = self { return true }
        return false
    }
}

public struct MachineState: Identifiable, Sendable, Equatable {
    public var config: MachineConfig
    public var status: MachineConnectionStatus
    public var telemetry: MachineTelemetry?
    public var cpuHistory: [Double]
    public var lastError: String?
    public var lastSeenAt: Date?

    public var id: UUID { config.id }

    public init(
        config: MachineConfig,
        status: MachineConnectionStatus = .connecting,
        telemetry: MachineTelemetry? = nil,
        cpuHistory: [Double] = [],
        lastError: String? = nil,
        lastSeenAt: Date? = nil
    ) {
        self.config = config
        self.status = status
        self.telemetry = telemetry
        self.cpuHistory = cpuHistory
        self.lastError = lastError
        self.lastSeenAt = lastSeenAt
    }

    public func isElevated(cpuThreshold: Double = 75.0, ramThreshold: Double = 85.0) -> Bool {
        guard status.isOnline, let telemetry else { return false }
        return telemetry.cpuPercent >= cpuThreshold || telemetry.memoryPercent >= ramThreshold || telemetry.isHot
    }
}

public enum MenuBarStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case onlineCount = "count"
    case peakLoad = "peak"
    case iconOnly = "icon"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .onlineCount: return "Online Count (4/5)"
        case .peakLoad: return "Peak CPU when hot"
        case .iconOnly: return "Compact icon-only"
        }
    }
}

public struct AppPreferences: Codable, Sendable, Equatable {
    public var defaultPollIntervalSeconds: Int
    public var menuBarStyle: MenuBarStyle
    public var highCPUThreshold: Double
    public var highRAMThreshold: Double
    public var autoCheckForUpdates: Bool

    public init(
        defaultPollIntervalSeconds: Int = 5,
        menuBarStyle: MenuBarStyle = .onlineCount,
        highCPUThreshold: Double = 75.0,
        highRAMThreshold: Double = 85.0,
        autoCheckForUpdates: Bool = true
    ) {
        self.defaultPollIntervalSeconds = defaultPollIntervalSeconds
        self.menuBarStyle = menuBarStyle
        self.highCPUThreshold = highCPUThreshold
        self.highRAMThreshold = highRAMThreshold
        self.autoCheckForUpdates = autoCheckForUpdates
    }

    enum CodingKeys: String, CodingKey {
        case defaultPollIntervalSeconds
        case menuBarStyle
        case highCPUThreshold
        case highRAMThreshold
        case autoCheckForUpdates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultPollIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .defaultPollIntervalSeconds) ?? 5
        menuBarStyle = try c.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle) ?? .onlineCount
        highCPUThreshold = try c.decodeIfPresent(Double.self, forKey: .highCPUThreshold) ?? 75.0
        highRAMThreshold = try c.decodeIfPresent(Double.self, forKey: .highRAMThreshold) ?? 85.0
        autoCheckForUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckForUpdates) ?? true
    }
}

public enum ByteFormatter {
    public static func formatCompact(_ bytes: UInt64) -> String {
        let kb = Double(bytes) / 1024.0
        let mb = kb / 1024.0
        let gb = mb / 1024.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        } else if mb >= 1.0 {
            return String(format: "%.0f MB", mb)
        } else {
            return String(format: "%.0f KB", max(1.0, kb))
        }
    }
}
