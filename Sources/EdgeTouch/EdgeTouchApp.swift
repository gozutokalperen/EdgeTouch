import AppKit

@main
final class EdgeTouchAppDelegate: NSObject, NSApplicationDelegate {
    private var settings: AppSettings!
    private var hudController: SliderHUDController!
    private var systemController: SystemController!
    private var trackpadMonitor: TrackpadMonitor!
    private var updateManager: UpdateManager!
    private var menuBarController: MenuBarController!

    static func main() {
        let app = NSApplication.shared
        let delegate = EdgeTouchAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let settings = AppSettings()
        let hudController = SliderHUDController(settings: settings)
        let systemController = SystemController(
            onHUDUpdate: { state in
                Task { @MainActor in
                    hudController.show(state: state)
                }
            },
            onGestureEnd: {
                Task { @MainActor in
                    hudController.scheduleHide()
                }
            }
        )

        let trackpadMonitor = TrackpadMonitor(
            configuration: settings.snapshot(),
            onEvents: { events in
                systemController.handle(events)
            }
        )

        let updateManager = UpdateManager(settings: settings)
        let menuBarController = MenuBarController(
            settings: settings,
            updateManager: updateManager,
            onRefreshEventTap: {
                trackpadMonitor.refreshEventTapIfNeeded()
            }
        )

        settings.onChange = { [weak trackpadMonitor, weak menuBarController] snapshot in
            trackpadMonitor?.updateConfiguration(snapshot)
            menuBarController?.updateMenuState()
        }
        settings.onUpdateSettingsChange = { [weak updateManager] in
            updateManager?.reconfigureScheduler(triggerInitialCheck: false)
        }

        self.settings = settings
        self.hudController = hudController
        self.systemController = systemController
        self.trackpadMonitor = trackpadMonitor
        self.updateManager = updateManager
        self.menuBarController = menuBarController

        trackpadMonitor.start()
        updateManager.startScheduler()
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateManager?.stopScheduler()
        trackpadMonitor?.stop()
    }
}
