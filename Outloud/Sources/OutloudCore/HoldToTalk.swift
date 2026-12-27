import Foundation

/// Turns key events into recording commands.
/// Hold fn: talk until released. Double-tap fn: hands-free until fn is pressed again.
/// Shift while holding fn: the speech is a command for the selected text.
public struct HoldToTalk {
    public enum Event { case fnDown, fnUp, shift, escape, otherKey, interrupted }
    public enum Action: Equatable, Sendable { case start, handsFree, edit, stop(edit: Bool), cancel }

    /// Shorter presses are taps, not dictation.
    static let minimumHold: TimeInterval = 0.25
    /// Longest pause between the two taps of a double-tap.
    static let doubleTapGap: TimeInterval = 0.4

    /// A forgotten hands-free recording ends by itself after this long.
    public static let handsFreeLimit: TimeInterval = 600

    private enum Phase { case idle, holding(since: TimeInterval, isSecondTap: Bool), handsFree(since: TimeInterval) }
    private var phase = Phase.idle
    private var lastTap: TimeInterval?
    private var isEdit = false

    public init() {}

    public mutating func handle(_ event: Event, at time: TimeInterval) -> Action? {
        // The recording has already been stopped, so this press starts afresh.
        if case .handsFree(let since) = phase, time - since >= Self.handsFreeLimit { phase = .idle }

        switch (event, phase) {
        case (.fnDown, .idle):
            let isSecondTap = lastTap.map { time - $0 < Self.doubleTapGap } ?? false
            lastTap = nil
            isEdit = false
            phase = .holding(since: time, isSecondTap: isSecondTap)
            return .start

        case (.fnUp, .holding(let since, let isSecondTap)) where time - since < Self.minimumHold:
            if isSecondTap {
                phase = .handsFree(since: time)
                return .handsFree
            }
            lastTap = time
            return end(.cancel)

        case (.fnUp, .holding), (.interrupted, .holding), (.interrupted, .handsFree), (.fnDown, .handsFree):
            return end(.stop(edit: isEdit))

        case (.shift, .holding):
            guard !isEdit else { return nil }
            isEdit = true
            return .edit

        // fn+F5, fn+arrow, fn+Delete: the user wants a shortcut, not dictation.
        // Hands-free, other keys are just typing.
        case (.otherKey, .holding), (.escape, .holding), (.escape, .handsFree):
            return end(.cancel)

        default:
            return nil
        }
    }

    private mutating func end(_ action: Action) -> Action {
        phase = .idle
        return action
    }
}
