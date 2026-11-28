import AppKit
import ApplicationServices
import SwiftUI

/// Asks for Accessibility access, which macOS requires before an app may intercept keys.
@MainActor
final class PermissionWindowController {
    private var window: NSWindow?
    private var timer: Timer?

    /// Shows the prompt and calls `onGranted` once access has been given.
    func show(
        isTrusted: @escaping @MainActor () -> Bool = { AXIsProcessTrusted() },
        onGranted: @escaping @MainActor () -> Void
    ) {
        let hosting = NSHostingController(rootView: PermissionView(openSettings: Self.openAccessibilitySettings))
        let window = NSWindow(contentViewController: hosting)
        window.title = "0tab"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)

        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, isTrusted() else { return }
                self.timer?.invalidate()
                self.timer = nil
                self.window?.close()
                self.window = nil
                onGranted()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func openAccessibilitySettings() {
        // Registers the app in the Accessibility list, so the user only has to flip a switch.
        let prompt = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct PermissionView: View {
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)

            Text("Allow 0tab to replace ⌘Tab")
                .font(.title2.weight(.semibold))

            Text(
                "0tab has to see ⌘Tab before macOS does, and that needs Accessibility access. Turn on 0tab in System Settings and the disk starts working right away."
            )
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Button("Open Accessibility Settings", action: openSettings)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)

            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Waiting for access…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(28)
        .frame(width: 380)
    }
}
