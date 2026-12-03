import Foundation
import Observation
import ServiceManagement

/// Everything the user can change, kept in the user defaults.
@MainActor
@Observable
final class Preferences {
    private enum Key {
        static let ignoredBundleIDs = "ignoredBundleIDs"
        static let animatesOpenAndClose = "animatesOpenAndClose"
        static let opensOnPreviousApp = "opensOnPreviousApp"
        static let confirmsQuit = "confirmsQuit"
    }

    /// Apps that never appear on the disk, by bundle identifier.
    private(set) var ignoredBundleIDs: Set<String>

    /// Whether the disk animates in and out. Off means it appears and disappears at once.
    var animatesOpenAndClose: Bool {
        didSet { defaults.set(animatesOpenAndClose, forKey: Key.animatesOpenAndClose) }
    }

    /// Whether the ⌘Tab that opens the disk already counts as a step. On, the disk opens with
    /// the previously used app selected, as the system switcher does. Off, it opens on the
    /// current app and nothing changes until the user picks something.
    var opensOnPreviousApp: Bool {
        didSet { defaults.set(opensOnPreviousApp, forKey: Key.opensOnPreviousApp) }
    }

    /// Whether the Quit button asks first. Turned off by the alert's "Don't ask again" checkbox.
    var confirmsQuit: Bool {
        didSet { defaults.set(confirmsQuit, forKey: Key.confirmsQuit) }
    }

    /// Whether macOS opens 0tab at login. The system keeps this, not the user defaults, so it
    /// also reflects changes made in System Settings > General > Login Items.
    var opensAtLogin: Bool {
        get { loginItemEnabled }
        set {
            guard newValue != loginItemEnabled else { return }
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("0tab: could not change the login item: \(error)")
            }
            loginItemEnabled = SMAppService.mainApp.status == .enabled
        }
    }

    private var loginItemEnabled: Bool

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.animatesOpenAndClose: true,
            Key.opensOnPreviousApp: true,
            Key.confirmsQuit: true,
        ])
        ignoredBundleIDs = Set(defaults.stringArray(forKey: Key.ignoredBundleIDs) ?? [])
        animatesOpenAndClose = defaults.bool(forKey: Key.animatesOpenAndClose)
        opensOnPreviousApp = defaults.bool(forKey: Key.opensOnPreviousApp)
        confirmsQuit = defaults.bool(forKey: Key.confirmsQuit)
        loginItemEnabled = SMAppService.mainApp.status == .enabled
    }

    /// Picks up a change made in System Settings while 0tab was running.
    func refreshOpensAtLogin() {
        loginItemEnabled = SMAppService.mainApp.status == .enabled
    }

    func ignore(_ bundleID: String) {
        guard ignoredBundleIDs.insert(bundleID).inserted else { return }
        saveIgnored()
    }

    func stopIgnoring(_ bundleID: String) {
        guard ignoredBundleIDs.remove(bundleID) != nil else { return }
        saveIgnored()
    }

    private func saveIgnored() {
        defaults.set(ignoredBundleIDs.sorted(), forKey: Key.ignoredBundleIDs)
    }
}
