import Testing
@testable import ScaleCore

@Suite struct TargetYieldTests {
    /// Feeds a steady pour at 10 samples a second and returns when it fired.
    private func pour(_ alert: inout TargetYieldAlert, from: Double = 0, to: Double, rate: Double = 2,
                      target: Double = 36, start: Double = 0) -> [Double] {
        var fired: [Double] = []
        var step = 0
        while from + Double(step) * rate / 10 <= to {
            let grams = from + Double(step) * rate / 10
            if alert.observe(yield: grams, target: target, at: start + Double(step) / 10) { fired.append(grams) }
            step += 1
        }
        return fired
    }

    @Test(arguments: [0.5, 2, 12]) func firesOnceAtTarget(_ rate: Double) {
        var alert = TargetYieldAlert()
        let fired = pour(&alert, to: 45, rate: rate)
        #expect(fired.count == 1)
        #expect((36...(36 + rate / 5)).contains(fired.first ?? 0))
    }

    @Test func staysSilentBelowTarget() {
        var alert = TargetYieldAlert()
        let result1 = pour(&alert, to: 35.8)
        #expect(result1.isEmpty)
    }

    @Test func ignoresCupPlacedAfterTare() {
        var alert = TargetYieldAlert()
        for (index, grams) in [0, 0, 120, 290, 319.9, 319.9, 320, 320.1, 321.5, 322].enumerated() {
            let result2 = alert.observe(yield: grams, target: 36, at: Double(index) * 0.3)
            #expect(!result2)
        }
    }

    @Test func ignoresSingleSampleBump() {
        var alert = TargetYieldAlert()
        _ = pour(&alert, to: 34)
        let result3 = alert.observe(yield: 36.5, target: 36, at: 17.1)
        #expect(!result3)
        let result4 = alert.observe(yield: 34.1, target: 36, at: 17.2)
        #expect(!result4)
        #expect(!alert.hasFired)
    }

    @Test func resetAllowsNextBrew() {
        var alert = TargetYieldAlert()
        let result5 = pour(&alert, to: 40)
        #expect(result5.count == 1)
        alert.reset()
        let result6 = pour(&alert, to: 40, start: 60)
        #expect(result6.count == 1)
    }

    @Test func raisingTargetMidBrewFiresAgainButLoweringDoesNot() {
        var alert = TargetYieldAlert()
        let result7 = pour(&alert, to: 38)
        #expect(result7.count == 1)
        let result8 = pour(&alert, from: 38, to: 45, target: 42, start: 20)
        #expect(result8.count == 1)
        let result9 = pour(&alert, from: 45, to: 48, target: 30, start: 24)
        #expect(result9.isEmpty)
    }

    @Test func firesAfterReconnectingPastTarget() {
        var alert = TargetYieldAlert()
        _ = pour(&alert, to: 30)
        let result10 = alert.observe(yield: 38, target: 36, at: 21)
        #expect(!result10)
        let result11 = alert.observe(yield: 38.2, target: 36, at: 21.1)
        #expect(result11)
    }

    @Test func rejectsInvalidValues() {
        var alert = TargetYieldAlert()
        let result12 = alert.observe(yield: .nan, target: 36, at: 0)
        #expect(!result12)
        let result13 = alert.observe(yield: 40, target: 0, at: 1)
        #expect(!result13)
    }
}

@Suite struct BackgroundIdleTests {
    @Test func expiresAfterFiveStillMinutes() {
        var idle = BackgroundIdle(at: 0)
        idle.observe(weight: 20, timer: .paused, at: 10)
        idle.observe(weight: 20.2, timer: .paused, at: 200)
        #expect(!idle.hasExpired(at: 309))
        #expect(idle.hasExpired(at: 310))
    }

    @Test func pouringKeepsConnection() {
        var idle = BackgroundIdle(at: 0)
        for minute in 1...20 { idle.observe(weight: Double(minute * 10), timer: .paused, at: Double(minute * 60)) }
        #expect(!idle.hasExpired(at: 1201))
    }

    @Test func runningTimerGetsLongerButNotForever() {
        var idle = BackgroundIdle(at: 0)
        idle.observe(weight: 300, timer: .running, at: 0)
        #expect(!idle.hasExpired(at: 600))
        #expect(idle.hasExpired(at: 1800))
    }
}

@Suite struct ResumeYieldTests {
    @Test func resumesSameCupOnly() throws {
        var session = BrewRatioSession()
        session.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        let result14 = session.resume(previousYield: 20, grams: 5, at: 1)
        #expect(!result14)
        #expect(session.ratio(at: 1) == nil)
        let result15 = session.resume(previousYield: 20, grams: 27, at: 2)
        #expect(result15)
        #expect(session.ratio(at: 2) == 1.5)
        #expect(!session.baselineIsTared)
        let result16 = session.resume(previousYield: 20, grams: 28, at: 3)
        #expect(!result16)
    }
}
