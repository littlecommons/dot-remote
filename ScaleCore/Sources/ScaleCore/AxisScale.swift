import Foundation

/// Round numbers for a graph's axis, from zero to just past the largest value.
public struct AxisScale: Equatable, Sendable {
    public let step: Double
    public let top: Double

    /// - Parameter intervals: The most steps there is room for.
    public init(covering value: Double, intervals: Int) {
        let value = value.isFinite ? max(value, 0.001) : 1
        let ideal = value / Double(max(intervals, 1))
        let magnitude = pow(10, floor(log10(ideal)))
        // Steps of 25 or 250 are round too. Steps of 2.5 are not.
        let round = magnitude >= 9.99 ? [1, 2, 2.5, 5, 10] : [1, 2, 5, 10]
        let step = round.map { $0 * magnitude }.first { $0 * Double(max(intervals, 1)) >= value * 0.9999 } ?? 10 * magnitude
        self.step = step
        top = (value * 0.9999 / step).rounded(.up) * step
    }

    public var ticks: [Double] { (0...Int((top / step).rounded())).map { Double($0) * step } }
}
