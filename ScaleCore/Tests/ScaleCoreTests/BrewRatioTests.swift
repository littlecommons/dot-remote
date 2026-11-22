import Testing
@testable import ScaleCore

@Suite struct BrewRatioTests {
    @Test func recipeCalculatesTarget() throws {
        let recipe = try BrewRecipe(doseGrams: 18, targetRatio: 2)
        #expect(recipe.targetYieldGrams == 36)
    }

    @Test(arguments: [0.0, -1, .infinity, .nan, 1001])
    func invalidDose(_ dose: Double) {
        #expect(throws: BrewRecipeError.invalidDose) { try BrewRecipe(doseGrams: dose, targetRatio: 2) }
    }

    @Test(arguments: [0.0, -1, .infinity, .nan, 101])
    func invalidRatio(_ ratio: Double) {
        #expect(throws: BrewRecipeError.invalidRatio) { try BrewRecipe(doseGrams: 18, targetRatio: ratio) }
    }

    private func preparedSession() throws -> BrewRatioSession {
        var session = BrewRatioSession()
        session.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        session.beginCupTare()
        session.acknowledgeCupTare(succeeded: true)
        for time in [0.0, 0.1, 0.3] { session.observe(grams: 0, at: time) }
        return session
    }

    @Test func cupTareRequiresAcknowledgementAndObservedZero() throws {
        var session = BrewRatioSession()
        session.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        session.beginCupTare()
        for time in [0.0, 0.1, 0.3] { session.observe(grams: 0, at: time) }
        #expect(session.preparation == .awaitingAcknowledgement)
        session.acknowledgeCupTare(succeeded: true)
        session.observe(grams: 319.9, at: 0.4)
        #expect(session.ratio(at: 0.4) == nil)
        for time in [0.5, 0.6, 0.8] { session.observe(grams: 0, at: time) }
        #expect(session.preparation == .ready)
        session.observe(grams: 18, at: 1)
        #expect(session.ratio(at: 1) == 1)
        #expect(!session.reachedTarget(at: 1))
        session.observe(grams: 36, at: 1.1)
        #expect(session.ratio(at: 1.1) == 2)
        #expect(session.reachedTarget(at: 1.1))
        #expect(session.ratio(at: 3.2) == nil)
        #expect(!session.reachedTarget(at: 3.2))
    }

    @Test func failedTareCannotPrepareBeverage() throws {
        var session = try preparedSession()
        session.beginCupTare()
        session.acknowledgeCupTare(succeeded: false)
        session.observe(grams: 0, at: 0.5)
        #expect(session.preparation == .needsTare)
        #expect(session.ratio(at: 0.5) == nil)
    }

    @Test(arguments: [-319.9, 0.0, 33.9])
    func removingCupOrExternalTareInvalidatesRatio(_ grams: Double) throws {
        var session = try preparedSession()
        session.observe(grams: 36, at: 0.4)
        session.observe(grams: grams, at: 0.5)
        #expect(session.preparation == .needsTare)
        #expect(session.ratio(at: 0.5) == nil)
    }

    @Test func interruptedReadingsRequireNewCupTare() throws {
        var session = try preparedSession()
        session.observe(grams: 36, at: 3)
        #expect(session.preparation == .needsTare)
    }

    @Test func interruptedZeroPreparationRequiresNewCupTare() throws {
        var session = BrewRatioSession()
        session.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        session.beginCupTare()
        session.acknowledgeCupTare(succeeded: true)
        for time in [0.0, 0.1, 10.0] { session.observe(grams: 0, at: time) }
        #expect(session.preparation == .needsTare)
        #expect(session.ratio(at: 10) == nil)
    }
}

@Suite struct DoseCaptureTests {
    private func zeroedCapture() -> DoseCapture {
        var capture = DoseCapture()
        capture.begin(at: 0)
        capture.acknowledgeTare(succeeded: true)
        for time in [0.0, 0.1, 0.3] { capture.observe(grams: 0, flow: 0, at: time) }
        return capture
    }

    @Test func captureRequiresTareAndZeroBeforeGrounds() {
        var capture = DoseCapture()
        capture.begin(at: 0)
        for index in 0...20 { capture.observe(grams: 18, flow: 0, at: Double(index) * 0.1) }
        #expect(capture.phase == .awaitingTare)
        capture.acknowledgeTare(succeeded: true)
        for index in 21...40 { capture.observe(grams: 18, flow: 0, at: Double(index) * 0.1) }
        #expect(capture.phase == .waitingForZero)
    }

    @Test func stableDoseIsCapturedOnce() {
        var capture = zeroedCapture()
        #expect(capture.phase == .waitingForGrounds)
        for index in 0...16 {
            capture.observe(grams: index.isMultiple(of: 2) ? 18 : 18.1, flow: 0, at: 0.4 + Double(index) * 0.1)
        }
        guard case .captured(let grams) = capture.phase else { Issue.record("Stable dose was not captured"); return }
        #expect((18...18.1).contains(grams))
        capture.observe(grams: 40, flow: 0, at: 2.1)
        #expect(capture.phase == .captured(grams))
        capture.cancel()
        #expect(capture.phase == .idle)
    }

    @Test func movingWeightAndFlowDoNotCaptureDose() {
        var capture = zeroedCapture()
        for index in 0...20 {
            capture.observe(grams: Double(index) + 1, flow: 0, at: 0.4 + Double(index) * 0.1)
        }
        #expect(capture.phase == .settling)
        for index in 21...40 { capture.observe(grams: 18, flow: 1, at: 0.4 + Double(index) * 0.1) }
        #expect(capture.phase == .waitingForGrounds)
    }

    @Test func captureRejectsInterruptedReadingsAndTimeout() {
        var capture = zeroedCapture()
        capture.observe(grams: 18, flow: 0, at: 3)
        guard case .failed = capture.phase else { Issue.record("Gap was accepted"); return }
        capture.begin(at: 4)
        capture.checkTimeout(at: 125)
        guard case .failed = capture.phase else { Issue.record("Capture did not time out"); return }
        capture.begin(at: 126)
        capture.acknowledgeTare(succeeded: false)
        #expect(!capture.phase.isActive)
    }

    @Test(arguments: [-1.0, 0.0, 0.4, 100.1, .nan, .infinity])
    func invalidDoseIsNeverCaptured(_ grams: Double) {
        var capture = zeroedCapture()
        for index in 0...20 { capture.observe(grams: grams, flow: 0, at: 0.4 + Double(index) * 0.1) }
        if case .captured = capture.phase { Issue.record("Invalid dry dose was captured") }
    }
}
