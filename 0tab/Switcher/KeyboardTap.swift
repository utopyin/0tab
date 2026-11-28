import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os

/// What the keyboard asks the switcher to do. Always delivered on the main actor, in order.
enum SwitcherCommand: Sendable {
    case begin(reverse: Bool)
    case next
    case previous
    case confirm
    case cancel
    case openSettings
    case quitSelected
    case hideSelected
}

/// A session-level event tap that takes ⌘Tab away from the system switcher.
///
/// The tap sits ahead of the Dock's own hot key handling, so swallowing the Tab key-down is
/// enough to keep the native switcher from ever seeing it. While a session is running every
/// key press is swallowed and translated into a `SwitcherCommand`; outside a session every
/// event passes through untouched.
///
/// Callbacks run on a dedicated thread so a busy main thread can never delay system-wide
/// key delivery. The only state shared with the main thread sits behind `state`.
final class KeyboardTap: @unchecked Sendable {
    private struct State {
        var sessionActive = false
        /// Keys whose key-down we swallowed, so the matching key-up is swallowed too.
        var swallowedKeys: Set<Int64> = []
    }

    private enum Decision {
        case pass
        case swallow(SwitcherCommand?)
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let handler: @MainActor @Sendable (SwitcherCommand) -> Void
    private var port: CFMachPort?

    init(handler: @escaping @MainActor @Sendable (SwitcherCommand) -> Void) {
        self.handler = handler
    }

    /// Installs the tap. Returns `false` when the system refuses, which means Accessibility
    /// access has not been granted yet.
    @MainActor
    func start() -> Bool {
        if port != nil { return true }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: keyboardTapCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
        else { return false }

        self.port = port

        let thread = Thread { [self] in
            guard let port = self.port else { return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "0tab.keyboard-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    /// Called when the main thread ends a session on its own (a click, a missed key-up).
    func endSession() {
        state.withLock { $0.sessionActive = false }
    }

    // MARK: - Tap thread

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passthrough = Unmanaged.passUnretained(event)

        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return passthrough

        case .flagsChanged:
            // Modifier changes are never swallowed, the rest of the system needs them.
            if !event.flags.contains(.maskCommand) {
                let ended = state.withLock { state -> Bool in
                    defer { state.sessionActive = false }
                    return state.sessionActive
                }
                if ended { send(.confirm) }
            }
            return passthrough

        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            // A held key repeats, and repeats do nothing: one press is one step.
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let decision = state.withLock { state -> Decision in
                if state.sessionActive {
                    state.swallowedKeys.insert(key)
                    if isRepeat { return .swallow(nil) }
                    let command = Self.sessionCommand(key: key, flags: flags)
                    if let command, Self.endsSession(command) { state.sessionActive = false }
                    return .swallow(command)
                }
                if Self.isSwitcherShortcut(key: key, flags: flags) {
                    state.swallowedKeys.insert(key)
                    // Still swallowed, so a held Tab can never reach the system switcher.
                    if isRepeat { return .swallow(nil) }
                    state.sessionActive = true
                    return .swallow(.begin(reverse: flags.contains(.maskShift)))
                }
                return .pass
            }
            switch decision {
            case .pass:
                return passthrough
            case .swallow(let command):
                if let command { send(command) }
                return nil
            }

        case .keyUp:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let swallowed = state.withLock { $0.swallowedKeys.remove(key) != nil }
            return swallowed ? nil : passthrough

        default:
            return passthrough
        }
    }

    private func send(_ command: SwitcherCommand) {
        DispatchQueue.main.async { [handler] in
            MainActor.assumeIsolated { handler(command) }
        }
    }

    /// ⌘Tab and ⌘⇧Tab. Combinations that add ⌃ or ⌥ are left to whoever else wants them.
    private static func isSwitcherShortcut(key: Int64, flags: CGEventFlags) -> Bool {
        key == Int64(kVK_Tab)
            && flags.contains(.maskCommand)
            && !flags.contains(.maskControl)
            && !flags.contains(.maskAlternate)
    }

    private static func sessionCommand(key: Int64, flags: CGEventFlags) -> SwitcherCommand? {
        switch Int(key) {
        case kVK_Tab:
            flags.contains(.maskShift) ? .previous : .next
        case kVK_ANSI_Grave, kVK_LeftArrow, kVK_UpArrow:
            .previous
        case kVK_RightArrow, kVK_DownArrow:
            .next
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            .confirm
        case kVK_Escape, kVK_ANSI_Period:
            .cancel
        case kVK_ANSI_Comma:
            .openSettings
        case kVK_ANSI_Q:
            .quitSelected
        case kVK_ANSI_H:
            .hideSelected
        default:
            nil
        }
    }

    private static func endsSession(_ command: SwitcherCommand) -> Bool {
        switch command {
        case .confirm, .cancel, .openSettings: true
        default: false
        }
    }
}

private let keyboardTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<KeyboardTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handle(type: type, event: event)
}
