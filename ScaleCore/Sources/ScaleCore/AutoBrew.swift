import Foundation

public enum AutoBrewMode: String, CaseIterable, Sendable {
    case espresso = "Espresso"
    case pourOver = "Pour-over"
}

public enum AutoBrewPhase: Equatable, Sendable {
    case idle, armed, starting, waitingForFlow, running, stopping, finished
    public var isActive: Bool { self != .idle && self != .finished }
}

/// A one-brew detector. Only emits a timer command once; the caller must
/// acknowledge it and read timer state back. No commands survive interruptions.
public struct AutoBrew: Sendable {
    public private(set) var phase: AutoBrewPhase = .idle
    public private(set) var mode: AutoBrewMode = .espresso
    public private(set) var finalYield: Double?
    public private(set) var stopReason: String?
    public private(set) var problem: String?
    public private(set) var flowHasStarted = false
    private var acknowledged = false
    private var startWasManual = false
    private var flowBaseline = 0.0
    private var preflowLastWeight = 0.0
    private var quietSeconds = 5.0
    private var armedAt = 0.0
    private var beganAt: TimeInterval?
    private var lastTime: TimeInterval?
    private var peak = 0.0
    private var activityWeight = 0.0
    private var lastActivity = 0.0
    private var riseSince: TimeInterval?
    private var riseSamples = 0
    private var removalSince: TimeInterval?
    private var removalSamples = 0

    public init() {}

    @discardableResult public mutating func arm(mode: AutoBrewMode, quietSeconds: Double,
                                               grams: Double, timer: ScaleTimerState, at time: TimeInterval) -> Bool {
        guard grams.isFinite, abs(grams) <= 0.3, timer == .reset, time.isFinite else { return false }
        self = AutoBrew()
        self.mode = mode
        self.quietSeconds = min(max(quietSeconds.isFinite ? quietSeconds : 5, 2), 15)
        phase = .armed
        armedAt = time
        lastTime = time
        lastActivity = time
        return true
    }

    public mutating func disarm() { self = AutoBrew() }

    public mutating func changeMode(_ mode: AutoBrewMode) { self.mode = mode }

    /// A manual start still needs ACK/readback, but never qualifies as flow.
    public mutating func manualStartRequested(mode: AutoBrewMode, quietSeconds: Double,
                                               grams: Double, at time: TimeInterval) {
        guard grams.isFinite, time.isFinite else { disarm(); return }
        let resumingFlow = flowHasStarted && phase == .finished && finalYield == nil
        if !resumingFlow { self = AutoBrew() }
        self.mode = mode
        self.quietSeconds = min(max(quietSeconds.isFinite ? quietSeconds : 5, 2), 15)
        startWasManual = !resumingFlow
        acknowledged = false
        flowBaseline = max(grams, 0)
        preflowLastWeight = grams
        lastTime = time
        armedAt = time
        phase = .starting
    }

    /// Attaches stop detection to a timer already reported running by the DOT.
    /// No start command or synthetic acknowledgement is generated.
    public mutating func watchRunningTimer(mode: AutoBrewMode, quietSeconds: Double,
                                          grams: Double, at time: TimeInterval) {
        manualStartRequested(mode: mode, quietSeconds: quietSeconds, grams: grams, at: time)
        if phase == .starting { phase = .waitingForFlow }
    }

    public mutating func suspend() {
        phase = .finished
        finalYield = nil
        acknowledged = false
    }

    public func authorizesQueuedControl(_ control: ScaleControl) -> Bool {
        (phase == .starting && control == .start) || (phase == .stopping && control == .pause)
    }

    public mutating func confirmationFailed(_ reason: String) {
        disarm()
        problem = reason
    }

    public mutating func commandAcknowledged(_ control: ScaleControl, succeeded: Bool) {
        guard (phase == .starting && control == .start) || (phase == .stopping && control == .pause) else { return }
        if succeeded { acknowledged = true }
        else { confirmationFailed("the scale did not confirm the auto timer command. use the timer manually.") }
    }

    public mutating func timerReported(_ timer: ScaleTimerState, isReadback: Bool = false) {
        switch phase {
        case .starting:
            guard acknowledged, isReadback else { return }
            if timer == .running { phase = startWasManual ? .waitingForFlow : .running; acknowledged = false }
            else { confirmationFailed("the timer did not start. use the timer manually.") }
        case .running, .waitingForFlow:
            if timer != .running { suspend() } // manual pause never restarts itself
        case .stopping:
            guard acknowledged, isReadback else { return }
            if timer == .paused { phase = .finished; acknowledged = false }
            else { confirmationFailed("the timer did not pause. use the timer manually.") }
        case .armed:
            if timer == .running { phase = .waitingForFlow }
            else if timer != .reset { suspend() }
        default: break
        }
    }

    public mutating func checkFreshness(at time: TimeInterval) {
        if phase.isActive, let lastTime, time < lastTime || time - lastTime > 2 { disarm() }
        if phase == .armed, time - armedAt > 300 { disarm() }
    }

    public mutating func observe(grams: Double, at time: TimeInterval) -> ScaleControl? {
        guard phase.isActive else { return nil }
        guard grams.isFinite, time.isFinite else { disarm(); return nil }
        checkFreshness(at: time)
        guard phase.isActive else { return nil }
        lastTime = time
        if phase == .armed || phase == .waitingForFlow {
            let step = grams - preflowLastWeight
            preflowLastWeight = grams
            if step >= 8 || grams < flowBaseline - 2 {
                // A cup placement/removal is preparation, not first drops.
                flowBaseline = max(grams, 0)
                riseSince = nil
                riseSamples = 0
                return nil
            }
            // Three positive samples spanning 0.3 s reject a one-off
            // bump; 0.3 g is enough for first drops without reacting to 0.1 g noise.
            if grams - flowBaseline >= 0.3 - 0.0001 {
                if riseSince == nil { riseSince = time }
                riseSamples += 1
                if let riseSince, time - riseSince >= 0.3, riseSamples >= 3 {
                    let needsStartCommand = phase == .armed
                    phase = needsStartCommand ? .starting : .running
                    flowHasStarted = true
                    acknowledged = false
                    beganAt = time
                    peak = grams
                    activityWeight = grams
                    lastActivity = time
                    return needsStartCommand ? .start : nil
                }
            } else { riseSince = nil; riseSamples = 0 }
            return nil
        }
        guard phase == .running else { return nil }
        if grams > peak { peak = grams }
        // Compare against a retained weight, not just the previous packet:
        // repeated small increments still count as flow; 0.1 g wobble does not.
        if grams >= activityWeight + 0.2 - 0.0001 {
            activityWeight = grams
            lastActivity = time
        }
        let removalThreshold = mode == .pourOver ? max(10, peak * 0.1) : max(5, peak * 0.2)
        if peak - grams >= removalThreshold {
            if removalSince == nil { removalSince = time }
            removalSamples += 1
            if let removalSince, time - removalSince >= 0.4, removalSamples >= 3 {
                return finish(reason: mode == .pourOver ? "dripper removed" : "cup removed")
            }
        } else { removalSince = nil; removalSamples = 0 }
        if mode == .espresso, let beganAt, time - beganAt >= 10,
           peak >= 2, time - lastActivity >= quietSeconds {
            return finish(reason: "flow ended")
        }
        return nil
    }

    private mutating func finish(reason: String) -> ScaleControl {
        finalYield = peak
        stopReason = reason
        phase = .stopping
        acknowledged = false
        return .pause
    }
}
