import Foundation

public struct BrewSample: Equatable, Sendable {
    /// Seconds since the brew began, matching the scale's timer when it runs.
    public let time: TimeInterval
    public let grams: Double
    public let gramsPerSecond: Double
    /// Readings were missing before this one, so no line should join them.
    public let startsSegment: Bool
}

/// The weight curve of the latest brew, held in memory only. It follows the
/// scale's timer. Without one, it begins when the weight starts to climb. The
/// finished curve stays until a tare, a timer reset or the next brew.
public struct BrewRecording: Sendable {
    public private(set) var samples: [BrewSample] = []
    public private(set) var isActive = false

    private static let longest: TimeInterval = 3600
    private static let capacity = 1200
    private static let dripTime: TimeInterval = 10
    private static let quietTime: TimeInterval = 60

    private var origin: TimeInterval = 0
    private var followsTimer = false
    private var lastTimer: ScaleTimerState?
    private var pausedAt: TimeInterval?
    private var spacing: TimeInterval = 0.1
    private var brokenLine = false
    private var flow = FlowEstimator()
    private var recent: [(time: TimeInterval, grams: Double)] = []
    private var sustainedPeak = -Double.infinity
    private var lastGrowth: (time: TimeInterval, grams: Double) = (0, 0)
    private var droppedSince: TimeInterval?
    // Looks for a gradual rise while nothing is being recorded.
    private var baseline: Double?
    private var previousGrams: Double?
    private var riseSince: TimeInterval?
    private var riseSamples = 0

    public init() {}

    public var duration: TimeInterval { samples.last?.time ?? 0 }

    public mutating func clear() {
        let timer = lastTimer
        self = BrewRecording()
        lastTimer = timer
    }

    /// The link dropped. A brew that is still running can continue afterwards.
    public mutating func interrupt() {
        lastTimer = nil
        brokenLine = true
        recent = []
        baseline = nil
        previousGrams = nil
        riseSince = nil
        riseSamples = 0
    }

    /// The recorded reading closest to a moment in the brew.
    public func sample(nearest time: TimeInterval) -> BrewSample? {
        guard !samples.isEmpty else { return nil }
        var low = 0, high = samples.count - 1
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].time < time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return samples[0] }
        let before = samples[low - 1], after = samples[low]
        return time - before.time <= after.time - time ? before : after
    }

    public mutating func observe(grams: Double, timer: ScaleTimerState?, elapsed: TimeInterval?, at time: TimeInterval) {
        guard grams.isFinite, time.isFinite else { return }
        follow(timer: timer, elapsed: elapsed, at: time)
        if isActive { record(grams, at: time) } else { watchForRise(grams, at: time) }
    }

    private mutating func follow(timer: ScaleTimerState?, elapsed: TimeInterval?, at time: TimeInterval) {
        guard let timer else { return }
        let previous = lastTimer
        lastTimer = timer
        switch timer {
        case .running:
            let elapsed = elapsed ?? 0
            guard followsTimer, !samples.isEmpty, previous != .reset else {
                begin(origin: time - elapsed, followsTimer: true)
                return
            }
            pausedAt = nil
            if previous == .paused || !isActive || time - origin < elapsed - 0.5 || time - origin > elapsed + 2.5 {
                // The scale only reports whole seconds, so agreement is loose.
                if previous != .paused, elapsed < duration - 2.5 {
                    begin(origin: time - elapsed, followsTimer: true)
                    return
                }
                origin = time - elapsed
                samples.removeAll { $0.time >= elapsed }
                isActive = true
            }
        case .paused:
            if isActive, followsTimer, pausedAt == nil { pausedAt = time }
        case .reset:
            if let previous, previous != .reset { clear() }
            else if previous == nil, followsTimer { isActive = false }
        }
    }

    private mutating func begin(origin: TimeInterval, followsTimer: Bool) {
        let timer = lastTimer, history = recent
        self = BrewRecording()
        lastTimer = timer
        recent = history
        self.origin = origin
        self.followsTimer = followsTimer
        isActive = true
        lastGrowth = (0, -.infinity)
    }

    private mutating func record(_ grams: Double, at time: TimeInterval) {
        let moment = time - origin
        guard moment >= 0, moment <= Self.longest else { isActive = false; return }
        if let pausedAt, time - pausedAt > Self.dripTime { isActive = false; return }

        recent.append((time, grams))
        recent.removeAll { time - $0.time > 1 }
        // A knock lasts a moment. Only a weight held for most of a second counts
        // as the most that was ever in the cup.
        if let first = recent.first, time - first.time >= 0.8, let least = recent.map(\.grams).min() {
            sustainedPeak = max(sustainedPeak, least)
        }

        if sustainedPeak.isFinite, grams < sustainedPeak - max(5, abs(sustainedPeak) * 0.1) {
            // The cup or dripper was lifted. While the timer runs it may return.
            if droppedSince == nil { droppedSince = time }
            brokenLine = true
            if timerIsDone, let droppedSince, time - droppedSince >= 1 { isActive = false }
            return
        }
        droppedSince = nil

        if grams >= lastGrowth.grams + 0.2 { lastGrowth = (moment, grams) }
        if !followsTimer, moment - lastGrowth.time > Self.quietTime {
            isActive = false
            samples.removeAll { $0.time > lastGrowth.time + 5 }
            return
        }
        append(grams, at: moment)
    }

    private var timerIsDone: Bool { !followsTimer || pausedAt != nil }

    private mutating func append(_ grams: Double, at moment: TimeInterval) {
        let starts = brokenLine || samples.isEmpty
        if starts { flow.reset() }
        let rate = max(0, flow.observe(grams: grams, at: moment))
        // Packets arrive unevenly, so a little early still counts.
        if let last = samples.last, moment - last.time < spacing * 0.9, !starts { return }
        brokenLine = false
        samples.append(BrewSample(time: moment, grams: grams, gramsPerSecond: rate, startsSegment: starts))
        guard samples.count >= Self.capacity else { return }
        spacing *= 2
        samples = samples.enumerated().filter { $0.offset.isMultiple(of: 2) || $0.element.startsSegment }.map(\.element)
    }

    private mutating func watchForRise(_ grams: Double, at time: TimeInterval) {
        defer { previousGrams = grams }
        guard let start = baseline, let previousGrams else { baseline = grams; return }
        // A step this large is a cup being placed, not coffee.
        if abs(grams - previousGrams) >= 8 || grams < start - 0.3 {
            baseline = grams
            riseSince = nil
            riseSamples = 0
            return
        }
        guard grams >= start + 0.5 else { riseSince = nil; riseSamples = 0; return }
        if riseSince == nil { riseSince = time }
        riseSamples += 1
        guard let riseSince, riseSamples >= 3, time - riseSince >= 0.3 else { return }
        // A finished curve only gives way to a new brew that starts from zero.
        guard samples.isEmpty || abs(start) <= 1 else { return }
        begin(origin: riseSince, followsTimer: false)
        append(start, at: 0)
        record(grams, at: time)
    }
}
