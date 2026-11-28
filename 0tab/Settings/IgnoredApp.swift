import AppKit
import UniformTypeIdentifiers

/// How an ignored app is shown in the settings list, whether or not it is running.
struct IgnoredApp: Identifiable {
    let bundleID: String
    let name: String
    let icon: NSImage

    var id: String { bundleID }

    @MainActor
    init(bundleID: String) {
        self.bundleID = bundleID
        let workspace = NSWorkspace.shared
        if let url = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            icon = workspace.icon(forFile: url.path)
        } else {
            // Not installed any more. Keep the entry so it can still be removed.
            name = bundleID
            icon = workspace.icon(for: .applicationBundle)
        }
    }
}
