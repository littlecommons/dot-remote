import Foundation

/// Limits how long an unused scale stays connected behind the Lock Screen.
/// A running timer gets longer, since immersion brews sit still for minutes.
public struct BackgroundIdle: Sendable {
    public static let idleLimit: TimeInterval = 5 * 60
    public static let runningTimerLimit: TimeInterval = 30 * 60
    private var lastGrams: Double?
    private var lastTimer: ScaleTimerState?
    private var lastChange: TimeInterval

    public init(at time: TimeInterval) { lastChange = time }

    public mutating func observe(weight: Double?, timer: ScaleTimerState?, at time: TimeInterval) {
        if let weight, lastGrams.map({ abs($0 - weight) >= 0.5 }) ?? true {
            lastGrams = weight
            lastChange = time
        }
        if let timer, timer != lastTimer {
            lastTimer = timer
            lastChange = time
        }
    }

    public func hasExpired(at time: TimeInterval) -> Bool {
        time - lastChange >= (lastTimer == .running ? Self.runningTimerLimit : Self.idleLimit)
    }
}
