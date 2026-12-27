import Foundation

/// The motion behind the notch animation: ribbons that follow the voice while listening,
/// then gather into a pulse that swings from side to side while the text is being written.
public final class WaveMotion {
    public struct Frame: Sendable {
        /// Runs faster when the voice is louder.
        public fileprivate(set) var time = 0.0
        /// Smoothed loudness, 0 to 1.
        public fileprivate(set) var level = 0.0
        /// 0 is wide waves, 1 is the gathered pulse.
        public fileprivate(set) var focus = 0.0

        /// How far a ribbon is from the middle line, -1 to 1, at `x` from 0 (left) to 1 (right).
        public func offset(ribbon: Int, x: Double) -> Double {
            let index = Double(ribbon)
            let edge = max(sin(.pi * x), 0)
            let centre = 0.5 + 0.34 * sin(time * 3.4)
            let pulse = exp(-pow((x - centre) / 0.13, 2)) * edge
            let envelope = pow(edge, 1.4) * (1 - focus) + pulse * focus
            let direction: Double = ribbon.isMultiple(of: 2) ? 1 : -1
            let wave = sin(2 * .pi * (1.1 + 0.35 * index) * x + direction * time * (3.1 + 0.9 * index) + index * 1.7)
            let swell = 0.7 + 0.3 * sin(time * 1.3 + index * 2.1)
            return envelope * (0.14 + 0.86 * pow(level, 0.7)) * wave * swell
        }
    }

    /// The microphone's latest loudness, 0 to 1.
    public var level: Float = 0
    public var isWorking = false
    private var frame = Frame()
    private var lastTime: TimeInterval?

    public init() {}

    public func reset() {
        level = 0
        isWorking = false
        frame.level = 0
        frame.focus = 0
    }

    public func advance(to now: TimeInterval) -> Frame {
        let step = min(max(now - (lastTime ?? now), 0), 0.1)
        lastTime = now
        let target = isWorking ? 0.7 : Double(min(max(level, 0), 1))
        // Jump up with the voice, sink back gently.
        frame.level += (target - frame.level) * (1 - exp(-(target > frame.level ? 20 : 5) * step))
        frame.focus += ((isWorking ? 1 : 0) - frame.focus) * (1 - exp(-7 * step))
        frame.time += step * (1 + 1.4 * frame.level)
        return frame
    }
}
