import Foundation
import Observation

/// Everything the user can change, kept in the user defaults.
@MainActor
@Observable
final class Preferences {
    private enum Key {
        static let ignoredBundleIDs = "ignoredBundleIDs"
        static let animatesOpenAndClose = "animatesOpenAndClose"
        static let opensOnPreviousApp = "opensOnPreviousApp"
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

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.animatesOpenAndClose: true,
            Key.opensOnPreviousApp: true,
        ])
        ignoredBundleIDs = Set(defaults.stringArray(forKey: Key.ignoredBundleIDs) ?? [])
        animatesOpenAndClose = defaults.bool(forKey: Key.animatesOpenAndClose)
        opensOnPreviousApp = defaults.bool(forKey: Key.opensOnPreviousApp)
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
