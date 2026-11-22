import Foundation

public struct ScaleSnapshot: Sendable {
    public private(set) var measurement: ScaleMeasurement?
    public private(set) var lastMeasurementTime: TimeInterval?
    public private(set) var unit: WeightUnit?
    public private(set) var timerState: ScaleTimerState?
    public private(set) var batteryPercent: UInt8?
    public private(set) var integrity: PacketIntegrity?

    public init() {}

    public mutating func invalidateMeasurements() {
        measurement = nil
        lastMeasurementTime = nil
    }

    public mutating func apply(_ event: ScaleEvent, at time: TimeInterval, integrity: PacketIntegrity) {
        switch event {
        case .measurement(let value):
            measurement = value
            lastMeasurementTime = time
            self.integrity = integrity
        case .unit(let next):
            if unit != next {
                measurement = nil
                lastMeasurementTime = nil
            }
            unit = next
        case .battery(let percent, _): batteryPercent = percent
        case .timer(let state): timerState = state
        case .acknowledgement, .unsupported, .deviceName: break
        }
    }

    public func isFresh(at time: TimeInterval, limit: TimeInterval = 2) -> Bool {
        guard let lastMeasurementTime else { return false }
        return time >= lastMeasurementTime && time - lastMeasurementTime <= limit
    }

    public func grams(at time: TimeInterval) -> Double? {
        guard unit == .grams, isFresh(at: time), let measurement, !measurement.overloaded else { return nil }
        return Double(measurement.weightCounts) / 10
    }

    public func displayedWeight(at time: TimeInterval) -> Double? {
        guard let unit, isFresh(at: time), let measurement, !measurement.overloaded else { return nil }
        return Double(measurement.weightCounts) / (unit == .grams ? 10 : 100)
    }

    public func displayedFlow(at time: TimeInterval) -> Double? {
        guard let unit, isFresh(at: time), let measurement, !measurement.overloaded else { return nil }
        return Double(measurement.flowCounts) / (unit == .grams ? 10 : 100)
    }

    public func gramsPerSecond(at time: TimeInterval) -> Double? {
        guard unit == .grams, isFresh(at: time), let measurement, !measurement.overloaded else { return nil }
        return Double(measurement.flowCounts) / 10
    }

    public func elapsedSeconds(at time: TimeInterval) -> UInt16? {
        guard isFresh(at: time), let measurement else { return nil }
        return measurement.elapsedSeconds
    }
}
