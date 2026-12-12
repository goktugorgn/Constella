import AppKit
import Combine
import ConstellaCore
import Network
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = ShareController(store: JSONShareStore.applicationSupport, system: MacMountSystem())
    private let notifications = ConnectionNotifications()
    private let pathMonitor = NWPathMonitor()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var timer: Timer?
    private var settingsWindow: NSWindow?
    private var notificationSubscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        notificationSubscription = controller.connectionEvents.sink { [weak self] in self?.notifications.post($0) }
        Task { await notifications.refreshAuthorization() }
        if let image = NSImage(systemSymbolName: "externaldrive.connected.to.line.below",
                               accessibilityDescription: "Constella") {
            image.isTemplate = true
            statusItem.button?.image = image
        } else {
            statusItem.button?.title = "Constella"
        }
        statusItem.button?.toolTip = "Constella"
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        rebuildMenu()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(volumeWillUnmount(_:)),
                              name: NSWorkspace.willUnmountNotification, object: nil)
        workspace.addObserver(self, selector: #selector(volumeDidUnmount(_:)),
                              name: NSWorkspace.didUnmountNotification, object: nil)
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(environmentChanged), name: name, object: nil)
        }
        pathMonitor.pathUpdateHandler = { @Sendable [weak self] _ in
            Task { @MainActor in self?.controller.refresh() }
        }
        pathMonitor.start(queue: DispatchQueue(label: "Constella.NetworkChanges"))

        timer = Timer.scheduledTimer(timeInterval: 15, target: self,
                                     selector: #selector(environmentChanged), userInfo: nil, repeats: true)
        controller.refresh()
    }

    static func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Constella", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        return mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        notificationSubscription?.cancel()
        timer?.invalidate()
        pathMonitor.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func menuWillOpen(_ menu: NSMenu) {
        controller.refresh()
        rebuildMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    @objc private func environmentChanged() { controller.refresh() }

    @objc private func volumeWillUnmount(_ notification: Notification) {
        if let path = volumePath(from: notification) { controller.volumeWillUnmount(at: path) }
    }

    @objc private func volumeDidUnmount(_ notification: Notification) {
        if let path = volumePath(from: notification) { controller.volumeDidUnmount(at: path) }
    }

    private func volumePath(from notification: Notification) -> String? {
        if let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
            return url.path
        }
        return notification.userInfo?["NSDevicePath"] as? String
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        if controller.settings.shares.isEmpty {
            menu.addItem(disabledItem("No shares"))
        }

        for fileProtocol in ShareProtocol.allCases {
            let shares = controller.settings.shares(for: fileProtocol)
            guard !shares.isEmpty else { continue }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title: fileProtocol.title))
            shares.forEach { menu.addItem(shareMenuItem(for: $0)) }
        }

        if let error = controller.storageError ?? controller.systemError {
            menu.addItem(.separator())
            let message = disabledItem(error)
            message.toolTip = error
            menu.addItem(message)
        }
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("Quit Constella", #selector(quit), key: "q"))
    }

    private func shareMenuItem(for share: Share) -> NSMenuItem {
        let status = controller.statuses[share.id] ?? .disconnected
        let row = NSMenuItem(title: "\(share.name) · \(controller.protocolLabel(for: share)) — \(label(for: status))", action: nil, keyEquivalent: "")
        let actions = NSMenu()
        actions.autoenablesItems = false
        switch status {
        case .mounted, .unreachable:
            let open = item("Open in Finder", #selector(openInFinder(_:)), id: share.id)
            if case .unreachable = status { open.isEnabled = false }
            actions.addItem(open)
            actions.addItem(item("Disconnect", #selector(disconnect(_:)), id: share.id))
            if controller.forceDisconnectCandidate(for: share.id) != nil {
                actions.addItem(item("Force Disconnect…", #selector(forceDisconnect(_:)), id: share.id))
            }
        case .connecting, .disconnecting:
            actions.addItem(disabledItem(label(for: status)))
        case .disconnected, .paused, .failed:
            let connect = item("Connect", #selector(connect(_:)), id: share.id)
            let connectAndOpen = item("Connect and Open in Finder", #selector(connectAndOpenInFinder(_:)), id: share.id)
            let canConnect = controller.canConnect(share.id)
            connect.isEnabled = canConnect
            connectAndOpen.isEnabled = canConnect
            actions.addItem(connect)
            actions.addItem(connectAndOpen)
        }
        if let details = connectionDetailsItem(for: share) {
            actions.addItem(.separator())
            actions.addItem(details)
        }
        if let error = controller.lastError(for: share.id) {
            let message = disabledItem(error)
            message.toolTip = error
            actions.addItem(.separator())
            actions.addItem(message)
        }
        row.submenu = actions
        return row
    }

    private func connectionDetailsItem(for share: Share) -> NSMenuItem? {
        let details = controller.connectionDetails(for: share.id)
        let attempt = controller.lastConnectionAttempt(for: share.id)
        guard details != nil || attempt != nil else { return nil }

        let submenu = NSMenu()
        submenu.autoenablesItems = false
        if let details {
            let address: String
            switch details.addressRole {
            case .primary: address = "\(details.server) (Primary)"
            case .backup: address = "\(details.server) (Backup)"
            case nil: address = details.server
            }
            submenu.addItem(disabledItem("Server: \(address)"))
            submenu.addItem(disabledItem("Mount path: \(details.path)"))
            submenu.addItem(disabledItem("\(share.connectionProtocol.title) version: \(details.negotiatedVersion ?? "Unavailable")"))
        }
        if let attempt {
            let date = attempt.finishedAt.formatted(date: .abbreviated, time: .standard)
            let result = attempt.error == nil ? "Connected" : "Failed"
            let row = disabledItem("Last connection attempt: \(date) — \(result)")
            row.toolTip = attempt.error
            submenu.addItem(row)
        }
        let item = NSMenuItem(title: "Connection Details", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private func label(for status: ShareStatus) -> String {
        switch status {
        case .disconnected: "Disconnected"
        case .paused: "Manually disconnected"
        case .connecting: "Connecting…"
        case .disconnecting: "Disconnecting…"
        case .mounted: "Connected"
        case .unreachable: "Server not responding"
        case .failed: "Connection error"
        }
    }

    private func item(_ title: String, _ action: Selector, id: UUID? = nil, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = id
        return item
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func connect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        Task { await controller.connect(id) }
    }

    @objc private func connectAndOpenInFinder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        Task {
            guard let path = await controller.connectForFinder(id) else { return }
            openInFinder(at: path)
        }
    }

    @objc private func disconnect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        disconnect(id, forceIfMatching: nil)
    }

    @objc private func forceDisconnect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let target = controller.forceDisconnectCandidate(for: id),
              let name = controller.settings.shares.first(where: { $0.id == id })?.name else { return }
        let confirmation = NSAlert()
        confirmation.alertStyle = .warning
        confirmation.messageText = "Force disconnect \(name)?"
        confirmation.informativeText = "Pending writes to this share may be lost."
        confirmation.addButton(withTitle: "Cancel")
        confirmation.addButton(withTitle: "Force Disconnect").hasDestructiveAction = true
        NSApp.activate()
        if confirmation.runModal() == .alertSecondButtonReturn {
            disconnect(id, forceIfMatching: target)
        }
    }

    private func disconnect(_ id: UUID, forceIfMatching target: MountedShare?) {
        Task {
            guard let error = await controller.disconnect(id, forceIfMatching: target) else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn’t disconnect the share"
            alert.informativeText = error
            if target == nil, controller.forceDisconnectCandidate(for: id) != nil {
                alert.informativeText += "\n\nForce Disconnect is available in the share’s menu."
            }
            NSApp.activate()
            alert.runModal()
        }
    }

    @objc private func openInFinder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let path = controller.volumePath(for: id) else { return }
        openInFinder(at: path)
    }

    private func openInFinder(at path: String) {
        guard !NSWorkspace.shared.open(URL(filePath: path, directoryHint: .isDirectory)) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn’t open the share in Finder"
        alert.informativeText = path
        NSApp.activate()
        alert.runModal()
    }

    @objc private func showSettings() {
        Task { await notifications.refreshAuthorization() }
        if settingsWindow == nil {
            let content = NSHostingController(rootView: SettingsView(controller: controller, notifications: notifications))
            let window = NSWindow(contentViewController: content)
            window.title = "Constella Settings"
            window.isReleasedWhenClosed = false
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
