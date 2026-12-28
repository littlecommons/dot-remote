import Foundation

/// Decides when a brew has reached its target yield. Fires once per brew, and
/// only after a gradual rise, so placing a cup or a bump on the scale is silent.
public struct TargetYieldAlert: Sendable {
    public private(set) var hasFired = false
    private var flowSeen = false
    private var baseline: (grams: Double, time: TimeInterval)?
    private var last: (grams: Double, time: TimeInterval)?
    private var target: Double?
    private var samplesAtTarget = 0

    public init() {}

    /// Call when a new brew is prepared, such as after a tare.
    public mutating func reset() { self = TargetYieldAlert() }

    public mutating func observe(yield: Double, target: Double, at time: TimeInterval) -> Bool {
        guard yield.isFinite, target.isFinite, target > 0, time.isFinite else { return false }
        if let last, time < last.time { reset() }
        if self.target != target {
            self.target = target
            samplesAtTarget = 0
            // A new target below the current yield has already been passed.
            hasFired = yield >= target
        }
        defer { last = (yield, time) }
        guard let last, let base = baseline else {
            baseline = (yield, time)
            if yield >= target { hasFired = true }
            return false
        }
        // Same 8 g step the auto timer treats as a cup, scaled up across a
        // reconnection so coffee poured in the meantime still counts.
        if abs(yield - last.grams) >= 8 * max(1, time - last.time) {
            baseline = (yield, time)
            flowSeen = false
            samplesAtTarget = 0
            if yield >= target { hasFired = true }
            return false
        }
        if yield < base.grams { baseline = (yield, time) }
        else if yield - base.grams >= 1, time - base.time >= 1 { flowSeen = true }
        guard flowSeen, !hasFired, yield >= target else { samplesAtTarget = 0; return false }
        samplesAtTarget += 1
        guard samplesAtTarget >= 2 else { return false }
        hasFired = true
        return true
    }
}
