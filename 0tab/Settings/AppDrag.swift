import AppKit
import SwiftUI

/// Apps are dragged between the live disk and the ignored list under a private pasteboard
/// type, so no other app accepts the drop.
extension NSPasteboard.PasteboardType {
    static let zeroTabApp = NSPasteboard.PasteboardType("com.utopy.zerotab.app")
}

/// The drag in progress, if any. Drags never leave the app, so the drop side reads the app
/// from here instead of decoding the pasteboard.
@MainActor
@Observable
final class AppDragState {
    enum Origin {
        /// Dragged off the live disk, to be ignored.
        case disk
        /// Dragged out of the ignored list, to be shown again.
        case ignoredList
    }

    static let shared = AppDragState()

    private(set) var origin: Origin?
    private(set) var bundleID: String?

    func begin(_ origin: Origin, bundleID: String) {
        self.origin = origin
        self.bundleID = bundleID
    }

    /// Ends the drag and gives the window it started in its focus back.
    func end(in window: NSWindow?) {
        origin = nil
        bundleID = nil
        if let window, window.isVisible { window.makeKey() }
    }
}

@MainActor
private func beginAppDrag(
    from view: NSView, event: NSEvent, bundleID: String, icon: NSImage, size: CGFloat,
    source: NSDraggingSource
) -> NSDraggingSession {
    let item = NSPasteboardItem()
    item.setData(Data(bundleID.utf8), forType: .zeroTabApp)
    let dragItem = NSDraggingItem(pasteboardWriter: item)
    let point = view.convert(event.locationInWindow, from: nil)
    dragItem.setDraggingFrame(
        NSRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size),
        contents: rasterized(icon, size: size, scale: view.window?.backingScaleFactor ?? 2))
    return view.beginDraggingSession(with: [dragItem], event: event, source: source)
}

/// App icons come as small images that only look sharp when drawn through AppKit, which picks
/// a larger representation. A drag image is used as is, so draw the icon at the exact size
/// and screen resolution it will be shown at.
@MainActor
private func rasterized(_ icon: NSImage, size: CGFloat, scale: CGFloat) -> NSImage {
    let pixels = Int((size * scale).rounded())
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
    else { return icon }

    // The point size has to be set before the context is made, which reads it for its scale.
    bitmap.size = NSSize(width: size, height: size)
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return icon }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    icon.draw(in: NSRect(origin: .zero, size: bitmap.size), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: bitmap.size)
    image.addRepresentation(bitmap)
    return image
}

// MARK: - Live disk

/// Sits over the live disk: moves the selection with the pointer and drags the selected app.
struct DiskInteraction: NSViewRepresentable {
    let preview: LivePreview

    func makeNSView(context: Context) -> DiskInteractionView {
        let view = DiskInteractionView()
        view.preview = preview
        return view
    }

    func updateNSView(_ view: DiskInteractionView, context: Context) {
        view.preview = preview
    }
}

final class DiskInteractionView: NSView, NSDraggingSource {
    var preview: LivePreview?
    private var mouseDownPoint: NSPoint?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A drag here moves an app, never the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) { preview?.endHover() }

    override func mouseDown(with event: NSEvent) {
        hover(event)
        // Only a press on the selected app's icon starts a drag, not one anywhere in its slice.
        let point = convert(event.locationInWindow, from: nil)
        guard let preview, let selected = preview.model.selectedIndex,
            preview.model.layout.selectedIconContains(screenOffset: offset(of: point), selected: selected)
        else {
            mouseDownPoint = nil
            return
        }
        mouseDownPoint = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        mouseDownPoint = nil

        guard let preview, let app = preview.selectedApp, let bundleID = app.app.bundleIdentifier else { return }
        AppDragState.shared.begin(.disk, bundleID: bundleID)
        _ = beginAppDrag(
            from: self, event: event, bundleID: bundleID, icon: app.icon, size: preview.model.layout.iconSize,
            source: self)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .withinApplication ? [.copy, .move, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        AppDragState.shared.end(in: window)
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(point) {
            preview?.hover(at: offset(of: point))
        } else {
            preview?.endHover()
        }
    }

    private func hover(_ event: NSEvent) {
        preview?.hover(at: offset(of: convert(event.locationInWindow, from: nil)))
    }

    private func offset(of point: NSPoint) -> CGVector {
        CGVector(dx: point.x - bounds.midX, dy: point.y - bounds.midY)
    }
}

// MARK: - Ignored list

/// Makes an ignored app draggable. Dropped anywhere but back on the list, it is shown again.
struct IgnoredAppDragSource: NSViewRepresentable {
    let bundleID: String
    let icon: NSImage
    let onRemove: () -> Void

    func makeNSView(context: Context) -> IgnoredAppDragView {
        let view = IgnoredAppDragView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: IgnoredAppDragView, context: Context) {
        view.bundleID = bundleID
        view.icon = icon
        view.onRemove = onRemove
    }
}

final class IgnoredAppDragView: NSView, NSDraggingSource {
    var bundleID = ""
    var icon = NSImage()
    var onRemove: (() -> Void)?
    private var mouseDownPoint: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A drag here moves an app, never the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 3 else { return }
        mouseDownPoint = nil

        AppDragState.shared.begin(.ignoredList, bundleID: bundleID)
        let session = beginAppDrag(from: self, event: event, bundleID: bundleID, icon: icon, size: 40, source: self)
        // A removed app should vanish where it was dropped, not fly back into the list.
        session.animatesToStartingPositionsOnCancelOrFail = false
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .withinApplication ? [.copy, .move, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        AppDragState.shared.end(in: window)
        // Only the list accepts the drop, so no operation means it landed somewhere else.
        guard operation.isEmpty else { return }
        onRemove?()
    }
}

// MARK: - Drop target

/// Receives apps dragged onto the ignored list.
///
/// It only takes part in hit testing while one of our drags is in flight, so the rows
/// underneath keep their clicks and drags the rest of the time.
struct AppDropTarget: NSViewRepresentable {
    let onTargetChange: (Bool) -> Void
    let onDrop: () -> Bool

    func makeNSView(context: Context) -> AppDropTargetView {
        let view = AppDropTargetView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: AppDropTargetView, context: Context) {
        view.onTargetChange = onTargetChange
        view.onDrop = onDrop
    }
}

final class AppDropTargetView: NSView {
    var onTargetChange: ((Bool) -> Void)?
    var onDrop: (() -> Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.zeroTabApp])
    }

    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        AppDragState.shared.origin != nil && frame.contains(point) ? self : nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onTargetChange?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onTargetChange?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onTargetChange?(false)
        return onDrop?() ?? false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onTargetChange?(false)
    }
}
