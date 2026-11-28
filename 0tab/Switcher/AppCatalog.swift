import AppKit
import UniformTypeIdentifiers

/// One running app as it appears on the disk.
struct AppItem: Identifiable, Equatable {
    let id: pid_t
    let app: NSRunningApplication
    let name: String
    let icon: NSImage

    init(app: NSRunningApplication, name: String, icon: NSImage, id: pid_t? = nil) {
        self.id = id ?? app.processIdentifier
        self.app = app
        self.name = name
        self.icon = icon
    }

    static func == (lhs: AppItem, rhs: AppItem) -> Bool { lhs.id == rhs.id }
}

/// Tracks running apps in most-recently-used order, the same order the system switcher uses.
///
/// macOS has no public API for that order, so it is rebuilt from activation notifications
/// and seeded at launch from the front-to-back order of the windows on screen.
@MainActor
final class AppCatalog {
    private var recency: [pid_t] = []
    private var observers: [NSObjectProtocol] = []

    init() {
        seedFromWindowOrder()

        let center = NSWorkspace.shared.notificationCenter
        observers.append(
            center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let pid = Self.pid(from: note)
                MainActor.assumeIsolated { self?.touch(pid) }
            })
        observers.append(
            center.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let pid = Self.pid(from: note)
                MainActor.assumeIsolated { self?.forget(pid) }
            })
    }

    /// Switchable apps, most recently used first.
    func snapshot(ignoring ignored: Set<String>) -> [AppItem] {
        let rank = Dictionary(uniqueKeysWithValues: recency.enumerated().map { ($1, $0) })
        let ownPID = ProcessInfo.processInfo.processIdentifier

        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, !app.isTerminated else { return false }
                guard app.processIdentifier != ownPID else { return false }
                if let bundleID = app.bundleIdentifier, ignored.contains(bundleID) { return false }
                return true
            }
            .enumerated()
            .sorted { lhs, rhs in
                let l = rank[lhs.element.processIdentifier] ?? Int.max
                let r = rank[rhs.element.processIdentifier] ?? Int.max
                // Apps that were never activated keep their launch order, after everything else.
                return l == r ? lhs.offset < rhs.offset : l < r
            }
            .map { _, app in
                AppItem(
                    app: app,
                    name: app.localizedName ?? app.bundleIdentifier ?? "App",
                    icon: app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)
                )
            }
    }

    private func touch(_ pid: pid_t?) {
        guard let pid else { return }
        recency.removeAll { $0 == pid }
        recency.insert(pid, at: 0)
    }

    private func forget(_ pid: pid_t?) {
        guard let pid else { return }
        recency.removeAll { $0 == pid }
    }

    private func seedFromWindowOrder() {
        var seen = Set<pid_t>()
        var order: [pid_t] = []

        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            seen.insert(front)
            order.append(front)
        }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
        for window in windows {
            guard
                (window[kCGWindowLayer] as? Int) == 0,
                let pid = window[kCGWindowOwnerPID] as? pid_t,
                seen.insert(pid).inserted
            else { continue }
            order.append(pid)
        }

        recency = order
    }

    private nonisolated static func pid(from note: Notification) -> pid_t? {
        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
    }
}
