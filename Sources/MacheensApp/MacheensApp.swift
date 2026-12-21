import AppKit
import MacheensCore
import SwiftUI

@main
struct MacheensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Windows are managed directly via AppDelegate's WindowManager + NSStatusItem/NSMenu.
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: FleetStore?
    private var updater: UpdateService?
    private var windowManager: WindowManager?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let flagIdx = args.firstIndex(of: "--render-screenshots"), flagIdx + 1 < args.count {
            let outputDir = URL(fileURLWithPath: args[flagIdx + 1], isDirectory: true)
            ScreenshotCapture.run(outputDirectory: outputDir)
            return
        }

        NSApp.setActivationPolicy(.accessory)

        let fleetStore = FleetStore()
        let updateService = UpdateService(autoCheckEnabled: fleetStore.preferences.autoCheckForUpdates)
        let manager = WindowManager(store: fleetStore, updater: updateService)
        let controller = StatusBarController(store: fleetStore, updater: updateService, windowManager: manager)

        self.store = fleetStore
        self.updater = updateService
        self.windowManager = manager
        self.statusBarController = controller
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
