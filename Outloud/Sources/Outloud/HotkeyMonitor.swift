import AppKit
import OutloudCore

/// Watches the fn key everywhere with a CGEvent tap (needs only the Accessibility permission).
/// The tap runs on its own thread, so a busy UI can never delay the user's typing.
final class HotkeyMonitor {
    /// Marks the ⌘V and ⌘C that Outloud itself sends, so they don't count as "another key".
    static let syntheticEventTag: Int64 = 0x4F55544C

    /// Called on the main thread.
    private let onAction: @MainActor (HoldToTalk.Action) -> Void
    private var tap: CFMachPort?
    private var state = HoldToTalk() // touched only on the tap thread

    init(onAction: @escaping @MainActor (HoldToTalk.Action) -> Void) { self.onAction = onAction }

    /// Returns false if macOS refuses, which means Accessibility isn't granted. Safe to call again.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                let isOurs = Unmanaged<HotkeyMonitor>.fromOpaque(context!).takeUnretainedValue().handle(type, event)
                return isOurs ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        tap = port
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun() // returns once the port is invalidated
        }
        thread.name = "Outloud hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        guard let port = tap else { return }
        tap = nil
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
    }

    /// Returns true to keep the event from reaching other apps.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let input: HoldToTalk.Event
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        switch type {
        case .flagsChanged:
            if !event.flags.contains(.maskSecondaryFn) {
                input = .fnUp
            } else if key == 63 { // the fn/🌐 key itself; arrow and F-keys also set the fn flag
                // Shift may already be down when fn goes down.
                if event.flags.contains(.maskShift) { send(.fnDown) }
                input = event.flags.contains(.maskShift) ? .shift : .fnDown
            } else if event.flags.contains(.maskShift) {
                input = .shift
            } else {
                return false
            }
        case .keyDown:
            guard event.getIntegerValueField(.eventSourceUserData) != Self.syntheticEventTag else { return false }
            input = key == 53 ? .escape : .otherKey
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // The release may have been missed, so end any recording. Re-enable only while still
            // trusted: fighting a revoked permission can lock up the keyboard.
            if AXIsProcessTrusted(), let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            input = .interrupted
        default:
            return false
        }
        let didSomething = send(input)
        // An Esc that cancels a recording shouldn't also close the user's dialog.
        return didSomething && input == .escape
    }

    @discardableResult
    private func send(_ input: HoldToTalk.Event) -> Bool {
        guard let action = state.handle(input, at: ProcessInfo.processInfo.systemUptime) else { return false }
        let onAction = onAction
        DispatchQueue.main.async { MainActor.assumeIsolated { onAction(action) } }
        return true
    }
}
