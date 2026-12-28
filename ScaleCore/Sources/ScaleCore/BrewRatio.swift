import Foundation

public enum BrewRecipeError: Error, Equatable, Sendable {
    case invalidDose
    case invalidRatio
}

public struct BrewRecipe: Equatable, Sendable {
    public let doseGrams: Double
    public let targetRatio: Double
    public var targetYieldGrams: Double { doseGrams * targetRatio }

    public init(doseGrams: Double, targetRatio: Double) throws(BrewRecipeError) {
        guard doseGrams.isFinite, (0.1...1000).contains(doseGrams) else { throw .invalidDose }
        guard targetRatio.isFinite, (0.1...100).contains(targetRatio) else { throw .invalidRatio }
        self.doseGrams = doseGrams
        self.targetRatio = targetRatio
    }
}

public enum CupPreparation: Equatable, Sendable {
    case needsTare
    case awaitingAcknowledgement
    case waitingForZero
    case ready
}

/// Tracks net yield after verified tare/settled zero or explicit midshot adoption.
/// No BLE command, timer operation, or espresso-machine control is performed here.
public struct BrewRatioSession: Sendable {
    public private(set) var recipe: BrewRecipe?
    public private(set) var preparation: CupPreparation = .needsTare
    public private(set) var latestYieldGrams: Double?
    public private(set) var latestTime: TimeInterval?
    public private(set) var baselineIsTared = false
    private var zeroStart: TimeInterval?
    private var zeroSamples = 0
    private var peakYield = 0.0
    private var lastObservedTime: TimeInterval?

    public init() {}

    public mutating func configure(_ recipe: BrewRecipe) {
        self.recipe = recipe
    }

    /// Editing dose uses the net weight already displayed by the scale.
    /// It never performs a tare or alters a running timer.
    public mutating func adoptNetYield(grams: Double, at time: TimeInterval) {
        guard grams.isFinite, grams >= 0, time.isFinite else { return }
        preparation = .ready
        baselineIsTared = false
        latestYieldGrams = grams
        latestTime = time
        lastObservedTime = time
        peakYield = grams
    }

    /// Continues a brew after a dropped connection. The scale keeps its own tare,
    /// so the reading still counts unless the cup was removed meanwhile.
    public mutating func resume(previousYield: Double, grams: Double, at time: TimeInterval) -> Bool {
        guard preparation == .needsTare, grams.isFinite, grams >= previousYield - 2 else { return false }
        adoptNetYield(grams: grams, at: time)
        return preparation == .ready
    }

    public mutating func beginCupTare() {
        invalidate()
        preparation = .awaitingAcknowledgement
    }

    /// The user chose a known vessel offset on an empty-zeroed scale.
    /// Observe settled net zero before treating this baseline as prepared.
    public mutating func beginSavedWeightBaseline() {
        invalidate()
        preparation = .waitingForZero
    }

    public mutating func acknowledgeCupTare(succeeded: Bool) {
        guard preparation == .awaitingAcknowledgement else { return }
        preparation = succeeded ? .waitingForZero : .needsTare
    }

    public mutating func observe(grams: Double, at time: TimeInterval) {
        guard grams.isFinite, time.isFinite else { return }
        guard preparation == .waitingForZero || preparation == .ready else { return }
        if let previous = lastObservedTime, time < previous || time - previous > 2 {
            invalidate()
            return
        }
        lastObservedTime = time
        if preparation == .waitingForZero {
            guard abs(grams) <= 0.2 else { zeroStart = nil; zeroSamples = 0; return }
            if zeroStart == nil { zeroStart = time }
            zeroSamples += 1
            guard let zeroStart, time - zeroStart >= 0.2, zeroSamples >= 3 else { return }
            preparation = .ready
            baselineIsTared = true
        }
        guard preparation == .ready else { return }
        if let latestTime, time - latestTime > 2 { invalidate(); return }
        // Removing/replacing the cup or retaring externally invalidates the
        // beverage baseline. Small 0.1 g fluctuations remain normal readings.
        guard grams >= -0.2, grams >= peakYield - 2 else { invalidate(); return }
        latestYieldGrams = max(grams, 0)
        latestTime = time
        peakYield = max(peakYield, grams)
    }

    public mutating func invalidate() {
        baselineIsTared = false
        preparation = .needsTare
        latestYieldGrams = nil
        latestTime = nil
        zeroStart = nil
        zeroSamples = 0
        peakYield = 0
        lastObservedTime = nil
    }

    public func ratio(at time: TimeInterval) -> Double? {
        guard let recipe, let yield = freshYield(at: time) else { return nil }
        return yield / recipe.doseGrams
    }

    public func freshYield(at time: TimeInterval) -> Double? {
        guard preparation == .ready, let latestTime, time >= latestTime,
              time - latestTime <= 2 else { return nil }
        return latestYieldGrams
    }

    public func reachedTarget(at time: TimeInterval) -> Bool {
        guard let recipe, let yield = freshYield(at: time) else { return false }
        return yield >= recipe.targetYieldGrams
    }
}
