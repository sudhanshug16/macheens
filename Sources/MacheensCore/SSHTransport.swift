import CryptoKit
import Foundation

public struct ProbeResult: Sendable, Equatable {
    public let telemetry: MachineTelemetry
    public let cpuSample: CPUSample?

    public init(telemetry: MachineTelemetry, cpuSample: CPUSample?) {
        self.telemetry = telemetry
        self.cpuSample = cpuSample
    }
}

public protocol TelemetryClient: Sendable {
    func probe(
        config: MachineConfig,
        previousCPUSample: CPUSample?
    ) async throws -> ProbeResult

    func sendSignal(
        _ signal: ProcessSignal,
        toPIDs pids: [Int],
        on config: MachineConfig
    ) async throws

    func closeConnection(for config: MachineConfig) async
}

public enum SSHClientError: Error, LocalizedError, Equatable {
    case timedOut
    case authFailed
    case hostUnreachable
    case connectionRefused
    case hostKeyFailed
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .timedOut: return "ssh timeout"
        case .authFailed: return "ssh auth failed"
        case .hostUnreachable: return "host unreachable"
        case .connectionRefused: return "connection refused"
        case .hostKeyFailed: return "host key verification failed"
        case .commandFailed(let detail): return detail
        }
    }

    public static func classify(stderr: String, exitCode: Int32) -> SSHClientError {
        let lower = stderr.lowercased()
        if lower.contains("permission denied") || lower.contains("authentication failed") {
            return .authFailed
        }
        if lower.contains("timed out") || lower.contains("operation timed out") {
            return .timedOut
        }
        if lower.contains("connection refused") {
            return .connectionRefused
        }
        if lower.contains("could not resolve") || lower.contains("no route to host") || lower.contains("network is unreachable") {
            return .hostUnreachable
        }
        if lower.contains("host key verification failed") || lower.contains("remote host identification has changed") {
            return .hostKeyFailed
        }
        let firstLine = stderr
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? "ssh exited (\(exitCode))"
        return .commandFailed(firstLine)
    }
}

public final class SSHMultiplexClient: TelemetryClient, @unchecked Sendable {
    private let sshExecutable: String
    private let socketDirectory: URL
    private let timeoutSeconds: TimeInterval

    public init(
        sshExecutable: String = "/usr/bin/ssh",
        timeoutSeconds: TimeInterval = 8.0
    ) {
        self.sshExecutable = sshExecutable
        self.timeoutSeconds = timeoutSeconds
        let uid = getuid()
        // Keep socket directory path short so Unix domain sockets stay well below macOS's 104-byte limit.
        self.socketDirectory = URL(fileURLWithPath: "/tmp/mch-\(uid)", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: socketDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    public func probe(
        config: MachineConfig,
        previousCPUSample: CPUSample?
    ) async throws -> ProbeResult {
        let start = Date()
        let args = buildSSHArguments(for: config, remoteCommand: "sh -s")
        let output = try await runProcess(
            executable: sshExecutable,
            arguments: args,
            stdinData: Data(TelemetryProbe.remoteScript.utf8),
            timeout: timeoutSeconds
        )
        let latencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000.0))

        guard output.exitCode == 0 else {
            throw SSHClientError.classify(stderr: output.stderr, exitCode: output.exitCode)
        }

        let parsed = try TelemetryParser.parse(
            rawOutput: output.stdout,
            latencyMs: latencyMs,
            previousCPUSample: previousCPUSample
        )
        return ProbeResult(telemetry: parsed.telemetry, cpuSample: parsed.cpuSample)
    }

    public func sendSignal(
        _ signal: ProcessSignal,
        toPIDs pids: [Int],
        on config: MachineConfig
    ) async throws {
        let safePIDs = Array(Set(pids.filter { $0 > 1 })).sorted()
        guard !safePIDs.isEmpty else {
            throw SSHClientError.commandFailed("refused to signal system PID")
        }
        let pidArgs = safePIDs.map(String.init).joined(separator: " ")
        let remoteCommand = "kill -\(signal.rawValue) \(pidArgs)"
        let args = buildSSHArguments(for: config, remoteCommand: remoteCommand)
        let output = try await runProcess(
            executable: sshExecutable,
            arguments: args,
            stdinData: nil,
            timeout: timeoutSeconds
        )
        guard output.exitCode == 0 else {
            throw SSHClientError.classify(stderr: output.stderr, exitCode: output.exitCode)
        }
    }

    public func closeConnection(for config: MachineConfig) async {
        let socketPath = controlSocketPath(for: config)
        guard FileManager.default.fileExists(atPath: socketPath) else { return }
        _ = try? await runProcess(
            executable: sshExecutable,
            arguments: ["-O", "exit", "-S", socketPath, config.sshTarget],
            stdinData: nil,
            timeout: 2.0
        )
    }

    public func controlSocketPath(for config: MachineConfig) -> String {
        let key = "\(config.sshTarget):\(config.port ?? 0)"
        let digest = SHA256.hash(data: Data(key.utf8))
        let shortHex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return socketDirectory.appendingPathComponent("\(shortHex).sock").path
    }

    public func buildSSHArguments(for config: MachineConfig, remoteCommand: String) -> [String] {
        var args: [String] = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=5",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=2",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ControlMaster=auto",
            "-o", "ControlPersist=120",
            "-o", "ControlPath=\(controlSocketPath(for: config))",
            "-T"
        ]
        if let port = config.port {
            args.append(contentsOf: ["-p", "\(port)"])
        }
        args.append(config.sshTarget)
        args.append(remoteCommand)
        return args
    }

    private struct ProcessOutput: Sendable {
        let stdout: String
        let stderr: String
        let exitCode: Int32
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        stdinData: Data?,
        timeout: TimeInterval
    ) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                let outPipe = Pipe()
                let errPipe = Pipe()
                let inPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = inPipe

                let finishLock = NSLock()
                var didFinish = false

                func finish(_ result: Result<ProcessOutput, Error>) {
                    finishLock.lock()
                    defer { finishLock.unlock() }
                    guard !didFinish else { return }
                    didFinish = true
                    continuation.resume(with: result)
                }

                let timeoutItem = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                    finish(.failure(SSHClientError.timedOut))
                }
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + timeout,
                    execute: timeoutItem
                )

                do {
                    try process.run()
                } catch {
                    timeoutItem.cancel()
                    finish(.failure(SSHClientError.commandFailed(error.localizedDescription)))
                    return
                }

                if let stdinData {
                    inPipe.fileHandleForWriting.write(stdinData)
                }
                try? inPipe.fileHandleForWriting.close()

                // Read stdout and stderr concurrently to avoid pipe buffer deadlocks
                let group = DispatchGroup()
                var outData = Data()
                var errData = Data()

                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()
                timeoutItem.cancel()

                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""
                finish(.success(ProcessOutput(stdout: stdout, stderr: stderr, exitCode: process.terminationStatus)))
            }
        }
    }
}
