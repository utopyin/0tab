import AppKit
import SwiftUI

/// The disk shown in the settings window: the apps ⌘Tab would show right now, kept up to date
/// as apps launch, quit or get ignored. The selection follows the mouse, as on the real disk.
@MainActor
final class LivePreview {
    let model = DiskModel()
    private let catalog: AppCatalog
    private let preferences: Preferences
    private var observers: [NSObjectProtocol] = []
    private var isHovering = false

    init(catalog: AppCatalog, preferences: Preferences) {
        self.catalog = catalog
        self.preferences = preferences

        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                })
        }
    }

    var selectedApp: AppItem? { model.selectedApp }

    /// Loads the current apps, playing the opening animation if it is turned on.
    func start() {
        let apps = currentApps()
        let animated = preferences.animatesOpenAndClose
        isHovering = false
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            model.load(apps: apps, layout: DiskLayout(count: apps.count), selecting: nil)
            model.isVisible = !animated
            model.isExpanded = !animated
        }
        guard animated else { return }
        DispatchQueue.main.async { [model] in
            withAnimation(.easeOut(duration: 0.06)) { model.isVisible = true }
            withAnimation(.spring(duration: 0.18, bounce: 0.2)) { model.isExpanded = true }
        }
    }

    func refresh() {
        let apps = currentApps()
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) {
            model.update(apps: apps, layout: DiskLayout(count: apps.count))
            if !isHovering { model.clearSelection() }
        }
    }

    /// The pointer moved over the preview. The offset is from the disk centre, y up.
    func hover(at offset: CGVector) {
        isHovering = true
        guard hypot(offset.dx, offset.dy) > model.layout.innerRadius else { return }
        guard let index = model.layout.nearestIndex(toScreenOffset: offset) else { return }
        withAnimation(.spring(duration: 0.22, bounce: 0.22)) { model.select(index) }
    }

    func endHover() {
        isHovering = false
        withAnimation(.easeOut(duration: 0.15)) { model.clearSelection() }
    }

    private func currentApps() -> [AppItem] {
        catalog.snapshot(ignoring: preferences.ignoredBundleIDs)
    }
}
