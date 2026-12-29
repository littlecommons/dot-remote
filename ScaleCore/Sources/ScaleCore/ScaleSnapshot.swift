import Foundation

public struct ScaleSnapshot: Sendable {
    private var measurement: ScaleMeasurement?
    private var decoded: ScaleReading?
    public private(set) var lastMeasurementTime: TimeInterval?
    public private(set) var unit: WeightUnit?
    public private(set) var timerState: ScaleTimerState?
    public private(set) var batteryPercent: UInt8?
    public private(set) var integrity: PacketIntegrity?

    public init() {}

    /// Overload is known before the unit is.
    public var isOverloaded: Bool? { measurement?.overloaded ?? decoded?.overloaded }

    private var reading: ScaleReading? {
        if let decoded { return decoded }
        guard let unit, let measurement else { return nil }
        let divisor = unit == .grams ? 10.0 : 100.0
        return ScaleReading(weight: Double(measurement.weightCounts) / divisor,
                            flow: Double(measurement.flowCounts) / divisor,
                            elapsedSeconds: measurement.elapsedSeconds, overloaded: measurement.overloaded)
    }

    public mutating func invalidateMeasurements() {
        measurement = nil
        decoded = nil
        lastMeasurementTime = nil
    }

    public mutating func apply(_ event: ScaleEvent, at time: TimeInterval, integrity: PacketIntegrity) {
        switch event {
        case .measurement(let value):
            measurement = value
            decoded = nil
            lastMeasurementTime = time
            self.integrity = integrity
        case .reading(let value):
            decoded = value
            measurement = nil
            lastMeasurementTime = time
            self.integrity = integrity
        case .unit(let next):
            if unit != next { invalidateMeasurements() }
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

    private func usableReading(at time: TimeInterval) -> ScaleReading? {
        guard unit != nil, isFresh(at: time), let reading, !reading.overloaded else { return nil }
        return reading
    }

    public func grams(at time: TimeInterval) -> Double? {
        unit == .grams ? usableReading(at: time)?.weight : nil
    }

    public func displayedWeight(at time: TimeInterval) -> Double? { usableReading(at: time)?.weight }

    /// Nil when the scale does not measure flow.
    public func displayedFlow(at time: TimeInterval) -> Double? { usableReading(at: time)?.flow }

    public func gramsPerSecond(at time: TimeInterval) -> Double? {
        unit == .grams ? usableReading(at: time)?.flow : nil
    }

    public func elapsedSeconds(at time: TimeInterval) -> UInt16? {
        guard isFresh(at: time) else { return nil }
        return measurement?.elapsedSeconds ?? decoded?.elapsedSeconds
    }
}
