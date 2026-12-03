import SwiftUI

/// Everything the disk view draws. Owned and mutated by `SwitcherController`.
@MainActor
@Observable
final class DiskModel {
    private(set) var apps: [AppItem] = []
    private(set) var layout = DiskLayout(count: 0)
    private(set) var selectedIndex: Int?

    /// Angle of the selection wedge in radians. Kept continuous (it may leave 0...2π) so the
    /// wedge always travels the short way round the ring.
    private(set) var wedgeAngle: Double = 0

    /// Disk centre in the overlay's own coordinate space (top-left origin).
    var center: CGPoint = .zero

    /// Fades the whole disk in and out.
    var isVisible = false
    /// Closes the hole down to size and brings the icons in.
    var isExpanded = false

    /// The settings button that shows up once the disk has been held open for a while.
    var showsSettingsButton = false
    var isSettingsButtonHovered = false
    /// Centre of the settings button in the overlay's coordinate space (top-left origin).
    var settingsButtonCenter: CGPoint = .zero
    /// False when the button sits above the disk because there was no room below it.
    var settingsButtonIsBelowDisk = true

    var selectedApp: AppItem? {
        guard let selectedIndex, apps.indices.contains(selectedIndex) else { return nil }
        return apps[selectedIndex]
    }

    /// Loads a fresh set of apps with no animation, ready for the opening transition.
    func load(apps: [AppItem], layout: DiskLayout, selecting index: Int?) {
        self.apps = apps
        self.layout = layout
        selectedIndex = index
        wedgeAngle = layout.restAngle(at: index ?? 0)
    }

    /// Replaces the apps while the disk is open, keeping the same app selected if it survives.
    func update(apps: [AppItem], layout: DiskLayout) {
        let previousID = selectedApp?.id
        let previousIndex = selectedIndex ?? 0
        self.apps = apps
        self.layout = layout
        selectedIndex = nil
        guard !apps.isEmpty else { return }
        let index = apps.firstIndex { $0.id == previousID } ?? min(previousIndex, apps.count - 1)
        select(index)
    }

    func select(_ index: Int) {
        guard apps.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        let target = layout.restAngle(at: index)
        var delta = (target - wedgeAngle).truncatingRemainder(dividingBy: 2 * .pi)
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        wedgeAngle += delta
    }

    func clearSelection() {
        selectedIndex = nil
    }

    func step(by offset: Int) {
        guard !apps.isEmpty else { return }
        let current = selectedIndex ?? 0
        select(((current + offset) % apps.count + apps.count) % apps.count)
    }
}
