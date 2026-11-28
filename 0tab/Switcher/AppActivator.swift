import AppKit

/// Brings an app to the front the way the system switcher does.
@MainActor
enum AppActivator {
    static func activate(_ app: NSRunningApplication) {
        guard !app.isTerminated else { return }
        if app.isHidden { app.unhide() }
        app.activate(options: [.activateAllWindows])

        // Two things can leave the user looking at nothing: the system declining the
        // activation request, and an app that has no window to show. Reopening the app, as
        // a click on its Dock icon would, covers both.
        let pid = app.processIdentifier
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !app.isTerminated else { return }
            let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            if !isFrontmost || !hasWindowOnScreen(pid: pid) {
                reopen(app)
            }
        }
    }

    private static func reopen(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func hasWindowOnScreen(pid: pid_t) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains { window in
            guard
                (window[kCGWindowOwnerPID] as? pid_t) == pid,
                (window[kCGWindowLayer] as? Int) == 0,
                let bounds = window[kCGWindowBounds] as? [String: CGFloat]
            else { return false }
            return (bounds["Width"] ?? 0) > 60 && (bounds["Height"] ?? 0) > 60
        }
    }
}
