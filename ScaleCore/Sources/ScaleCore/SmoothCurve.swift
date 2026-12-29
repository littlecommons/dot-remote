import Foundation

/// A smooth line through noisy readings. It passes through every real peak and
/// dip and through the latest reading, and never goes beyond them: between two
/// of its points it only rises or only falls.
public struct SmoothCurve: Sendable {
    public struct Point: Equatable, Sendable {
        public let time: TimeInterval
        public let value: Double
        /// Change per second of the line at this point.
        public internal(set) var slope = 0.0
    }

    public private(set) var points: [Point] = []

    /// - Parameters:
    ///   - spacing: Readings closer together than this are averaged between peaks.
    ///   - noise: A change smaller than this is not a peak or a dip.
    public init(_ readings: [(time: TimeInterval, value: Double)], spacing: TimeInterval, noise: Double) {
        guard let first = readings.first else { return }
        guard readings.count > 2, spacing > 0 else {
            points = readings.map { Point(time: $0.time, value: $0.value) }
            setSlopes()
            return
        }
        points = [Point(time: first.time, value: first.value)]
        let turns = Self.turns(in: readings, noise: noise)
        for (from, to) in zip(turns, turns.dropFirst()) {
            let end = readings[to]
            var index = from + 1
            while index < to {
                // Fixed steps in time, so the line keeps still as readings arrive.
                let step = (readings[index].time / spacing).rounded(.down)
                var time = 0.0, value = 0.0, count = 0.0
                while index < to, (readings[index].time / spacing).rounded(.down) == step {
                    time += readings[index].time; value += readings[index].value; count += 1; index += 1
                }
                let low = min(readings[from].value, end.value), high = max(readings[from].value, end.value)
                let average = Point(time: time / count, value: min(max(value / count, low), high))
                // Two points almost on top of each other would make a kink.
                if average.time - points[points.count - 1].time >= spacing * 0.3, end.time - average.time >= spacing * 0.3 {
                    points.append(average)
                }
            }
            points.append(Point(time: end.time, value: end.value))
        }
        setSlopes()
    }

    public func value(at time: TimeInterval) -> Double? {
        guard let first = points.first, let last = points.last else { return nil }
        if time <= first.time { return first.value }
        if time >= last.time { return last.value }
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if points[middle].time <= time { low = middle } else { high = middle }
        }
        let a = points[low], b = points[high], width = b.time - a.time
        let t = (time - a.time) / width, u = 1 - t
        return u * u * (1 + 2 * t) * a.value + t * t * (3 - 2 * t) * b.value
            + width * t * u * (u * a.slope - t * b.slope)
    }

    /// The first and last reading, and each peak and dip between them.
    private static func turns(in readings: [(time: TimeInterval, value: Double)], noise: Double) -> [Int] {
        var turns = [0], high = 0, low = 0, rising: Bool?
        for index in readings.indices.dropFirst() {
            let value = readings[index].value
            // The latest of equal readings, so a line leaves a flat part on time.
            if value >= readings[high].value { high = index }
            if value <= readings[low].value { low = index }
            if rising != false, readings[high].value - value > noise {
                if high > turns[turns.count - 1] { turns.append(high) }
                rising = false
                low = index
            } else if rising != true, value - readings[low].value > noise {
                if low > turns[turns.count - 1] { turns.append(low) }
                rising = true
                high = index
            }
        }
        if turns[turns.count - 1] != readings.count - 1 { turns.append(readings.count - 1) }
        return turns
    }

    /// Slopes by Steffen's method, which cannot overshoot.
    private mutating func setSlopes() {
        guard points.count > 1 else { return }
        func rise(_ index: Int) -> Double {
            let width = points[index + 1].time - points[index].time
            return width > 0 ? (points[index + 1].value - points[index].value) / width : 0
        }
        points[0].slope = rise(0)
        points[points.count - 1].slope = rise(points.count - 2)
        for index in points.indices.dropFirst().dropLast() {
            let before = rise(index - 1), after = rise(index)
            guard before * after > 0 else { points[index].slope = 0; continue }
            let left = points[index].time - points[index - 1].time, right = points[index + 1].time - points[index].time
            let middle = abs(before * right + after * left) / (left + right)
            points[index].slope = (before > 0 ? 2 : -2) * min(abs(before), abs(after), middle / 2)
        }
    }
}
