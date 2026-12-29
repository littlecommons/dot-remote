import Foundation
import Testing
@testable import ScaleCore

private struct Feeder {
    var recording = BrewRecording()
    var time = 100.0

    /// Feeds ten readings a second.
    mutating func feed(_ seconds: Double, timer: ScaleTimerState?, elapsed: (Double) -> Double = { _ in 0 },
                       grams: (Double) -> Double) {
        for step in 0..<Int((seconds * 10).rounded()) {
            let t = Double(step) / 10
            recording.observe(grams: grams(t), timer: timer, elapsed: elapsed(t).rounded(.down), at: time)
            time += 0.1
        }
    }
}

struct TargetProgressTests {
    @Test(arguments: [(0.0, 0.0, 0.0), (22.5, 0.5, 0), (45, 1, 0), (54, 1, 0.2), (90, 1, 1), (200, 1, 1), (-3, 0, 0)])
    func laps(yield: Double, filled: Double, over: Double) {
        let progress = TargetProgress(yield: yield, target: 45)
        #expect(abs(progress.filled - filled) < 0.0001)
        #expect(abs(progress.over - over) < 0.0001)
        #expect(progress.gramsOver == max(yield - 45, 0))
    }

    @Test func impossibleTargetsStayEmpty() {
        for target in [0, -1, .nan, .infinity] {
            #expect(TargetProgress(yield: 10, target: target) == TargetProgress(yield: 0, target: 45))
        }
    }
}

struct BrewRecordingTests {
    @Test func followsTheScaleTimer() throws {
        var f = Feeder()
        f.feed(3, timer: .reset) { _ in 0 }
        #expect(f.recording.samples.isEmpty)
        f.feed(20, timer: .running, elapsed: { $0 }) { $0 * 2 }
        #expect(f.recording.isActive)
        #expect(abs(f.recording.duration - 19.9) < 0.2)
        let middle = try #require(f.recording.samples.nearest(to: 10))
        #expect(abs(middle.grams - 20) < 0.3)
        #expect(abs(middle.gramsPerSecond - 2) < 0.05)
        #expect(f.recording.samples.nearest(to: -5)?.time == 0)
        #expect(f.recording.samples.nearest(to: 99) == f.recording.samples.last)
    }

    @Test func attachesToATimerAlreadyRunning() {
        var f = Feeder()
        f.feed(5, timer: .running, elapsed: { 12 + $0 }) { 20 + $0 }
        #expect(abs((f.recording.samples.first?.time ?? 0) - 12) < 0.01)
    }

    @Test func dripsAfterPauseThenHolds() {
        var f = Feeder()
        f.feed(20, timer: .running, elapsed: { $0 }) { $0 * 2 }
        f.feed(30, timer: .paused, elapsed: { _ in 20 }) { min(40 + $0, 42) }
        #expect(!f.recording.isActive)
        #expect(abs(f.recording.duration - 30) < 0.3)
        #expect(f.recording.samples.last?.grams == 42)
        // Lifting the cup changes nothing afterwards.
        let kept = f.recording.samples
        f.feed(10, timer: .paused, elapsed: { _ in 20 }) { _ in -180 }
        #expect(f.recording.samples == kept)
    }

    @Test func resumingAPausedTimerContinuesItsTime() {
        var f = Feeder()
        f.feed(10, timer: .running, elapsed: { $0 }) { $0 }
        f.feed(4, timer: .paused, elapsed: { _ in 10 }) { _ in 10 }
        f.feed(5, timer: .running, elapsed: { 10 + $0 }) { 10 + $0 }
        #expect(abs(f.recording.duration - 14.9) < 0.3)
        #expect(zip(f.recording.samples, f.recording.samples.dropFirst()).allSatisfy { $0.time < $1.time })
    }

    @Test func resetAndTareClear() {
        var f = Feeder()
        f.feed(10, timer: .running, elapsed: { $0 }) { $0 }
        f.feed(1, timer: .paused, elapsed: { _ in 10 }) { _ in 10 }
        f.feed(1, timer: .reset) { _ in 10 }
        #expect(f.recording.samples.isEmpty)
        f.feed(3, timer: .running, elapsed: { $0 }) { $0 }
        #expect(f.recording.samples.count > 20)
        f.recording.clear()
        #expect(f.recording.samples.isEmpty)
    }

    @Test func liftingADripperKeepsTimeAndIsNotFlow() throws {
        var f = Feeder()
        f.feed(30, timer: .running, elapsed: { $0 }) { $0 * 5 }
        f.feed(3, timer: .running, elapsed: { 30 + $0 }) { _ in -300 }
        #expect(abs(f.recording.duration - 32.9) < 0.2)
        f.feed(10, timer: .running, elapsed: { 33 + $0 }) { 150 + $0 * 5 }
        #expect(f.recording.isActive)
        #expect(f.recording.samples.filter(\.startsSegment).count == 1)
        #expect(try #require(f.recording.samples.map(\.gramsPerSecond).max()) < 5.5)
        #expect(abs(try #require(f.recording.samples.last).gramsPerSecond - 5) < 0.1)
    }

    @Test func liftingTheCupJustBeforeStoppingTheTimerIsLeftOut() throws {
        var f = Feeder()
        f.feed(28, timer: .running, elapsed: { $0 }) { min($0 * 1.5, 36) }
        f.feed(2, timer: .running, elapsed: { 28 + $0 }) { _ in -180 }
        f.feed(4, timer: .paused, elapsed: { _ in 30 }) { _ in -180 }
        #expect(!f.recording.isActive)
        #expect(f.recording.samples.last?.grams == 36)
        #expect(abs(f.recording.duration - 28) < 0.2)
    }

    @Test func aShortDipWithoutATimerIsPartOfTheCurve() {
        var f = Feeder()
        f.feed(2, timer: .reset) { _ in 0 }
        f.feed(12, timer: .reset) { $0 * 3 }
        f.feed(0.5, timer: .reset) { _ in 10 }
        f.feed(5, timer: .reset) { 36 + $0 * 3 }
        #expect(f.recording.isActive)
        #expect(f.recording.samples.contains { $0.grams == 10 && $0.time > 10 })
        #expect(f.recording.samples.filter(\.startsSegment).count == 1)
        #expect(zip(f.recording.samples, f.recording.samples.dropFirst()).allSatisfy { $0.time < $1.time })
    }

    /// Pressing the scale by hand, as on a real one that froze the graph: quick
    /// presses, a slow climb with dips, then nothing on it while the timer runs.
    static func pressed(_ t: Double) -> Double {
        switch t {
        case 1.5..<2.4: 44 * sin((t - 1.5) / 0.9 * .pi)
        case 3.7..<5.2: 62 * sin((t - 3.7) / 1.5 * .pi)
        case 7.2..<8: 53 * sin((t - 7.2) / 0.8 * .pi)
        case 9..<12.6: 10 + (t - 9) * 7
        case 12.6..<13: 18
        case 13..<14.4: 32 + (t - 13) * 20
        case 14.4..<15.6: 26
        case 15.6..<16.4: 30 + (t - 15.6) * 40
        default: 0
        }
    }

    @Test func theCurveKeepsUpWithTheTimerWhateverTheWeightDoes() throws {
        var f = Feeder()
        for second in 0..<60 {
            f.feed(1, timer: .running, elapsed: { Double(second) + $0 }) { Self.pressed(Double(second) + $0) }
            #expect(f.recording.duration > Double(second) + 0.8, "stopped at \(f.recording.duration) s")
        }
        let samples = f.recording.samples
        #expect(samples.last?.grams == 0)
        #expect(samples.last?.gramsPerSecond == 0)
        #expect(samples.filter(\.startsSegment).count == 1, "no gaps while readings arrive")
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $1.time - $0.time < 0.25 })
    }

    /// The same presses with the timer never started.
    @Test func theCurveKeepsGoingWithoutTheTimerToo() throws {
        var f = Feeder()
        f.feed(2, timer: .reset) { _ in 0 }
        f.feed(3, timer: .reset) { $0 * 4 }
        for second in 1...50 {
            f.feed(1, timer: .reset) { Self.pressed(Double(second - 1) + $0) }
            #expect(f.recording.isActive)
            #expect(abs(f.recording.duration - 3 - Double(second)) < 0.8, "stopped at \(f.recording.duration) s")
        }
        #expect(f.recording.samples.last?.grams == 0)
        #expect(f.recording.samples.last?.gramsPerSecond == 0)
        #expect(f.recording.samples.filter(\.startsSegment).count == 1)
    }

    @Test func withoutATimerTheCurveOnlyRestsWhenNothingHappens() throws {
        var f = Feeder()
        f.feed(2, timer: .reset) { _ in 0 }
        f.feed(20, timer: .reset) { $0 * 5 }
        f.feed(90, timer: .reset) { _ in 100 }
        #expect(!f.recording.isActive)
        #expect(f.recording.duration < 27)
        // More water on the same brew carries on where it was.
        f.feed(10, timer: .reset) { 100 + $0 * 5 }
        #expect(f.recording.isActive)
        #expect(try #require(f.recording.samples.last).grams > 145)
        #expect(f.recording.duration > 115)
        #expect(f.recording.samples.contains { abs($0.grams - 50) < 1 })
    }

    @Test func aKnockDoesNotEndTheCurve() {
        var f = Feeder()
        f.feed(10, timer: .running, elapsed: { $0 }) { $0 }
        f.feed(0.3, timer: .running, elapsed: { 10 + $0 }) { _ in 400 }
        f.feed(10, timer: .running, elapsed: { 10.3 + $0 }) { 10 + $0 }
        #expect(abs((f.recording.samples.last?.grams ?? 0) - 19.9) < 0.3)
    }

    @Test func beginsWithoutATimerWhenWeightClimbs() {
        var f = Feeder()
        f.feed(5, timer: .reset) { _ in 0 }
        f.feed(20, timer: .reset) { $0 * 2 }
        #expect(f.recording.isActive)
        #expect(abs(f.recording.duration - 19.6) < 0.4)
        f.feed(90, timer: .reset) { _ in 40 }
        #expect(!f.recording.isActive)
        #expect(f.recording.duration < 26)
    }

    @Test func placingACupIsNotABrew() {
        var f = Feeder()
        f.feed(3, timer: .reset) { _ in 0 }
        f.feed(20, timer: .reset) { _ in 212.4 }
        #expect(f.recording.samples.isEmpty)
    }

    @Test func aFinishedCurveSurvivesTheCupComingBack() {
        var f = Feeder()
        f.feed(3, timer: .reset) { _ in 0 }
        f.feed(20, timer: .reset) { $0 * 2 }
        f.feed(5, timer: .reset) { _ in -180 }
        #expect(f.recording.isActive)
        f.feed(60, timer: .reset) { _ in -180 }
        let kept = f.recording.samples
        #expect(!f.recording.isActive)
        f.feed(5, timer: .reset) { _ in 40 }
        #expect(f.recording.samples == kept)
        f.feed(3, timer: .reset) { _ in 0 }
        f.feed(4, timer: .reset) { $0 * 3 }
        #expect(f.recording.duration < 5)
    }

    @Test func continuesAfterALostConnection() {
        var f = Feeder()
        f.feed(10, timer: .running, elapsed: { $0 }) { $0 }
        f.recording.interrupt()
        f.time += 6
        f.feed(5, timer: .running, elapsed: { 16 + $0 }) { 16 + $0 }
        #expect(abs(f.recording.duration - 20.9) < 0.5)
        #expect(f.recording.samples.filter(\.startsSegment).count == 2)
    }

    @Test func keepsTheCurveWhenTheTimerWasResetWhileAway() {
        var f = Feeder()
        f.feed(10, timer: .running, elapsed: { $0 }) { $0 }
        f.recording.interrupt()
        f.feed(2, timer: .reset) { _ in 0 }
        #expect(!f.recording.isActive)
        #expect(f.recording.samples.count > 80)
        f.feed(2, timer: .running, elapsed: { $0 }) { $0 }
        #expect(f.recording.duration < 3)
    }

    @Test func longBrewsStaySmall() {
        var f = Feeder()
        f.feed(3700, timer: .running, elapsed: { min($0, 3599) }) { $0 / 10 }
        #expect(f.recording.samples.count < 1200)
        #expect(f.recording.duration > 3500)
        #expect(f.recording.samples.first?.time == 0)
    }

    @Test func flowAgreesWithTheScaleOnARealPour() throws {
        let url = try #require(Bundle.module.url(forResource: "tes017-v1.0.4-pour", withExtension: "jsonl", subdirectory: "Fixtures"))
        var stream = PacketStream(allowZeroCRC: true)
        var recording = BrewRecording()
        var reported: [(time: Double, flow: Double)] = []
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            let entry = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            guard entry["type"] as? String == "rx", let hex = entry["hex"] as? String,
                  let time = entry["monotonic"] as? Double else { continue }
            let data = Data(stride(from: 0, to: hex.count, by: 2).compactMap {
                UInt8(hex.dropFirst($0).prefix(2), radix: 16)
            })
            for frame in stream.receive(data) {
                guard case .measurement(let m) = try ScaleProtocol.decode(frame) else { continue }
                recording.observe(grams: Double(m.weightCounts) / 10, timer: .reset, elapsed: 0, at: time)
                reported.append((time, Double(m.flowCounts) / 10))
            }
        }
        #expect(recording.samples.count > 50)
        let most = try #require(recording.samples.map(\.gramsPerSecond).max())
        #expect(most < 40, "the scale itself reports spikes up to 99 g/s")
        // The weight the curve adds up to is the weight that was poured.
        // It starts at -6.2 g, a hand coming off the scale, which is not flow.
        #expect(recording.samples.prefix { $0.time < 2 }.allSatisfy { $0.gramsPerSecond == 0 })
        // It ends with the cup being lifted, which is not flow either.
        let poured = try #require(recording.samples.nearest(to: 40)).grams - max(recording.samples[0].grams, 0)
        #expect(try #require(recording.samples.last).grams < -300)
        let summed = zip(recording.samples, recording.samples.dropFirst()).reduce(0) { sum, pair in
            sum + (pair.1.time - pair.0.time) * (pair.0.gramsPerSecond + pair.1.gramsPerSecond) / 2
        }
        #expect(abs(summed - poured) < poured * 0.1)
    }
}
