import AppKit
import SwiftUI

/// A panel with no title bar that goes away as soon as it is left: a click outside, a switch
/// to another app or Space, esc or ⌘W.
///
/// It takes keyboard focus without making 0tab the active app, the way Spotlight does. That
/// avoids depending on macOS agreeing to activate a background app, which it may refuse, and
/// a window that never became key could never be left, leaving the disk blocked.
@MainActor
final class SettingsWindowController {
    var onVisibilityChange: ((Bool) -> Void)?

    private let preferences: Preferences
    private let preview: LivePreview
    private var window: SettingsWindow?
    private var observers: [NSObjectProtocol] = []
    private var isVisible = false
    /// The app that was in front before the settings opened, to hand focus back to.
    private var previousApp: NSRunningApplication?
    /// A sheet takes focus from the window without the user leaving it.
    private var isPresentingSheet = false

    init(preferences: Preferences, preview: LivePreview) {
        self.preferences = preferences
        self.preview = preview
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window

        if !isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
            place(window)
            preview.start()
            isVisible = true
            onVisibilityChange?(true)
        }

        // 0tab stays inactive, so ordering front alone would leave the panel behind the
        // active app's windows.
        window.orderFrontRegardless()
        window.makeKey()
    }

    func dismiss() {
        guard isVisible, let window else { return }
        isVisible = false
        window.orderOut(nil)
        preview.endHover()
        onVisibilityChange?(false)

        // The panel never activates 0tab, but the file dialog does. Hand focus back if so.
        if NSApp.isActive, let previousApp, !previousApp.isTerminated {
            previousApp.activate()
        }
        previousApp = nil
    }

    /// Ignores apps picked from a file dialog, shown as a sheet so the window stays open.
    func chooseApplications() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose apps to ignore"
        panel.prompt = "Ignore"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        isPresentingSheet = true
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPresentingSheet = false
                if response == .OK {
                    for url in panel.urls {
                        if let bundleID = Bundle(url: url)?.bundleIdentifier {
                            self.preferences.ignore(bundleID)
                        }
                    }
                }
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// Quits, after asking unless the user chose not to be asked. The question is a sheet so
    /// it shows on the panel even though 0tab is not the active app.
    func quit() {
        guard preferences.confirmsQuit, let window else { return NSApp.terminate(nil) }

        let alert = NSAlert()
        alert.messageText = "Quit 0tab?"
        alert.informativeText = "⌘Tab will go back to the system switcher until you open 0tab again."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"

        isPresentingSheet = true
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPresentingSheet = false
                guard response == .alertFirstButtonReturn else {
                    window.makeKeyAndOrderFront(nil)
                    return
                }
                if alert.suppressionButton?.state == .on { self.preferences.confirmsQuit = false }
                NSApp.terminate(nil)
            }
        }
    }

    private func makeWindow() -> SettingsWindow {
        let view = SettingsView(
            preferences: preferences, preview: preview,
            chooseApplications: { [weak self] in self?.chooseApplications() },
            quit: { [weak self] in self?.quit() })
        let size = NSSize(width: SettingsView.previewSize + SettingsView.paneWidth, height: SettingsView.previewSize)

        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isReleasedWhenClosed = false
        // Above the active app's windows, which a panel of an inactive app is not by default.
        window.level = .floating
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.onDismiss = { [weak self] in self?.dismiss() }

        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(size)

        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    // Starting a drag takes focus from the panel too, without the user leaving.
                    guard let self, !self.isPresentingSheet, AppDragState.shared.origin == nil else { return }
                    self.dismiss()
                }
            })
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            })
        return window
    }

    /// Puts the live disk where the cursor is, so opening the settings from the disk leaves
    /// it in place, and keeps the window on screen.
    private func place(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        guard
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main
        else { return }

        let size = window.frame.size
        let half = SettingsView.previewSize / 2
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: min(max(mouse.x - half, visible.minX), visible.maxX - size.width),
            y: min(max(mouse.y - (size.height - half), visible.minY), visible.maxY - size.height)
        )
        window.setFrameOrigin(origin)
    }
}

final class SettingsWindow: NSPanel {
    var onDismiss: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onDismiss?()
    }

    override func performClose(_ sender: Any?) {
        onDismiss?()
    }
}
