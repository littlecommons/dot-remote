/// How far a brew is towards its target, and how far past it.
public struct TargetProgress: Equatable, Sendable {
    /// The first lap, from an empty cup to the target.
    public let filled: Double
    /// The second lap, from the target to twice the target.
    public let over: Double
    public let gramsOver: Double

    public init(yield: Double, target: Double) {
        guard yield.isFinite, target.isFinite, target > 0 else {
            (filled, over, gramsOver) = (0, 0, 0)
            return
        }
        filled = min(max(yield / target, 0), 1)
        over = min(max(yield / target - 1, 0), 1)
        gramsOver = max(yield - target, 0)
    }
}
