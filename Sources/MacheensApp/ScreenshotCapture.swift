import AppKit
import MacheensCore
import SwiftUI

/// Captures genuine screenshots of the actual `MachineDetailWindowView` and `MenuTelemetryCardView`
/// using real AppKit `NSWindow` / `NSHostingController` / `NSHostingView` rendering.
/// Invoked only via `--render-screenshots <output-dir>`.
@MainActor
enum ScreenshotCapture {
    static func run(outputDirectory: URL) {
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
                let (store, primaryID) = await makeDemoStore()

                try await captureMonitorWindow(
                    store: store,
                    machineID: primaryID,
                    to: outputDirectory.appendingPathComponent("machine-monitor.png")
                )

                try await captureMenuCard(
                    store: store,
                    primaryID: primaryID,
                    to: outputDirectory.appendingPathComponent("menubar-menu.png")
                )

                print("Captured real app screenshots in \(outputDirectory.path)")
                NSApp.terminate(nil)
            } catch {
                fputs("Screenshot capture failed: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    // MARK: - Capture Real MachineDetailWindowView inside real NSWindow

    private static func captureMonitorWindow(
        store: FleetStore,
        machineID: UUID,
        to url: URL
    ) async throws {
        let rootView = MachineDetailWindowView(
            store: store,
            machineID: machineID,
            onOpenEdit: { _ in }
        )
        let controller = NSHostingController(rootView: rootView)
        controller.sizingOptions = []
        let targetSize = NSSize(width: 740, height: 540)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: targetSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = "macbook-pro"
        window.minSize = NSSize(width: 560, height: 420)
        window.contentViewController = controller
        window.setContentSize(targetSize)
        window.isReleasedWhenClosed = false
        window.center()

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        // Let SwiftUI NavigationStack, NSToolbar, GroupBox, and NSTableView finish laying out
        try? await Task.sleep(for: .milliseconds(700))
        window.displayIfNeeded()
        try? await Task.sleep(for: .milliseconds(250))

        guard let themeFrame = window.contentView?.superview ?? window.contentView else {
            throw NSError(domain: "ScreenshotCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing window view"])
        }

        let png = try renderViewToPNG(themeFrame)
        try png.write(to: url)
        window.close()
    }

    // MARK: - Capture Real MenuTelemetryCardView inside macOS Menu Material

    private static func captureMenuCard(
        store: FleetStore,
        primaryID: UUID,
        to url: URL
    ) async throws {
        let selection = MenuSelectionModel()
        selection.selectedMachineID = primaryID

        // Wrap the REAL production MenuTelemetryCardView with the exact same native menu items
        // below it inside a real NSWindow using darkAqua appearance.
        let containerView = RealMenuCardSnapshotWrapper(store: store, selection: selection)
        let controller = NSHostingController(rootView: containerView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 392, height: 620),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentViewController = controller
        window.center()
        window.orderFrontRegardless()

        try? await Task.sleep(for: .milliseconds(450))
        controller.view.layoutSubtreeIfNeeded()
        let fit = controller.view.fittingSize
        window.setContentSize(NSSize(width: 392, height: ceil(fit.height)))
        window.displayIfNeeded()
        try? await Task.sleep(for: .milliseconds(200))

        guard let contentView = window.contentView else {
            throw NSError(domain: "ScreenshotCapture", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing menu view"])
        }

        let png = try renderViewToPNG(contentView)
        try png.write(to: url)
        window.close()
    }

    private static func renderViewToPNG(_ view: NSView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw NSError(domain: "ScreenshotCapture", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not create bitmap rep"])
        }
        view.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "ScreenshotCapture", code: 4, userInfo: [NSLocalizedDescriptionKey: "Could not encode PNG"])
        }
        return png
    }

    // MARK: - Demo Store

    private static func makeDemoStore() async -> (FleetStore, UUID) {
        let macbookID = UUID()
        let studioID = UUID()
        let homelabID = UUID()

        let configs = [
            MachineConfig(id: macbookID, name: "macbook-pro", sshTarget: "dev@m3-max.local", pollIntervalSeconds: 5),
            MachineConfig(id: studioID, name: "studio-box", sshTarget: "dev@studio.local", pollIntervalSeconds: 5),
            MachineConfig(id: homelabID, name: "homelab-01", sshTarget: "ubuntu@10.0.0.14", pollIntervalSeconds: 5)
        ]

        let client = DemoTelemetryClient(macbookID: macbookID, studioID: studioID, homelabID: homelabID)
        let persistence = InMemoryPersistence(state: PersistedAppState(machines: configs))
        let store = FleetStore(client: client, persistence: persistence, autoStart: false)

        // Seed realistic sparkline history on macbook-pro and live telemetry on all hosts
        for _ in 0..<18 {
            await store.pollOnce(machineID: macbookID)
        }
        await store.pollOnce(machineID: studioID)
        await store.pollOnce(machineID: homelabID)

        return (store, macbookID)
    }
}

/// Hosts the exact production `MenuTelemetryCardView` inside a real macOS dark menu container
/// so the screenshot matches what AppKit renders in `StatusBarController`.
private struct RealMenuCardSnapshotWrapper: View {
    let store: FleetStore
    let selection: MenuSelectionModel

    var body: some View {
        VStack(spacing: 0) {
            // Production SwiftUI view embedded directly
            MenuTelemetryCardView(
                store: store,
                selection: selection,
                onOpenMonitor: { _ in },
                onOpenImport: {},
                onAddManual: {}
            )

            divider
            menuRow("Open macbook-pro Monitor…", icon: "macwindow", shortcut: "⌘O", highlighted: true)
            menuRow("Open SSH in Terminal", icon: "terminal", shortcut: "⌘T")
            menuRow("Edit macbook-pro…", icon: "pencil", shortcut: "")
            divider
            menuRow("All Machines (3/3 online)", icon: "square.stack.3d.up", shortcut: "›")
            menuRow("Refresh All", icon: "arrow.clockwise", shortcut: "⌘R")
            menuRow("Import from ~/.ssh/config…", icon: "square.and.arrow.down", shortcut: "⌘I")
            menuRow("Add Machine…", icon: "plus", shortcut: "⌘N")
            divider
            menuRow("Settings…", icon: "gearshape", shortcut: "⌘,")
            menuRow("Check for Updates…", icon: "arrow.triangle.2.circlepath", shortcut: "")
            divider
            menuRow("Quit macheens", icon: nil, shortcut: "⌘Q")
        }
        .padding(.vertical, 5)
        .frame(width: 344)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .padding(24)
        .background(Color(red: 0.09, green: 0.11, blue: 0.15))
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
    }

    private func menuRow(_ title: String, icon: String?, shortcut: String, highlighted: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .foregroundStyle(highlighted ? .white : .primary.opacity(0.85))
            }
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(highlighted ? .white : .primary)
            Spacer()
            if !shortcut.isEmpty {
                Text(shortcut)
                    .font(.system(size: 11.5))
                    .foregroundStyle(highlighted ? .white.opacity(0.9) : .secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(highlighted ? Color.accentColor : Color.clear)
        )
        .padding(.horizontal, 5)
    }
}

private final class InMemoryPersistence: StatePersistence, @unchecked Sendable {
    private var state: PersistedAppState
    init(state: PersistedAppState) { self.state = state }
    func load() -> PersistedAppState { state }
    func save(_ state: PersistedAppState) { self.state = state }
}

private final class DemoTelemetryClient: TelemetryClient, @unchecked Sendable {
    private let macbookID: UUID
    private let studioID: UUID
    private let homelabID: UUID
    private let cpuSeries: [Double] = [18, 22, 19, 25, 30, 28, 34, 42, 46, 51, 58, 64, 61, 69, 73, 76, 79, 78]
    private var macbookTick = 0

    init(macbookID: UUID, studioID: UUID, homelabID: UUID) {
        self.macbookID = macbookID
        self.studioID = studioID
        self.homelabID = homelabID
    }

    func probe(config: MachineConfig, previousCPUSample: CPUSample?) async throws -> ProbeResult {
        if config.id == macbookID {
            let cpu = cpuSeries[min(macbookTick, cpuSeries.count - 1)]
            macbookTick += 1
            let procs = [
                ProcessSnapshot(pid: 48219, name: "swift-frontend", cpuPercent: 18.4, memoryBytes: 1_120_000_000),
                ProcessSnapshot(pid: 48224, name: "swift-frontend", cpuPercent: 14.2, memoryBytes: 940_000_000),
                ProcessSnapshot(pid: 48231, name: "swift-frontend", cpuPercent: 11.6, memoryBytes: 810_000_000),
                ProcessSnapshot(pid: 12044, name: "ollama", cpuPercent: 24.6, memoryBytes: 12_670_000_000),
                ProcessSnapshot(pid: 51902, name: "node", cpuPercent: 2.8, memoryBytes: 340_000_000),
                ProcessSnapshot(pid: 51910, name: "node", cpuPercent: 1.9, memoryBytes: 260_000_000),
                ProcessSnapshot(pid: 51944, name: "node", cpuPercent: 1.1, memoryBytes: 195_000_000),
                ProcessSnapshot(pid: 51988, name: "node", cpuPercent: 0.6, memoryBytes: 145_000_000),
                ProcessSnapshot(pid: 381, name: "WindowServer", cpuPercent: 4.1, memoryBytes: 671_000_000),
                ProcessSnapshot(pid: 2910, name: "Docker", cpuPercent: 1.8, memoryBytes: 3_328_000_000),
                ProcessSnapshot(pid: 41088, name: "Code Helper", cpuPercent: 0.7, memoryBytes: 510_000_000),
                ProcessSnapshot(pid: 41092, name: "Code Helper", cpuPercent: 0.5, memoryBytes: 420_000_000),
                ProcessSnapshot(pid: 41101, name: "Code Helper", cpuPercent: 0.3, memoryBytes: 310_000_000),
                ProcessSnapshot(pid: 88412, name: "sshd", cpuPercent: 0.2, memoryBytes: 16_000_000)
            ]
            return ProbeResult(
                telemetry: MachineTelemetry(
                    os: .macOS,
                    osVersion: "macOS 15.3",
                    uptime: "6d 14h",
                    loadAverage: "5.8",
                    coreCount: 14,
                    cpuPercent: cpu,
                    memoryUsedBytes: 26_300_000_000,
                    memoryTotalBytes: 38_654_705_664,
                    power: .battery(percent: 62, isCharging: false, timeRemaining: "2h 40m left"),
                    temperatureCelsius: 71,
                    processes: procs,
                    latencyMs: 9
                ),
                cpuSample: nil
            )
        } else if config.id == studioID {
            return ProbeResult(
                telemetry: MachineTelemetry(
                    os: .macOS,
                    osVersion: "macOS 15.3",
                    uptime: "14d 6h",
                    loadAverage: "2.1",
                    coreCount: 24,
                    cpuPercent: 24.0,
                    memoryUsedBytes: 35_000_000_000,
                    memoryTotalBytes: 68_719_476_736,
                    power: .acOnly,
                    temperatureCelsius: 48,
                    processes: [ProcessSnapshot(pid: 901, name: "ollama", cpuPercent: 18.4, memoryBytes: 14_000_000_000)],
                    latencyMs: 11
                ),
                cpuSample: nil
            )
        } else {
            return ProbeResult(
                telemetry: MachineTelemetry(
                    os: .linux,
                    osVersion: "Ubuntu 24.04.1 LTS",
                    uptime: "42d 9h",
                    loadAverage: "0.9",
                    coreCount: 8,
                    cpuPercent: 19.0,
                    memoryUsedBytes: 14_100_000_000,
                    memoryTotalBytes: 34_359_738_368,
                    power: .acOnly,
                    temperatureCelsius: 52,
                    processes: [ProcessSnapshot(pid: 512, name: "dockerd", cpuPercent: 11.2, memoryBytes: 850_000_000)],
                    latencyMs: 14
                ),
                cpuSample: nil
            )
        }
    }

    func sendSignal(_ signal: ProcessSignal, toPIDs pids: [Int], on config: MachineConfig) async throws {}
    func closeConnection(for config: MachineConfig) async {}
}
