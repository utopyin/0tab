import AppKit
import SwiftUI
import os

private let log = Logger(subsystem: "com.utopy.zerotab", category: "switcher")

/// Runs a switching session: from ⌘Tab going down to ⌘ coming back up.
@MainActor
final class SwitcherController {
    var onOpenSettings: (() -> Void)?
    /// While true ⌘Tab is still taken from the system, but the disk stays closed.
    var isSuspended = false

    private let catalog: AppCatalog
    private let preferences: Preferences
    private let model = DiskModel()
    private let panel: DiskPanel
    private var tap: KeyboardTap?

    private var isActive = false
    /// When false the session stays open without ⌘ held. Only used by the demo mode.
    private var requiresCommandHeld = true
    private var sessionID = 0
    private var pollTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []

    /// Disk centre in screen coordinates.
    private var center: CGPoint = .zero
    /// Where the mouse was when the disk opened or a key last moved the selection.
    private var mouseAnchor: CGPoint = .zero
    private var lastMouse: CGPoint = .zero
    /// The mouse only steers the selection once it has moved away from the anchor, so a hand
    /// resting on it cannot undo what the keyboard just did.
    private var mouseEngaged = false
    private var engageDistance: CGFloat = 0

    /// The settings button, in screen coordinates, while it is shown.
    private var settingsButtonFrame: CGRect?
    private var settingsButtonTimer: Timer?

    private static let engageDistanceOnOpen: CGFloat = 3
    /// How long the disk has to stay open before the settings button shows up.
    private static let settingsButtonDelay: TimeInterval = 3
    /// Gap between the ring and the settings button.
    private static let settingsButtonGap: CGFloat = 16
    private static let engageDistanceAfterKey: CGFloat = 12

    init(catalog: AppCatalog, preferences: Preferences) {
        self.catalog = catalog
        self.preferences = preferences
        panel = DiskPanel(model: model)
        panel.onClick = { [weak self] point, count in self?.handleClick(at: point, clickCount: count) }
        panel.onSecondaryClick = { [weak self] in self?.cancel() }

        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            workspaceObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refreshApps() }
                })
        }
    }

    /// Starts intercepting ⌘Tab. Returns `false` until Accessibility access is granted.
    func startListening() -> Bool {
        if tap == nil {
            tap = KeyboardTap { [weak self] command in self?.handle(command) }
        }
        return tap?.start() ?? false
    }

    // MARK: - Commands

    private func handle(_ command: SwitcherCommand) {
        log.debug("command \(String(describing: command), privacy: .public) active=\(self.isActive)")
        switch command {
        case .begin(let reverse):
            if isActive {
                step(by: reverse ? -1 : 1)
            } else if isSuspended {
                tap?.endSession()
            } else {
                begin(reverse: reverse)
            }
        case .next:
            step(by: 1)
        case .previous:
            step(by: -1)
        case .confirm:
            confirm()
        case .cancel:
            cancel()
        case .openSettings:
            openSettings()
        case .quitSelected:
            guard isActive else { return }
            model.selectedApp?.app.terminate()
        case .hideSelected:
            guard isActive else { return }
            model.selectedApp?.app.hide()
        }
    }

    /// A key press moves the selection and takes it away from the mouse until the mouse
    /// makes a deliberate move again.
    private func step(by offset: Int) {
        guard isActive else { return }
        model.animateSelection { $0.step(by: offset) }
        mouseAnchor = NSEvent.mouseLocation
        mouseEngaged = false
        engageDistance = Self.engageDistanceAfterKey
    }

    private func currentApps() -> [AppItem] {
        #if DEBUG
        if let demoApps { return demoApps }
        #endif
        return catalog.snapshot(ignoring: preferences.ignoredBundleIDs)
    }

    // MARK: - Session

    private func begin(reverse: Bool) {
        let apps = currentApps()
        guard !apps.isEmpty else {
            tap?.endSession()
            return
        }

        var mouse = NSEvent.mouseLocation
        #if DEBUG
        if let demoAnchor { mouse = demoAnchor }
        #endif
        guard
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main ?? NSScreen.screens.first
        else {
            tap?.endSession()
            return
        }

        let margin: CGFloat = 14
        let layout = DiskLayout(count: apps.count)

        // The disk opens around the cursor, nudged inwards only when it would leave the screen.
        let reach = layout.outerRadius + margin
        let bounds = screen.frame.insetBy(dx: reach, dy: reach)
        center = CGPoint(
            x: min(max(mouse.x, bounds.minX), max(bounds.minX, bounds.maxX)),
            y: min(max(mouse.y, bounds.minY), max(bounds.minY, bounds.maxY))
        )

        // The disk opens on the current app, the first in the list. If the opening ⌘Tab counts
        // as a step it moves on from there, like the system switcher: forwards to the app used
        // just before, or backwards with ⇧. When the app in front is not on the disk at all,
        // the first app already is the one used just before.
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let initial: Int
        if !preferences.opensOnPreviousApp {
            initial = 0
        } else if reverse {
            initial = apps.count - 1
        } else if apps[0].id == frontmost {
            initial = min(1, apps.count - 1)
        } else {
            initial = 0
        }

        isActive = true
        sessionID += 1
        mouseAnchor = mouse
        lastMouse = mouse
        mouseEngaged = false
        engageDistance = Self.engageDistanceOnOpen

        // With animations off the disk is put on screen already complete.
        let animated = preferences.animatesOpenAndClose
        withoutAnimation {
            model.load(apps: apps, layout: layout, selecting: initial)
            model.center = CGPoint(x: center.x - screen.frame.minX, y: screen.frame.maxY - center.y)
            model.isVisible = !animated
            model.isExpanded = !animated
        }

        panel.setFrame(screen.frame, display: false)
        panel.orderFrontRegardless()
        startPolling()
        scheduleSettingsButton(on: screen)
        guard animated else { return }

        // One run loop turn later, so the collapsed state is on screen to animate from.
        let session = sessionID
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isActive, self.sessionID == session else { return }
                withAnimation(.easeOut(duration: 0.06)) { self.model.isVisible = true }
                withAnimation(.spring(duration: 0.18, bounce: 0.2)) { self.model.isExpanded = true }
            }
        }
    }

    private func confirm() {
        guard isActive else { return }
        let target = model.selectedApp
        end()
        guard let target else { return }
        log.debug("activate \(target.name, privacy: .public)")
        #if DEBUG
        if ProcessInfo.processInfo.environment["ZEROTAB_DRY_RUN"] != nil { return }
        #endif
        AppActivator.activate(target.app)
    }

    private func cancel() {
        guard isActive else { return }
        end()
    }

    private func openSettings() {
        if isActive { end() }
        onOpenSettings?()
    }

    private func end() {
        isActive = false
        tap?.endSession()
        pollTimer?.invalidate()
        pollTimer = nil
        settingsButtonTimer?.invalidate()
        settingsButtonTimer = nil
        settingsButtonFrame = nil
        withoutAnimation { model.isSettingsButtonHovered = false }
        withAnimation(.easeOut(duration: 0.11)) { model.showsSettingsButton = false }

        guard preferences.animatesOpenAndClose else {
            panel.orderOut(nil)
            withoutAnimation {
                model.isVisible = false
                model.isExpanded = false
            }
            return
        }

        withAnimation(.easeOut(duration: 0.11)) { model.isVisible = false }

        let session = sessionID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isActive, self.sessionID == session else { return }
                self.panel.orderOut(nil)
                self.model.isExpanded = false
            }
        }
    }

    // MARK: - Settings button

    /// Shows the settings button once the disk has been held open for a while: someone
    /// lingering on the disk is a good moment to learn the settings exist.
    private func scheduleSettingsButton(on screen: NSScreen) {
        settingsButtonTimer?.invalidate()
        settingsButtonFrame = nil
        withoutAnimation {
            model.showsSettingsButton = false
            model.isSettingsButtonHovered = false
        }

        // Under the disk, or above it when there is no room left on screen below.
        let size = SettingsButton.size
        let distance = model.layout.outerRadius + Self.settingsButtonGap + size.height / 2
        let margin: CGFloat = 8
        let below = center.y - distance
        let isBelow = below - size.height / 2 >= screen.visibleFrame.minY + margin
        let y = isBelow ? below : center.y + distance
        let frame = CGRect(
            x: center.x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)

        let overlayCenter = CGPoint(x: frame.midX - screen.frame.minX, y: screen.frame.maxY - frame.midY)

        let session = sessionID
        let timer = Timer(timeInterval: Self.settingsButtonDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive, self.sessionID == session else { return }
                self.settingsButtonFrame = frame
                self.withoutAnimation {
                    self.model.settingsButtonCenter = overlayCenter
                    self.model.settingsButtonIsBelowDisk = isBelow
                    self.model.isSettingsButtonHovered = frame.contains(NSEvent.mouseLocation)
                }
                withAnimation(.spring(duration: 0.3, bounce: 0.2)) { self.model.showsSettingsButton = true }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settingsButtonTimer = timer
    }

    private func isOnSettingsButton(_ point: CGPoint) -> Bool {
        settingsButtonFrame?.contains(point) ?? false
    }

    private func withoutAnimation(_ changes: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, changes)
    }

    // MARK: - Mouse

    private func startPolling() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func poll() {
        guard isActive else { return }
        #if DEBUG
        if demoAnchor != nil { return }
        #endif

        let mouse = NSEvent.mouseLocation
        let onSettingsButton = isOnSettingsButton(mouse)
        if model.isSettingsButtonHovered != onSettingsButton {
            model.isSettingsButtonHovered = onSettingsButton
        }
        if !mouseEngaged, hypot(mouse.x - mouseAnchor.x, mouse.y - mouseAnchor.y) > engageDistance {
            mouseEngaged = true
        }
        // Pointing at the settings button leaves the selection where it was.
        if mouseEngaged, mouse != lastMouse, !onSettingsButton {
            selectNearest(to: mouse)
        }
        lastMouse = mouse

        // Safety net for a ⌘ release the tap never saw (secure input, a disabled tap).
        if requiresCommandHeld, !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) {
            log.debug("poll saw ⌘ released")
            confirm()
        }
    }

    /// Selects whichever app is closest to the point, wherever on screen it is. The empty
    /// middle of the disk is the exception: the mouse does nothing in there.
    private func selectNearest(to point: CGPoint) {
        let offset = CGVector(dx: point.x - center.x, dy: point.y - center.y)
        guard hypot(offset.dx, offset.dy) > model.layout.innerRadius else { return }
        guard let index = model.layout.nearestIndex(toScreenOffset: offset) else { return }
        model.animateSelection { $0.select(index) }
    }

    private func handleClick(at point: CGPoint, clickCount: Int) {
        guard isActive else { return }
        if isOnSettingsButton(point) {
            openSettings()
            return
        }
        let distance = hypot(point.x - center.x, point.y - center.y)

        // The empty middle is reserved: a double click there opens the settings.
        if distance <= model.layout.innerRadius {
            if clickCount >= 2 { openSettings() }
            return
        }

        selectNearest(to: point)
        confirm()
    }

    // MARK: - Live updates

    /// Apps launched or quit while the disk is open show up or disappear straight away.
    private func refreshApps() {
        guard isActive else { return }
        let apps = currentApps()
        guard !apps.isEmpty else {
            cancel()
            return
        }
        let layout = DiskLayout(count: apps.count)
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) {
            model.update(apps: apps, layout: layout)
        }
    }

    // MARK: - Demo

    #if DEBUG
    private var demoApps: [AppItem]?
    private var demoAnchor: CGPoint?
    private var demoBackdrop: NSWindow?

    struct DemoOptions {
        /// Fill the disk with this many apps, padding the running ones from /Applications.
        var appCount: Int?
        /// Show exactly these app bundles, in this order.
        var appPaths: [String]?
        /// Act like this many presses of Tab once the disk is open.
        var steps: Int?
        /// Put this image behind the disk, in the middle of the main screen.
        var backdropPath: String?
    }

    /// Opens the disk without the keyboard, for working on its looks and behaviour:
    /// `0tab -demo [-demoApps <count>] [-demoIcons <a.app:b.app>] [-demoStep <count>]
    /// [-demoBackdrop <image>]`.
    func runDemo(_ options: DemoOptions) {
        requiresCommandHeld = false

        if let paths = options.appPaths {
            demoApps = paths.enumerated().map { offset, path in
                AppItem(
                    app: .current,
                    name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""),
                    icon: NSWorkspace.shared.icon(forFile: path),
                    id: pid_t(-1 - offset))
            }
        } else if let appCount = options.appCount {
            var apps = catalog.snapshot(ignoring: preferences.ignoredBundleIDs)
            let installed = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []
            for (offset, file) in installed.filter({ $0.hasSuffix(".app") }).sorted().enumerated()
            where apps.count < appCount {
                apps.append(
                    AppItem(
                        app: .current,
                        name: String(file.dropLast(4)),
                        icon: NSWorkspace.shared.icon(forFile: "/Applications/" + file),
                        id: pid_t(-1 - offset)))
            }
            demoApps = Array(apps.prefix(appCount))
        }

        let top = NSScreen.screens.first?.frame.maxY ?? 0
        if let path = options.backdropPath, let screen = NSScreen.screens.first,
            let image = NSImage(contentsOfFile: path)
        {
            // As wide as a small display, with the image's own proportions.
            let width: CGFloat = 1280
            let size = CGSize(width: width, height: (width * image.size.height / image.size.width).rounded())
            let frame = CGRect(
                x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                width: size.width, height: size.height)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: panel.level.rawValue - 1)
            let view = NSView(frame: CGRect(origin: .zero, size: size))
            view.wantsLayer = true
            view.layer?.contents = image
            view.layer?.contentsGravity = .resizeAspectFill
            view.layer?.masksToBounds = true
            window.contentView = view
            window.orderFrontRegardless()
            demoBackdrop = window
            demoAnchor = CGPoint(x: frame.midX, y: frame.midY)
            // Backdrop rectangle in global top-left coordinates, for screen captures.
            print("demo backdrop \(Int(frame.minX)) \(Int(top - frame.maxY)) \(Int(size.width)) \(Int(size.height))")
        }

        begin(reverse: false)
        // Disk centre in global top-left coordinates, for scripts that drive the mouse.
        print("demo center \(Int(center.x)) \(Int(top - center.y)) inner \(Int(model.layout.innerRadius))")
        fflush(stdout)
        if let steps = options.steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                MainActor.assumeIsolated { self?.step(by: steps) }
            }
        }
    }
    #endif
}

extension DiskModel {
    /// Moves the selection with the wedge's spring.
    fileprivate func animateSelection(_ change: (DiskModel) -> Void) {
        withAnimation(.spring(duration: 0.22, bounce: 0.22)) { change(self) }
    }
}
