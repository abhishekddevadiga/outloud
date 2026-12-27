import Foundation

/// Builds one running text out of a live recogniser's partial results.
/// Some macOS versions forget everything before a pause, so finished parts are kept here.
public struct LiveTranscript {
    private var finished = ""
    private var current = ""
    private var utteranceEnded = false

    public init() {}

    /// - Parameter endsUtterance: the recogniser says the speaker paused.
    public mutating func update(_ partial: String, endsUtterance: Bool) {
        // A result with nothing in it adds nothing and must not wipe what was heard.
        guard !partial.isEmpty else { return }
        // Guesses change a little at a time. One that suddenly halves is a new start.
        let isShort = partial.count * 2 < current.count
        let isDifferent = utteranceEnded && !partial.lowercased().hasPrefix(current.prefix(4).lowercased())
        if isShort || isDifferent { finishPart() }
        current = partial
        utteranceEnded = endsUtterance
    }

    /// Call when the recogniser is restarted.
    public mutating func finishPart() {
        finished = text
        current = ""
        utteranceEnded = false
    }

    public var text: String { finished + Spacing.separator(after: finished.last, before: current) + current }

    /// The end of the text, enough to fill the display. Older words go in big steps, so lines don't keep reflowing.
    public var recent: String {
        let text = text, step = 300, keep = 600
        guard text.count > keep + step else { return text }
        let tail = text.dropFirst((text.count - keep) / step * step)
        guard let space = tail.firstIndex(where: \.isWhitespace) else { return String(tail) } // Chinese, Japanese, …
        return String(tail[tail.index(after: space)...])
    }
}
