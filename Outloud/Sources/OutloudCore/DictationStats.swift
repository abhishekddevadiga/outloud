import Foundation

public struct DictationStats: Equatable, Sendable {
    public private(set) var dictations = 0
    /// Words spoken.
    public private(set) var words = 0
    /// From letting go of the key to having the text. nil if nothing was timed.
    public private(set) var averageWait: Double?
    public private(set) var longestWait: Double?
    public private(set) var averageSpeech: Double?
    public private(set) var averageCleanup: Double?
    public private(set) var cleanupFailures = 0
    /// An estimate: typing at 40 words a minute against speaking at 150 plus the waits.
    public private(set) var secondsSaved = 0.0

    public init(_ entries: some Sequence<HistoryEntry>) {
        var speech: [Double] = [], cleanup: [Double] = [], waits: [Double] = []
        for entry in entries {
            dictations += 1
            words += entry.raw.split(whereSeparator: \.isWhitespace).count
            if entry.cleanupProblem != nil { cleanupFailures += 1 }
            if let seconds = entry.cleanupSeconds { cleanup.append(seconds) }
            if let seconds = entry.speechSeconds {
                speech.append(seconds)
                waits.append(seconds + (entry.cleanupSeconds ?? 0))
            }
        }
        averageWait = Self.average(waits)
        longestWait = waits.max()
        averageSpeech = Self.average(speech)
        averageCleanup = Self.average(cleanup)
        secondsSaved = max(Double(words) * (60.0 / 40 - 60.0 / 150) - waits.reduce(0, +), 0)
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
