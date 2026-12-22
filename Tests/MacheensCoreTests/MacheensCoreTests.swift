import Foundation
import XCTest
@testable import MacheensCore

final class MacheensCoreTests: XCTestCase {
    // MARK: - SSHConfigParser

    func testSSHConfigParserExtractsConcreteHostsAndSkipsWildcards() {
        let sample = """
        # Personal hosts
        Host *
            ServerAliveInterval 60

        Host homelab-01
            HostName 10.0.0.14
            User sudhanshu
            Port 2222

        Host macbook-pro studio-box # inline comment
            User admin

        Host *.internal !bastion
            User ops

        Match host prod-*
            User deploy

        Host dev-vps
            HostName=vps.example.net
            User=ubuntu
        """

        let hosts = SSHConfigParser.parse(sample)
        XCTAssertEqual(hosts.map(\.alias), ["homelab-01", "macbook-pro", "studio-box", "dev-vps"])
        XCTAssertEqual(hosts[0].hostName, "10.0.0.14")
        XCTAssertEqual(hosts[0].user, "sudhanshu")
        XCTAssertEqual(hosts[0].port, 2222)
        XCTAssertEqual(hosts[0].displayTarget, "sudhanshu@10.0.0.14:2222")
        XCTAssertEqual(hosts[3].hostName, "vps.example.net")
        XCTAssertEqual(hosts[3].user, "ubuntu")
    }

    // MARK: - TelemetryParser (macOS)

    func testParseMacOSLaptopTelemetry() throws {
        let output = """
        ===META===
        OS=Darwin
        VER=15.3.1
        CORES=14
        LOAD={ 5.82 4.10 3.55 }
        BOOT={ sec = 1700000000, usec = 0 } Thu Nov 14 22:13:20 2023
        NOW=1700568800
        ===CPU===
        SUM=1092.00
        ===MEM===
        TOTAL=38654705664
        Mach Virtual Memory Statistics: (page size of 16384 bytes)
        Pages free:                               10240.
        Pages active:                            800000.
        Pages wired down:                        400000.
        Pages occupied by compressor:            300000.
        ===BATT===
        Now drawing from 'Battery Power'
         -InternalBattery-0 (id=1234567)	62%; discharging; 2:40 remaining present: true
        ===PROCS===
        48219\t41.8\t2516582\tswift-frontend
        12044\t24.6\t12373196\tollama
        99999\t12.0\t1024\tps
        381\t6.2\t655360\tWindowServer
        ===PROCS_MEM===
        12044\t24.6\t12373196\tollama
        2910\t1.4\t3250585\tDocker
        """

        let parsed = try TelemetryParser.parse(rawOutput: output, latencyMs: 9)
        let t = parsed.telemetry

        XCTAssertEqual(t.os, .macOS)
        XCTAssertEqual(t.osVersion, "macOS 15.3.1")
        XCTAssertEqual(t.coreCount, 14)
        XCTAssertEqual(t.loadAverage, "5.8")
        XCTAssertEqual(t.uptime, "6d 14h")
        XCTAssertEqual(t.cpuPercent, 78.0, accuracy: 0.1)
        XCTAssertEqual(t.memoryTotalBytes, 38_654_705_664)
        // (800000 + 400000 + 300000) * 16384 = 24,576,000,000
        XCTAssertEqual(t.memoryUsedBytes, 24_576_000_000)
        XCTAssertEqual(t.power, .battery(percent: 62, isCharging: false, timeRemaining: "2h 40m left"))
        XCTAssertEqual(t.latencyMs, 9)

        // Probe utility `ps` should be excluded; ollama deduplicated; Docker kept from PROCS_MEM
        XCTAssertEqual(t.processes.count, 4)
        XCTAssertEqual(t.topCPUProcess?.name, "swift-frontend")
        XCTAssertEqual(t.sortedProcesses(by: .ram).first?.name, "ollama")
        XCTAssertEqual(t.sortedProcesses(by: .ram)[1].name, "Docker")
    }

    func testParseMacOSDesktopACOnly() throws {
        let output = """
        ===META===
        OS=Darwin
        VER=15.2
        CORES=24
        ===CPU===
        SUM=240.00
        ===MEM===
        TOTAL=68719476736
        Mach Virtual Memory Statistics: (page size of 16384 bytes)
        Pages active: 1000000.
        Pages wired down: 500000.
        Pages occupied by compressor: 0.
        ===BATT===
        Now drawing from 'AC Power'
        ===PROCS===
        101\t18.4\t1048576\tollama
        """

        let parsed = try TelemetryParser.parse(rawOutput: output, latencyMs: 11)
        XCTAssertEqual(parsed.telemetry.power, .acOnly)
        XCTAssertEqual(parsed.telemetry.cpuPercent, 10.0, accuracy: 0.1)
    }

    // MARK: - TelemetryParser (Linux)

    func testParseLinuxServerWithCPUDelta() throws {
        let firstOutput = """
        ===META===
        OS=Linux
        VER=Ubuntu 24.04.1 LTS
        CORES=8
        LOAD=1.24 0.98 0.77 2/412 9120
        UPTIME=1234567.89 9876543.21
        ===CPU===
        cpu  1000 0 500 8500 0 0 0 0 0 0
        SUM=160.00
        ===MEM===
        MemTotal:       32768000 kB
        MemFree:         2000000 kB
        MemAvailable:   19660800 kB
        ===BATT===
        AC_ONLY
        ===PROCS===
        512\t11.2\t524288\tdockerd
        ===PROCS_MEM===
        812\t0.5\t4194304\tpostgres
        """

        let first = try TelemetryParser.parse(rawOutput: firstOutput, latencyMs: 14)
        XCTAssertEqual(first.telemetry.os, .linux)
        XCTAssertEqual(first.telemetry.osVersion, "Ubuntu 24.04.1 LTS")
        XCTAssertEqual(first.telemetry.uptime, "14d 6h")
        XCTAssertEqual(first.telemetry.power, .acOnly)
        // First sample has no previous ticks, so falls back to SUM/CORES = 160/8 = 20%
        XCTAssertEqual(first.telemetry.cpuPercent, 20.0, accuracy: 0.1)
        XCTAssertEqual(first.telemetry.memoryPercent, 40.0, accuracy: 0.1)
        XCTAssertNotNil(first.cpuSample)

        let secondOutput = firstOutput.replacingOccurrences(
            of: "cpu  1000 0 500 8500 0 0 0 0 0 0",
            with: "cpu  1250 0 600 9150 0 0 0 0 0 0"
        )
        // delta active = (1250+600) - (1000+500) = 350; delta total = 11000 - 10000 = 1000 => 35%
        let second = try TelemetryParser.parse(
            rawOutput: secondOutput,
            latencyMs: 12,
            previousCPUSample: first.cpuSample
        )
        XCTAssertEqual(second.telemetry.cpuPercent, 35.0, accuracy: 0.1)
    }

    func testParseLinuxLaptopBattery() throws {
        let output = """
        ===META===
        OS=Linux
        VER=Arch Linux
        CORES=12
        ===CPU===
        SUM=60.00
        ===MEM===
        MemTotal: 16384000 kB
        MemAvailable: 10000000 kB
        ===BATT===
        LINUX_BATT=88|Charging|50000000|15000000
        ===PROCS===
        200\t3.4\t102400\tnvim
        """

        let parsed = try TelemetryParser.parse(rawOutput: output, latencyMs: 18)
        XCTAssertEqual(parsed.telemetry.power, .battery(percent: 88, isCharging: true, timeRemaining: nil))
    }

    // MARK: - SSH Error Classification

    func testSSHErrorClassification() {
        XCTAssertEqual(
            SSHClientError.classify(stderr: "Permission denied (publickey).", exitCode: 255),
            .authFailed
        )
        XCTAssertEqual(
            SSHClientError.classify(stderr: "ssh: connect to host 10.0.0.9 port 22: Operation timed out", exitCode: 255),
            .timedOut
        )
        XCTAssertEqual(
            SSHClientError.classify(stderr: "ssh: Could not resolve hostname ghost.local: nodename nor servname provided", exitCode: 255),
            .hostUnreachable
        )
        XCTAssertEqual(
            SSHClientError.classify(stderr: "ssh: connect to host 127.0.0.1 port 22: Connection refused", exitCode: 255),
            .connectionRefused
        )
    }

    // MARK: - FleetStore & Persistence

    @MainActor
    func testFleetStorePollingAndOfflineTransition() async throws {
        let mockClient = MockTelemetryClient()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let persistence = JSONStatePersistence(fileURL: tempDir.appendingPathComponent("config.json"))
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = FleetStore(client: mockClient, persistence: persistence, autoStart: false)
        let cfg = MachineConfig(name: "studio-box", sshTarget: "admin@studio.local", pollIntervalSeconds: 5)
        store.addMachine(cfg)

        mockClient.nextResult = .success(
            ProbeResult(
                telemetry: MachineTelemetry(
                    os: .macOS,
                    osVersion: "macOS 15.3",
                    uptime: "2d 4h",
                    loadAverage: "6.4",
                    coreCount: 16,
                    cpuPercent: 82.0,
                    memoryUsedBytes: 24_000_000_000,
                    memoryTotalBytes: 64_000_000_000,
                    power: .acOnly,
                    processes: [ProcessSnapshot(pid: 42, name: "ollama", cpuPercent: 68.4, memoryBytes: 12_000_000_000)],
                    latencyMs: 11
                ),
                cpuSample: nil
            )
        )

        await store.pollOnce(machineID: cfg.id)
        XCTAssertEqual(store.onlineCount, 1)
        XCTAssertTrue(store.hasElevatedMachine)
        XCTAssertEqual(store.peakCPUPercent, 82)
        XCTAssertEqual(store.machines.first?.cpuHistory, [82.0])

        // Simulate disconnect: lastSeenAt should be preserved
        mockClient.nextResult = .failure(SSHClientError.timedOut)
        await store.pollOnce(machineID: cfg.id)
        XCTAssertEqual(store.onlineCount, 0)
        XCTAssertTrue(store.hasOfflineMachine)
        XCTAssertNotNil(store.machines.first?.lastSeenAt)

        // Verify persistence reload
        let reloaded = persistence.load()
        XCTAssertEqual(reloaded.machines.count, 1)
        XCTAssertEqual(reloaded.machines.first?.name, "studio-box")
    }

    func testRemoteProbeScriptRunsCleanlyOnLocalHost() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-s"]

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()
        inPipe.fileHandleForWriting.write(Data(TelemetryProbe.remoteScript.utf8))
        try inPipe.fileHandleForWriting.close()

        let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let stderr = String(data: stderrData, encoding: .utf8) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, "Probe script failed: \(stderr)")

        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let parsed = try TelemetryParser.parse(rawOutput: stdout, latencyMs: 5)
        XCTAssertEqual(parsed.telemetry.os, .macOS)
        XCTAssertGreaterThan(parsed.telemetry.memoryTotalBytes, 0)
        XCTAssertGreaterThan(parsed.telemetry.memoryUsedBytes, 0)
        XCTAssertFalse(parsed.telemetry.processes.isEmpty)
    }

    // MARK: - Temperature

    private func temperature(_ lines: String...) throws -> Double? {
        let output = (["===META===", "OS=Linux", "===TEMP==="] + lines).joined(separator: "\n")
        return try TelemetryParser.parse(rawOutput: output, latencyMs: 1).telemetry.temperatureCelsius
    }

    func testTemperaturePicksHottestCPUSensor() throws {
        XCTAssertEqual(try temperature("HID|PMU tdie1||42500", "HID|PMU tdie2||47250", "HID|PMU tdie3||0"), 47.25)
        XCTAssertEqual(try temperature("HWMON|coretemp|Core 0|51000", "ZONE|acpitz||88000"), 51)
        XCTAssertEqual(try temperature("ZONE|cpu-thermal||48312", "ZONE|acpitz||60000"), 48.312)
        XCTAssertEqual(try temperature("ZONE|acpitz||27800"), 27.8)
    }

    func testTemperatureIgnoresOffsetTctlWhenTdieExists() throws {
        XCTAssertEqual(try temperature("HWMON|k10temp|Tctl|77000", "HWMON|k10temp|Tdie|50000"), 50)
        XCTAssertEqual(try temperature("HWMON|k10temp|Tctl|62000"), 62)
    }

    func testTemperatureMissingOrInvalidIsNil() throws {
        XCTAssertNil(try temperature())
        XCTAssertNil(try temperature("HWMON|coretemp|Core 0|-128000", "ZONE|cpu-thermal||garbage"))
    }

    // MARK: - Recursive SSH Config Includes

    func testSSHConfigParserFollowsIncludesAndGlobs() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("macheens-ssh-\(UUID().uuidString)")
        let sshDir = tempDir.appendingPathComponent(".ssh", isDirectory: true)
        let confD = sshDir.appendingPathComponent("config.d", isDirectory: true)
        try FileManager.default.createDirectory(at: confD, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mainConfig = """
        Include config.d/*.conf
        Host primary-mac
            HostName 192.168.1.20
            User admin
        """
        let includedConfig = """
        Include ../config
        Host gpu-box
            HostName 10.0.0.42
            User ubuntu
            Port 2222
        """

        let mainURL = sshDir.appendingPathComponent("config")
        try mainConfig.write(to: mainURL, atomically: true, encoding: .utf8)
        try includedConfig.write(to: confD.appendingPathComponent("homelab.conf"), atomically: true, encoding: .utf8)

        let hosts = SSHConfigParser.loadLocalHosts(configURL: mainURL, sshDirectory: sshDir)
        XCTAssertEqual(hosts.map(\.alias), ["primary-mac", "gpu-box"])
        XCTAssertEqual(hosts[1].displayTarget, "ubuntu@10.0.0.42:2222")
    }

    // MARK: - Updates & SemVer

    func testAppVersionComparison() {
        XCTAssertLessThan(AppVersion(string: "0.1.2")!, AppVersion(string: "v0.1.10")!)
        XCTAssertLessThan(AppVersion(string: "0.1.0-local")!, AppVersion(string: "0.1.0")!)
        XCTAssertEqual(AppVersion(string: "v0.1.3"), AppVersion(string: "0.1.3"))
        XCTAssertLessThan(AppVersion(string: "0.1.9")!, AppVersion(string: "0.2.0")!)
    }

    func testUpdateParserAndChecksums() throws {
        let json = """
        {
          "tag_name": "v0.1.5",
          "html_url": "https://github.com/sudhanshug16/macheens/releases/tag/v0.1.5",
          "body": "Signed release",
          "assets": [
            {
              "name": "macheens-v0.1.5-macos.zip",
              "browser_download_url": "https://example.com/macheens-v0.1.5-macos.zip"
            },
            {
              "name": "macheens-v0.1.5-macos.dmg",
              "browser_download_url": "https://example.com/macheens-v0.1.5-macos.dmg"
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://example.com/SHA256SUMS.txt"
            }
          ]
        }
        """

        let release = try UpdateParser.parseRelease(from: Data(json.utf8))
        XCTAssertEqual(release.version, AppVersion(major: 0, minor: 1, patch: 5))
        XCTAssertEqual(release.zipAssetName, "macheens-v0.1.5-macos.zip")
        XCTAssertNotNil(release.dmgAssetURL)
        XCTAssertNotNil(release.checksumsURL)

        let sums = """
        abcdef0123456789  macheens-v0.1.5-macos.zip
        9999999999999999  macheens-v0.1.5-macos.dmg
        """
        XCTAssertEqual(
            UpdateParser.parseExpectedSHA256(from: sums, forFileName: "macheens-v0.1.5-macos.zip"),
            "abcdef0123456789"
        )
    }

    @MainActor
    func testUpdateServiceDetectsNewerReleaseAndDismissesBanner() async {
        let release = ReleaseInfo(
            version: AppVersion(major: 0, minor: 1, patch: 9),
            tagName: "v0.1.9",
            htmlURL: URL(string: "https://github.com/sudhanshug16/macheens/releases/tag/v0.1.9")!,
            zipAssetURL: URL(string: "https://example.com/macheens-v0.1.9-macos.zip"),
            zipAssetName: "macheens-v0.1.9-macos.zip",
            dmgAssetURL: URL(string: "https://example.com/macheens-v0.1.9-macos.dmg"),
            checksumsURL: nil,
            releaseNotes: ""
        )
        let fetcher = MockReleaseFetcher(release: release)
        let service = UpdateService(
            currentVersionString: "0.1.2",
            fetcher: fetcher,
            autoCheckEnabled: false
        )

        await service.checkForUpdates(userInitiated: true)
        XCTAssertEqual(service.status, .available(release))
        XCTAssertEqual(service.bannerRelease, release)

        service.dismissBanner()
        XCTAssertNil(service.bannerRelease)
    }

    // MARK: - Process Grouping & Signaling

    func testProcessGroupAggregatesCPUAndMemory() {
        let procs = [
            ProcessSnapshot(pid: 101, name: "node", cpuPercent: 12.5, memoryBytes: 200_000_000),
            ProcessSnapshot(pid: 102, name: "node", cpuPercent: 7.5, memoryBytes: 300_000_000),
            ProcessSnapshot(pid: 205, name: "ollama", cpuPercent: 45.0, memoryBytes: 4_000_000_000)
        ]

        let groups = ProcessGroup.group(procs)
        XCTAssertEqual(groups.map(\.name), ["ollama", "node"])
        XCTAssertEqual(groups[0].count, 1)
        XCTAssertEqual(groups[0].pidSummary, "205")
        XCTAssertEqual(groups[1].count, 2)
        XCTAssertEqual(groups[1].pids, [101, 102])
        XCTAssertEqual(groups[1].totalCPUPercent, 20.0, accuracy: 0.01)
        XCTAssertEqual(groups[1].totalMemoryBytes, 500_000_000)
        XCTAssertEqual(groups[1].pidSummary, "2 procs")
    }

    @MainActor
    func testFleetStoreStopProcessesSendsSignalAndRefreshes() async throws {
        let mockClient = MockTelemetryClient()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let persistence = JSONStatePersistence(fileURL: tempDir.appendingPathComponent("config.json"))
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = FleetStore(client: mockClient, persistence: persistence, autoStart: false)
        let cfg = MachineConfig(name: "dev-box", sshTarget: "user@dev-box")
        store.addMachine(cfg)

        mockClient.nextResult = .success(
            ProbeResult(
                telemetry: MachineTelemetry(
                    os: .linux,
                    osVersion: "Ubuntu 24.04",
                    uptime: "1d 2h",
                    loadAverage: "0.4",
                    coreCount: 4,
                    cpuPercent: 5.0,
                    memoryUsedBytes: 1_000_000_000,
                    memoryTotalBytes: 8_000_000_000,
                    power: .acOnly,
                    processes: [],
                    latencyMs: 8
                ),
                cpuSample: nil
            )
        )

        try await store.stopProcesses(pids: [401, 402], signal: .kill, on: cfg.id)
        XCTAssertEqual(mockClient.lastSignal, .kill)
        XCTAssertEqual(mockClient.lastSignalPIDs, [401, 402])
        XCTAssertEqual(store.onlineCount, 1)
    }

    func testSSHMultiplexClientRefusesSystemPID() async {
        let client = SSHMultiplexClient()
        let cfg = MachineConfig(name: "test", sshTarget: "localhost")
        do {
            try await client.sendSignal(.kill, toPIDs: [0, 1], on: cfg)
            XCTFail("Expected refusal for PID <= 1")
        } catch let err as SSHClientError {
            XCTAssertEqual(err, .commandFailed("refused to signal system PID"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class MockReleaseFetcher: ReleaseFetcher, @unchecked Sendable {
    let release: ReleaseInfo
    init(release: ReleaseInfo) { self.release = release }

    func fetchLatestRelease() async throws -> ReleaseInfo { release }
    func downloadFile(from url: URL) async throws -> URL { throw UpdateError.missingDownloadAsset }
    func fetchText(from url: URL) async throws -> String { "" }
}

private final class MockTelemetryClient: TelemetryClient, @unchecked Sendable {
    var nextResult: Result<ProbeResult, Error> = .failure(SSHClientError.timedOut)
    var lastSignal: ProcessSignal?
    var lastSignalPIDs: [Int] = []

    func probe(config: MachineConfig, previousCPUSample: CPUSample?) async throws -> ProbeResult {
        try nextResult.get()
    }

    func sendSignal(_ signal: ProcessSignal, toPIDs pids: [Int], on config: MachineConfig) async throws {
        lastSignal = signal
        lastSignalPIDs = pids
    }

    func closeConnection(for config: MachineConfig) async {}
}
