import AppKit
import SwiftUI

/// The borderless, transparent window the disk lives in.
///
/// It covers the whole screen so a click anywhere reaches it, floats above everything
/// including full-screen apps, and never takes focus away from the app in front.
final class DiskPanel: NSPanel {
    /// Left click, as a point in screen coordinates plus the click count.
    var onClick: ((NSPoint, Int) -> Void)?
    var onSecondaryClick: (() -> Void)?

    init(model: DiskModel) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none

        let hosting = NSHostingView(rootView: DiskOverlay(model: model))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]

        let container = ClickView()
        container.onClick = { [weak self] point, count in self?.onClick?(point, count) }
        container.onSecondaryClick = { [weak self] in self?.onSecondaryClick?() }
        hosting.frame = container.bounds
        container.addSubview(hosting)
        contentView = container
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes every mouse event for itself so the SwiftUI content underneath stays display-only.
private final class ClickView: NSView {
    var onClick: ((NSPoint, Int) -> Void)?
    var onSecondaryClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        onClick?(window.convertPoint(toScreen: event.locationInWindow), event.clickCount)
    }

    override func rightMouseDown(with event: NSEvent) {
        onSecondaryClick?()
    }
}
