import Foundation

public enum DoseCapturePhase: Equatable, Sendable {
    case idle
    case awaitingTare
    case waitingForZero
    case waitingForGrounds
    case settling
    case captured(Double)
    case failed(String)

    public var isActive: Bool {
        switch self {
        case .awaitingTare, .waitingForZero, .waitingForGrounds, .settling: true
        default: false
        }
    }
}

/// Explicitly armed capture of a stable dry dose. A container must first be
/// tared; stability is evaluated only from new, valid gram measurements.
public struct DoseCapture: Sendable {
    public private(set) var phase: DoseCapturePhase = .idle
    private var beganAt: TimeInterval?
    private var lastSampleAt: TimeInterval?
    private var stableSince: TimeInterval?
    private var low = 0.0
    private var high = 0.0
    private var samples = 0

    public init() {}

    public mutating func begin(at time: TimeInterval) {
        phase = .awaitingTare
        beganAt = time
        lastSampleAt = nil
        resetWindow()
    }

    public mutating func acknowledgeTare(succeeded: Bool) {
        guard phase == .awaitingTare else { return }
        phase = succeeded ? .waitingForZero : .failed("Tare was not confirmed. Start again with the empty container.")
        resetWindow()
    }

    public mutating func observe(grams: Double, flow: Double, at time: TimeInterval) {
        guard phase.isActive, phase != .awaitingTare else { return }
        guard grams.isFinite, flow.isFinite, time.isFinite else { fail("Invalid reading. Start again."); return }
        if let lastSampleAt, time < lastSampleAt { fail("Readings were interrupted. Start again."); return }
        if let lastSampleAt, time - lastSampleAt > 2 { fail("Readings were interrupted. Start again."); return }
        lastSampleAt = time
        if phase == .waitingForZero {
            guard abs(grams) <= 0.2 else { resetWindow(); return }
            if stableSince == nil { stableSince = time }
            samples += 1
            if let stableSince, time - stableSince >= 0.2, samples >= 3 {
                phase = .waitingForGrounds
                resetWindow()
            }
            return
        }
        guard (0.5...100).contains(grams) else {
            phase = .waitingForGrounds
            resetWindow()
            return
        }
        guard abs(flow) <= 0.5 else { phase = .waitingForGrounds; resetWindow(); return }
        if stableSince == nil || grams < low - 0.01 || grams > high + 0.01 {
            // Restart only if the full window exceeds the 0.2 g tolerance.
            if stableSince == nil || max(high, grams) - min(low, grams) > 0.2001 {
                stableSince = time
                low = grams
                high = grams
                samples = 0
            }
        }
        low = min(low, grams)
        high = max(high, grams)
        samples += 1
        phase = .settling
        if let stableSince, time - stableSince >= 1.5, samples >= 10 {
            phase = .captured((grams * 10).rounded() / 10)
        }
    }

    public mutating func checkTimeout(at time: TimeInterval) {
        guard phase.isActive, let beganAt else { return }
        if time - beganAt > 120 { fail("Capture timed out. Start again when the grounds are ready.") }
        else if let lastSampleAt, time - lastSampleAt > 2 { fail("Readings stopped. Reconnect and start again.") }
    }

    public mutating func fail(_ reason: String) {
        phase = .failed(reason)
        resetWindow()
    }

    public mutating func cancel() { self = DoseCapture() }

    private mutating func resetWindow() {
        stableSince = nil
        low = 0
        high = 0
        samples = 0
    }
}
