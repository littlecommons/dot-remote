import Foundation
import Testing
@testable import ScaleCore

@Suite struct AutoBrewTests {
    private func running(_ mode: AutoBrewMode, wait: Double = 5) -> AutoBrew {
        var brew = AutoBrew()
        let armed1 = brew.arm(mode: mode, quietSeconds: wait, grams: 0, timer: .reset, at: 0)
        #expect(armed1)
        #expect(brew.observe(grams: 0.3, at: 0.1) == nil)
        #expect(brew.observe(grams: 0.4, at: 0.2) == nil)
        #expect(brew.observe(grams: 0.5, at: 0.5) == .start)
        #expect(brew.observe(grams: 0.6, at: 0.6) == nil)
        brew.commandAcknowledged(.start, succeeded: true)
        brew.timerReported(.running, isReadback: true)
        return brew
    }

    @Test func requiresZeroAndResetBeforeArming() {
        var brew = AutoBrew()
        let armed2 = brew.arm(mode: .espresso, quietSeconds: 5, grams: 18, timer: .reset, at: 0)
        #expect(!armed2)
        let armed3 = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .running, at: 0)
        #expect(!armed3)
        #expect(brew.phase == .idle)
    }

    @Test func noiseAndSingleBumpDoNotStart() {
        var brew = AutoBrew()
        let armed4 = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .reset, at: 0)
        #expect(armed4)
        for index in 1...20 {
            #expect(brew.observe(grams: index == 10 ? 0.6 : 0.1, at: Double(index) * 0.1) == nil)
        }
        #expect(brew.phase == .armed)
    }

    @Test func espressoWaitsThroughPreinfusionAndStopsOnlyOnce() {
        var brew = running(.espresso)
        for time in stride(from: 1.0, through: 9.0, by: 0.5) {
            #expect(brew.observe(grams: 1, at: time) == nil)
        }
        #expect(brew.phase == .running)
        for time in stride(from: 9.5, through: 14.0, by: 0.5) {
            #expect(brew.observe(grams: 18 + time, at: time) == nil)
        }
        for time in stride(from: 14.5, through: 18.5, by: 0.5) {
            #expect(brew.observe(grams: 32, at: time) == nil)
        }
        #expect(brew.observe(grams: 32, at: 19) == .pause)
        #expect(brew.finalYield == 32)
        #expect(brew.observe(grams: 32, at: 19.1) == nil)
        brew.commandAcknowledged(.pause, succeeded: true)
        brew.timerReported(.paused, isReadback: true)
        #expect(brew.phase == .finished)
        #expect(brew.observe(grams: 40, at: 20) == nil)
    }

    @Test func pourOverKeepsBloomPausesAndDebouncesRemoval() {
        var brew = running(.pourOver)
        #expect(brew.observe(grams: 100, at: 1) == nil)
        for time in stride(from: 1.5, through: 50.0, by: 0.5) {
            #expect(brew.observe(grams: 100, at: time) == nil)
        }
        #expect(brew.observe(grams: 30, at: 50.1) == nil)
        #expect(brew.observe(grams: 100, at: 50.2) == nil)
        #expect(brew.observe(grams: 30, at: 51) == nil)
        #expect(brew.observe(grams: 30, at: 51.2) == nil)
        #expect(brew.observe(grams: 30, at: 51.5) == .pause)
        #expect(brew.finalYield == 100)
    }

    @Test func smallWeightWobbleDoesNotLookLikeRemoval() {
        var brew = running(.pourOver)
        #expect(brew.observe(grams: 100, at: 1) == nil)
        for index in 1...80 {
            #expect(brew.observe(grams: index.isMultiple(of: 2) ? 99.9 : 100.1, at: 1 + Double(index) * 0.1) == nil)
        }
        #expect(brew.phase == .running)
    }

    @Test func interruptionAndManualOperationDisarmWithoutSending() {
        var brew = running(.espresso)
        #expect(brew.observe(grams: 18, at: 3) == nil)
        #expect(brew.phase == .idle)
        brew = running(.espresso)
        brew.timerReported(.paused)
        #expect(brew.phase == .finished)
        brew = running(.espresso)
        brew.disarm()
        #expect(brew.observe(grams: 30, at: 1) == nil)
    }

    @Test func manualStartWaitsForFlowThenStopsEspresso() {
        var brew = AutoBrew()
        brew.manualStartRequested(mode: .espresso, quietSeconds: 5, grams: 0, at: 0)
        brew.timerReported(.running, isReadback: true)
        #expect(brew.phase == .starting) // actual ACK still required
        brew.commandAcknowledged(.start, succeeded: true)
        brew.timerReported(.running, isReadback: true)
        #expect(brew.phase == .waitingForFlow)
        for time in stride(from: 0.5, through: 90.0, by: 0.5) {
            #expect(brew.observe(grams: 0, at: time) == nil)
        }
        #expect(!brew.flowHasStarted)
        for time in [90.1, 90.3, 90.5] { #expect(brew.observe(grams: 0.5, at: time) == nil) }
        #expect(brew.phase == .running && brew.flowHasStarted)
        for time in stride(from: 91.0, through: 100.0, by: 0.5) {
            #expect(brew.observe(grams: time - 90, at: time) == nil)
        }
        for time in stride(from: 100.5, through: 104.5, by: 0.5) { #expect(brew.observe(grams: 10, at: time) == nil) }
        #expect(brew.observe(grams: 10, at: 105) == .pause)
        #expect(brew.finalYield == 10)
    }

    @Test func manualStartIgnoresVesselHandlingAndPourOverBloom() {
        var brew = AutoBrew()
        brew.watchRunningTimer(mode: .pourOver, quietSeconds: 5, grams: -100, at: 0)
        for time in [0.1, 0.3, 0.6] { #expect(brew.observe(grams: 0, at: time) == nil) }
        #expect(brew.phase == .waitingForFlow)
        for time in [1.0, 1.2, 1.4] { #expect(brew.observe(grams: -100, at: time) == nil) }
        #expect(!brew.flowHasStarted)
        for time in [1.5, 1.7, 2.0] { #expect(brew.observe(grams: 0, at: time) == nil) }
        for time in [2.1, 2.3, 2.5] { #expect(brew.observe(grams: 0.5, at: time) == nil) }
        #expect(brew.flowHasStarted)
        #expect(brew.observe(grams: 100, at: 3) == nil)
        for time in stride(from: 3.5, through: 60.0, by: 0.5) { #expect(brew.observe(grams: 100, at: time) == nil) }
        for time in [60.1, 60.3] { #expect(brew.observe(grams: 20, at: time) == nil) }
        #expect(brew.observe(grams: 20, at: 60.6) == .pause)
    }

    @Test func modeChangesKeepFlowHistoryAndManualPauseDoesNotFreezeYield() {
        var brew = running(.espresso)
        _ = brew.observe(grams: 100, at: 1)
        brew.changeMode(.pourOver)
        for time in stride(from: 1.5, through: 20.0, by: 0.5) { #expect(brew.observe(grams: 100, at: time) == nil) }
        #expect(brew.flowHasStarted && brew.phase == .running)
        brew.suspend()
        #expect(brew.phase == .finished && brew.finalYield == nil)
        #expect(brew.observe(grams: 0, at: 20.5) == nil)
        brew.manualStartRequested(mode: .pourOver, quietSeconds: 5, grams: 100, at: 21)
        brew.commandAcknowledged(.start, succeeded: true)
        brew.timerReported(.running, isReadback: true)
        #expect(brew.flowHasStarted && brew.phase == .running)
    }

    @Test func failedStartAndStaleWaitingNeverRetry() {
        var brew = AutoBrew()
        let armed5 = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .reset, at: 0)
        #expect(armed5)
        for time in [0.1, 0.2, 0.5] { _ = brew.observe(grams: 0.5, at: time) }
        brew.commandAcknowledged(.start, succeeded: false)
        #expect(brew.phase == .idle)
        #expect(brew.observe(grams: 1, at: 0.6) == nil)
        let armed6 = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .reset, at: 1)
        #expect(armed6)
        brew.checkFreshness(at: 3.1)
        #expect(brew.phase == .idle)
    }

    @Test func earlyTimerNotificationCannotBypassAcknowledgement() {
        var brew = AutoBrew()
        let armed = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .reset, at: 0)
        #expect(armed)
        for time in [0.1, 0.2, 0.5] { _ = brew.observe(grams: 0.5, at: time) }
        brew.timerReported(.running, isReadback: true)
        #expect(brew.phase == .starting)
        #expect(brew.authorizesQueuedControl(.start))
        brew.commandAcknowledged(.start, succeeded: false)
        #expect(brew.phase == .idle)
        #expect(!brew.authorizesQueuedControl(.start))
        #expect(brew.problem != nil)
    }

    @Test func mismatchedAndExhaustedReadbackEndConfirmation() {
        var brew = AutoBrew()
        let armed = brew.arm(mode: .espresso, quietSeconds: 5, grams: 0, timer: .reset, at: 0)
        #expect(armed)
        for time in [0.1, 0.2, 0.5] { _ = brew.observe(grams: 0.5, at: time) }
        brew.commandAcknowledged(.start, succeeded: true)
        brew.timerReported(.running) // unsolicited notification is insufficient
        #expect(brew.phase == .starting)
        brew.timerReported(.reset, isReadback: true)
        #expect(brew.phase == .idle)
        #expect(brew.problem != nil)
        brew = running(.pourOver)
        _ = brew.observe(grams: 100, at: 1)
        for time in [1.1, 1.3, 1.6] { _ = brew.observe(grams: 0, at: time) }
        #expect(brew.phase == .stopping)
        brew.commandAcknowledged(.pause, succeeded: true)
        brew.timerReported(.running, isReadback: true)
        #expect(brew.phase == .idle)
        #expect(brew.problem != nil)
        brew = running(.espresso)
        brew.confirmationFailed("Timer read timed out")
        #expect(brew.phase == .idle)
        #expect(brew.problem == "Timer read timed out")
        #expect(brew.observe(grams: 30, at: 1) == nil)
    }
}

@Suite struct SettingsAndLiveRatioTests {
    @Test func doseCanBeAddedAfterTareAndChangedDuringShot() throws {
        var brew = BrewRatioSession()
        brew.beginCupTare()
        brew.acknowledgeCupTare(succeeded: true)
        for time in [0.0, 0.1, 0.3] { brew.observe(grams: 0, at: time) }
        brew.observe(grams: 18, at: 0.4)
        brew.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        #expect(brew.ratio(at: 0.4) == 1)
        brew.configure(try BrewRecipe(doseGrams: 9, targetRatio: 2))
        #expect(brew.ratio(at: 0.4) == 2)
        brew.observe(grams: 27, at: 0.5)
        #expect(brew.ratio(at: 0.5) == 3)
        #expect(brew.preparation == .ready)
        #expect(brew.baselineIsTared)
    }

    @Test func editingCanAdoptCurrentNetWeightWithoutATareCommand() throws {
        var brew = BrewRatioSession()
        brew.configure(try BrewRecipe(doseGrams: 18, targetRatio: 2))
        brew.adoptNetYield(grams: 27, at: 1)
        #expect(brew.ratio(at: 1) == 1.5)
        #expect(!brew.baselineIsTared)
    }

    @Test(arguments: ["", "12345678901234567", "\nDOT", "☕☕☕☕☕☕", "   "])
    func rejectsInvalidNames(_ name: String) { #expect(throws: ScaleSettingError.self) { try ScaleDeviceName(name) } }

    @Test func settingPacketsAreTypedValidatedAndCorrelated() throws {
        let name = try ScaleDeviceName("Kitchen DOT")
        let packet = ScaleRequest.setting(.name(name))
        let frame = try ScaleProtocol.parse(Array(packet.data))
        #expect(frame.command == 0x0C && frame.opcode == 3)
        #expect(frame.payload == Array(name.value.utf8))
        #expect(frame.integrity == .verified)
        let unit = try ScaleProtocol.parse(Array(ScaleRequest.setting(.unit(.ounces)).data))
        #expect(unit.command == 6 && unit.payload == [1])
        #expect(ScaleSetting.name(name).matches(.deviceName("Kitchen DOT")))
        #expect(!ScaleSetting.name(name).matches(.deviceName("Old name")))
        #expect(ScaleSetting.unit(.ounces).matches(.unit(.ounces)))
        #expect(!ScaleSetting.unit(.ounces).matches(.unit(.grams)))
        var recovery = StateReadRecovery()
        #expect(recovery.retry(after: packet) == nil)
        #expect(recovery.retry(after: .setting(.unit(.ounces))) == nil)
    }

    @Test func readsNameAndRejectsInvalidUTF8() throws {
        func response(_ payload: [UInt8]) throws -> ScaleEvent {
            var bytes: [UInt8] = [0xA5, 0x5A, 2, 0x0C, 0, UInt8(payload.count)] + payload
            let crc = ScaleProtocol.crc16(bytes)
            bytes += [UInt8(crc >> 8), UInt8(truncatingIfNeeded: crc)]
            var stream = PacketStream()
            let frame = try #require(stream.receive(Data(bytes)).first)
            return try ScaleProtocol.decode(frame)
        }
        #expect(try response(Array("DOT".utf8)) == .deviceName("DOT"))
        #expect(throws: PacketError.self) { try response([0xFF]) }
    }
}
