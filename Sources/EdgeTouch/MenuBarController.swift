import AppKit
import SwiftUI

@MainActor
public final class MenuBarController: NSObject {
    private let settings: AppSettings
    private let updateManager: UpdateManager
    private let onRefreshEventTap: () -> Void
    private var statusItem: NSStatusItem
    private let settingsStatusModel = SettingsStatusModel()
    private var settingsWindow: NSWindow?

    private var statusTitleItem: NSMenuItem?
    private var toggleEnabledItem: NSMenuItem?
    private var edgeItems: [EdgeZone: NSMenuItem] = [:]

    public init(settings: AppSettings, updateManager: UpdateManager, onRefreshEventTap: @escaping () -> Void) {
        self.settings = settings
        self.updateManager = updateManager
        self.onRefreshEventTap = onRefreshEventTap
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        setupMenu()
        updateMenuState()
    }

    private func setupMenu() {
        let menu = NSMenu()

        let statusTitle = NSMenuItem(title: L10n.string("menu.status.active"), action: nil, keyEquivalent: "")
        statusTitle.isEnabled = false
        menu.addItem(statusTitle)
        self.statusTitleItem = statusTitle

        let toggleItem = NSMenuItem(title: L10n.string("menu.action.pause"), action: #selector(toggleEnabled), keyEquivalent: "e")
        toggleItem.target = self
        menu.addItem(toggleItem)
        self.toggleEnabledItem = toggleItem

        menu.addItem(.separator())

        for zone in EdgeZone.allCases {
            let item = NSMenuItem(title: zone.menuTitle, action: #selector(toggleEdge(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = zone.rawValue
            menu.addItem(item)
            edgeItems[zone] = item
        }

        menu.addItem(.separator())

        let checkUpdatesItem = NSMenuItem(title: L10n.string("menu.action.check_updates"), action: #selector(checkForUpdates), keyEquivalent: "u")
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        let settingsItem = NSMenuItem(title: L10n.string("menu.action.settings"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: L10n.string("menu.action.quit"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    public func updateMenuState() {
        if let button = statusItem.button {
            let symbolName = settings.isEnabled ? "hand.draw.fill" : "hand.draw"
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
            if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "EdgeTouch")?.withSymbolConfiguration(config) {
                image.isTemplate = true
                button.image = image
            }
            button.appearsDisabled = !settings.isEnabled
            button.toolTip = L10n.string(settings.isEnabled ? "menu.status.active" : "menu.status.paused")
        }

        statusTitleItem?.title = L10n.string(settings.isEnabled ? "menu.status.active" : "menu.status.paused")
        toggleEnabledItem?.title = L10n.string(settings.isEnabled ? "menu.action.pause" : "menu.action.enable")

        for zone in EdgeZone.allCases {
            edgeItems[zone]?.state = settings.isZoneEnabled(zone) ? .on : .off
        }
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
        updateMenuState()
    }

    @objc private func toggleEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let zone = EdgeZone(rawValue: raw) else {
            return
        }
        settings.toggleZone(zone)
        updateMenuState()
    }

    @objc private func checkForUpdates() {
        openSettings()
        updateManager.checkForUpdates(userInitiated: true)
    }

    @objc public func openSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView(
            settings: settings,
            statusModel: settingsStatusModel,
            updateManager: updateManager,
            onRefreshEventTap: { [weak self] in
                self?.onRefreshEventTap()
            },
            onMenuStateChange: { [weak self] in
                self?.updateMenuState()
            }
        )

        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = L10n.string("settings.window.title")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("EdgeTouchSettingsWindow")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
