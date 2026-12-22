import AppKit
import MacheensCore
import SwiftUI

/// Manages pop-out native macOS windows cleanly from an LSUIElement menu bar app.
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    private let store: FleetStore
    private let updater: UpdateService

    private var detailWindows: [UUID: NSWindow] = [:]
    private var importWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var editorWindow: NSWindow?

    init(store: FleetStore, updater: UpdateService) {
        self.store = store
        self.updater = updater
        super.init()
    }

    func openMachineMonitor(machineID: UUID) {
        if let existing = detailWindows[machineID] {
            bringToFront(existing)
            return
        }

        let name = store.state(for: machineID)?.config.name ?? "Machine"
        let rootView = MachineDetailWindowView(
            store: store,
            machineID: machineID,
            onOpenEdit: { [weak self] id in self?.openMachineEditor(editingID: id) }
        )
        let window = makeWindow(
            title: "\(name) — macheens",
            size: NSSize(width: 680, height: 540),
            minSize: NSSize(width: 540, height: 420),
            rootView: rootView
        )
        window.identifier = NSUserInterfaceItemIdentifier("detail-\(machineID.uuidString)")
        detailWindows[machineID] = window
        bringToFront(window)
    }

    func openSSHImport() {
        if let existing = importWindow {
            bringToFront(existing)
            return
        }

        let rootView = SSHConfigImportView(
            store: store,
            onClose: { [weak self] in self?.importWindow?.close() },
            onAddManual: { [weak self] in
                self?.importWindow?.close()
                self?.openMachineEditor(editingID: nil)
            }
        )
        let window = makeWindow(
            title: "Import from ~/.ssh/config",
            size: NSSize(width: 520, height: 500),
            minSize: NSSize(width: 440, height: 380),
            rootView: rootView
        )
        importWindow = window
        bringToFront(window)
    }

    func openMachineEditor(editingID: UUID?) {
        editorWindow?.close()
        let title = editingID == nil ? "Add Machine" : "Edit Machine"
        let rootView = AddMachineView(
            store: store,
            editingID: editingID,
            onClose: { [weak self] in self?.editorWindow?.close() },
            onOpenImport: { [weak self] in
                self?.editorWindow?.close()
                self?.openSSHImport()
            }
        )
        let window = makeWindow(
            title: title,
            size: NSSize(width: 460, height: 380),
            minSize: NSSize(width: 400, height: 330),
            rootView: rootView
        )
        editorWindow = window
        bringToFront(window)
    }

    func openSettings() {
        if let existing = settingsWindow {
            bringToFront(existing)
            return
        }

        let rootView = SettingsWindowView(
            store: store,
            updater: updater,
            onOpenMonitor: { [weak self] id in self?.openMachineMonitor(machineID: id) },
            onOpenEdit: { [weak self] id in self?.openMachineEditor(editingID: id) },
            onOpenImport: { [weak self] in self?.openSSHImport() }
        )
        let window = makeWindow(
            title: "macheens Settings",
            size: NSSize(width: 500, height: 500),
            minSize: NSSize(width: 440, height: 420),
            rootView: rootView
        )
        settingsWindow = window
        bringToFront(window)
    }

    private func makeWindow<Content: View>(
        title: String,
        size: NSSize,
        minSize: NSSize,
        rootView: Content
    ) -> NSWindow {
        let controller = NSHostingController(rootView: rootView)
        // Prevent NSHostingController from shrinking NSWindow to NavigationStack's tiny minimum intrinsic size
        controller.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = minSize
        window.contentViewController = controller
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window == importWindow { importWindow = nil }
        if window == settingsWindow { settingsWindow = nil }
        if window == editorWindow { editorWindow = nil }
        for (id, w) in detailWindows where w == window {
            detailWindows[id] = nil
        }
    }
}

/// Native AppKit `NSStatusItem` + `NSMenu` controller (CodexBar pattern):
/// embeds a live, reused SwiftUI `NSHostingView` telemetry card inside a real `NSMenu`
/// above crisp native macOS menu actions.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let store: FleetStore
    private let updater: UpdateService
    private let windowManager: WindowManager
    private let selection = MenuSelectionModel()

    private let statusItem: NSStatusItem
    private let menu: NSMenu
    private let cardHostingView: NSHostingView<MenuTelemetryCardView>
    private var selectedMonitorItem: NSMenuItem?
    private var selectedEditItem: NSMenuItem?
    private var isMenuOpen = false
    private var needsButtonUpdateAfterClose = false
    private var lastRenderedButtonSymbol: String?
    private var lastRenderedButtonTitle: String?

    init(store: FleetStore, updater: UpdateService, windowManager: WindowManager) {
        self.store = store
        self.updater = updater
        self.windowManager = windowManager

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.menu = NSMenu()

        // Create persistent NSHostingView once (avoiding re-allocation churn on menu open)
        let placeholder = MenuTelemetryCardView(
            store: store,
            selection: selection,
            onOpenMonitor: { _ in },
            onOpenImport: {},
            onAddManual: {}
        )
        self.cardHostingView = NSHostingView(rootView: placeholder)

        super.init()

        self.cardHostingView.rootView = MenuTelemetryCardView(
            store: store,
            selection: selection,
            onOpenMonitor: { [weak self] id in
                self?.menu.cancelTracking()
                self?.windowManager.openMachineMonitor(machineID: id)
            },
            onOpenImport: { [weak self] in
                self?.menu.cancelTracking()
                self?.windowManager.openSSHImport()
            },
            onAddManual: { [weak self] in
                self?.menu.cancelTracking()
                self?.windowManager.openMachineEditor(editingID: nil)
            }
        )

        self.menu.delegate = self
        self.menu.autoenablesItems = false
        self.statusItem.menu = menu

        updateStatusButton()
        observeStore()
        observeSelection()
    }

    private func observeStore() {
        withObservationTracking {
            _ = store.onlineCount
            _ = store.totalCount
            _ = store.hasElevatedMachine
            _ = store.hasOfflineMachine
            _ = store.peakCPUPercent
            _ = store.preferences.menuBarStyle
            _ = updater.status
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Never mutate NSStatusItem or NSMenu layout while the menu/submenu is open;
                // AppKit redraws and flashes open submenus when status bar or menu geometry changes.
                if self.isMenuOpen {
                    self.needsButtonUpdateAfterClose = true
                } else {
                    self.updateStatusButton()
                }
                self.observeStore()
            }
        }
    }

    private func observeSelection() {
        withObservationTracking {
            _ = selection.selectedMachineID
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isMenuOpen {
                    self.updateSelectedActionTitles()
                }
                self.observeSelection()
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }

        let symbolName: String = (store.hasOfflineMachine && store.onlineCount == 0 && store.totalCount > 0)
            ? "exclamationmark.triangle"
            : "server.rack"

        if symbolName != lastRenderedButtonSymbol {
            if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "macheens") {
                img.isTemplate = true
                button.image = img
                button.imagePosition = .imageLeading
                lastRenderedButtonSymbol = symbolName
            }
        }

        let titleText: String
        if store.totalCount == 0 {
            titleText = ""
        } else {
            switch store.preferences.menuBarStyle {
            case .iconOnly:
                titleText = ""
            case .onlineCount:
                titleText = " \(store.onlineCount)/\(store.totalCount)"
            case .peakLoad:
                if store.hasElevatedMachine {
                    titleText = " \(store.peakCPUPercent)%"
                } else {
                    titleText = " \(store.onlineCount)/\(store.totalCount)"
                }
            }
        }

        if titleText != lastRenderedButtonTitle {
            button.attributedTitle = NSAttributedString(
                string: titleText,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                ]
            )
            lastRenderedButtonTitle = titleText
        }
    }

    private func resizeCardView() {
        cardHostingView.layoutSubtreeIfNeeded()
        let fitting = cardHostingView.fittingSize
        let width: CGFloat = 344
        let height = max(92, ceil(fitting.height))
        if abs(cardHostingView.frame.height - height) > 1 || abs(cardHostingView.frame.width - width) > 1 {
            cardHostingView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        }
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        if selection.selectedMachineID == nil || store.state(for: selection.selectedMachineID!) == nil {
            selection.selectedMachineID = store.machines.first?.id
        }
        rebuildMenu()
        if let lastPoll = store.lastPollAt, Date().timeIntervalSince(lastPoll) > 3 {
            store.refreshAll()
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        if needsButtonUpdateAfterClose {
            needsButtonUpdateAfterClose = false
            updateStatusButton()
        }
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        // Update item at top when a newer GitHub Release is available
        if let release = updater.status.availableRelease {
            let title: String
            switch updater.status {
            case .downloading: title = "Downloading \(release.tagName)…"
            case .verifying: title = "Verifying \(release.tagName)…"
            case .installing: title = "Restarting with \(release.tagName)…"
            default:
                title = updater.isRunningFromWritableAppBundle
                    ? "Update Available: \(release.tagName) — Install & Relaunch"
                    : "Update Available: \(release.tagName) — Download"
            }
            let item = NSMenuItem(title: title, action: #selector(installUpdateAction), keyEquivalent: "")
            item.target = self
            item.isEnabled = !updater.status.isBusy
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(item)
            menu.addItem(.separator())
        }

        // Embedded CodexBar-style SwiftUI live card
        resizeCardView()
        let cardItem = NSMenuItem()
        cardItem.view = cardHostingView
        menu.addItem(cardItem)

        menu.addItem(.separator())

        // Selected machine quick actions
        selectedMonitorItem = nil
        selectedEditItem = nil
        if let selected = selectedMachine {
            let monitorItem = NSMenuItem(
                title: "Open \(selected.config.name) Monitor…",
                action: #selector(openSelectedMonitorAction),
                keyEquivalent: "o"
            )
            monitorItem.target = self
            monitorItem.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
            selectedMonitorItem = monitorItem
            menu.addItem(monitorItem)

            let sshItem = NSMenuItem(
                title: "Open SSH in Terminal",
                action: #selector(openSelectedSSHAction),
                keyEquivalent: "t"
            )
            sshItem.target = self
            sshItem.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
            menu.addItem(sshItem)

            let editItem = NSMenuItem(
                title: "Edit \(selected.config.name)…",
                action: #selector(editSelectedAction),
                keyEquivalent: ""
            )
            editItem.target = self
            editItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
            selectedEditItem = editItem
            menu.addItem(editItem)

            menu.addItem(.separator())
        }

        // All Machines submenu when 2+ machines configured
        if store.machines.count > 1 {
            let fleetMenu = NSMenu()
            for machine in store.machines {
                let summary: String
                if let t = machine.telemetry, machine.status.isOnline {
                    summary = "\(machine.config.name)  —  CPU \(Int(t.cpuPercent.rounded()))% · RAM \(Int(t.memoryPercent.rounded()))%\(t.formattedTemperature.map { " · \($0)" } ?? "") · \(t.power.shortDisplay)"
                } else {
                    summary = "\(machine.config.name)  —  Offline"
                }
                let mItem = NSMenuItem(title: summary, action: #selector(openSpecificMonitorAction(_:)), keyEquivalent: "")
                mItem.target = self
                mItem.representedObject = machine.id
                mItem.image = NSImage(
                    systemSymbolName: machine.telemetry?.os == .macOS ? "laptopcomputer" : "server.rack",
                    accessibilityDescription: nil
                )
                fleetMenu.addItem(mItem)
            }
            let fleetItem = NSMenuItem(
                title: "All Machines (\(store.onlineCount)/\(store.totalCount) online)",
                action: nil,
                keyEquivalent: ""
            )
            fleetItem.submenu = fleetMenu
            fleetItem.image = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)
            menu.addItem(fleetItem)
        }

        let refreshItem = NSMenuItem(title: "Refresh All", action: #selector(refreshAllAction), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(refreshItem)

        let importItem = NSMenuItem(title: "Import from ~/.ssh/config…", action: #selector(openImportAction), keyEquivalent: "i")
        importItem.target = self
        importItem.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
        menu.addItem(importItem)

        let addItem = NSMenuItem(title: "Add Machine…", action: #selector(addMachineAction), keyEquivalent: "n")
        addItem.target = self
        addItem.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        menu.addItem(addItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        let updateCheckItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkUpdatesAction), keyEquivalent: "")
        updateCheckItem.target = self
        updateCheckItem.isEnabled = !updater.status.isBusy
        updateCheckItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        menu.addItem(updateCheckItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit macheens", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func updateSelectedActionTitles() {
        guard let selected = selectedMachine else { return }
        let monitorTitle = "Open \(selected.config.name) Monitor…"
        let editTitle = "Edit \(selected.config.name)…"
        if selectedMonitorItem?.title != monitorTitle {
            selectedMonitorItem?.title = monitorTitle
        }
        if selectedEditItem?.title != editTitle {
            selectedEditItem?.title = editTitle
        }
    }

    private var selectedMachine: MachineState? {
        if let id = selection.selectedMachineID, let match = store.state(for: id) {
            return match
        }
        return store.machines.first
    }

    // MARK: - Actions

    @objc private func openSelectedMonitorAction() {
        guard let selected = selectedMachine else { return }
        windowManager.openMachineMonitor(machineID: selected.id)
    }

    @objc private func openSpecificMonitorAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        selection.selectedMachineID = id
        windowManager.openMachineMonitor(machineID: id)
    }

    @objc private func openSelectedSSHAction() {
        guard let selected = selectedMachine else { return }
        TerminalLauncher.openSSH(for: selected.config)
    }

    @objc private func editSelectedAction() {
        guard let selected = selectedMachine else { return }
        windowManager.openMachineEditor(editingID: selected.id)
    }

    @objc private func refreshAllAction() {
        store.refreshAll()
    }

    @objc private func openImportAction() {
        windowManager.openSSHImport()
    }

    @objc private func addMachineAction() {
        windowManager.openMachineEditor(editingID: nil)
    }

    @objc private func openSettingsAction() {
        windowManager.openSettings()
    }

    @objc private func checkUpdatesAction() {
        Task {
            await updater.checkForUpdates(userInitiated: true)
            windowManager.openSettings()
        }
    }

    @objc private func installUpdateAction() {
        Task {
            await updater.installAvailableUpdate()
        }
    }

    @objc private func quitAction() {
        NSApplication.shared.terminate(nil)
    }
}
