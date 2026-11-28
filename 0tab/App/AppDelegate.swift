import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var switcher: SwitcherController?
    private var settings: SettingsWindowController?
    private var permission: PermissionWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()

        let catalog = AppCatalog()
        let settings = SettingsWindowController(
            preferences: preferences, preview: LivePreview(catalog: catalog, preferences: preferences))
        let switcher = SwitcherController(catalog: catalog, preferences: preferences)
        switcher.onOpenSettings = { [weak settings] in settings?.show() }
        // The settings window has its own disk, so the real one stays closed while it is up.
        settings.onVisibilityChange = { [weak switcher] isVisible in switcher?.isSuspended = isVisible }
        self.settings = settings
        self.switcher = switcher

        #if DEBUG
        // Development switches: `-light` / `-dark` force an appearance, `-demo` opens the
        // disk without the keyboard, `-settings` and `-permission` open those windows.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if arguments.contains("-dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if arguments.contains("-demo") {
            func value(_ name: String) -> String? {
                arguments.firstIndex(of: name).map { arguments[$0 + 1] }
            }
            switcher.runDemo(
                SwitcherController.DemoOptions(
                    appCount: value("-demoApps").flatMap { Int($0) },
                    appPaths: value("-demoIcons")?.split(separator: ":").map(String.init),
                    steps: value("-demoStep").flatMap { Int($0) },
                    backdropPath: value("-demoBackdrop")))
            return
        }
        if arguments.contains("-permission") {
            let permission = PermissionWindowController()
            self.permission = permission
            permission.show(isTrusted: { false }, onGranted: {})
            return
        }
        if arguments.contains("-settings") { settings.show() }
        #endif

        startListening()
    }

    /// The app has no Dock icon or menu bar item, so opening it again is how you reach the
    /// settings without going through the disk.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if permission == nil { settings?.show() }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func startListening() {
        guard let switcher else { return }
        if switcher.startListening() { return }

        let permission = PermissionWindowController()
        self.permission = permission
        permission.show { [weak self] in
            self?.permission = nil
            self?.startListening()
        }
    }

    /// Never shown, but it is what makes ⌘W, ⌘Q and the edit shortcuts work in our windows.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit 0tab", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(
            withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        return main
    }
}
