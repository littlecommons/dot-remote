import Foundation

/// Flow from the change in weight over the last second. The flow a scale
/// reports jumps between packets, and some scales report none.
public struct FlowEstimator: Sendable {
    private static let window: TimeInterval = 1
    private var readings: [(time: TimeInterval, grams: Double)] = []

    public init() {}

    public mutating func reset() { readings = [] }

    /// Grams per second, negative while weight is being removed.
    public mutating func observe(grams: Double, at time: TimeInterval) -> Double {
        if let last = readings.last, time < last.time || time - last.time > 2 { readings = [] }
        readings.append((time, grams))
        // Keep one reading from just before the window, so it is always covered.
        while readings.count > 2, time - readings[1].time >= Self.window { readings.removeFirst() }
        guard let first = readings.first, time - first.time >= 0.3 else { return 0 }
        return (grams - first.grams) / (time - first.time)
    }
}
